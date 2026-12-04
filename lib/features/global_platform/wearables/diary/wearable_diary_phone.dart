import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../data/database/app_database.dart';
import '../../../../data/repositories/daily_log_repository.dart';
import '../../../../data/repositories/meal_repository.dart';
import '../../../../data/repositories/nutrition_goal_schedule_repository.dart';
import '../../../../data/repositories/preferences_repository.dart';
import '../../../../data/repositories/water_repository.dart';
import '../../../commerce/domain/subscription_state.dart';
import '../../../daily_log/domain/diary_day_policy.dart';
import 'wearable_diary_entry_repository.dart';
import 'wearable_diary_nutrition.dart';
import 'wearable_diary_protocol.dart';

typedef WearableDiaryVisit = ({String owner, String session});

const _channel = MethodChannel('bil/wearable_diary');
const _pairingLifetime = Duration(minutes: 2);
const _clockSkew = Duration(minutes: 2);

class WearableDiaryPhone extends ChangeNotifier {
  WearableDiaryPhone(
    this._visit,
    this._database,
    this._policy, {
    this.visitChanges,
    this.defaultGoal,
    this.verifiedAccess,
  });

  final WearableDiaryVisit? Function() _visit;
  final AppDatabase Function() _database;
  final Future<DiaryDayPolicy> Function(AppDatabase) _policy;
  final Stream<WearableDiaryVisit?>? visitChanges;
  final NutritionGoalTarget? Function()? defaultGoal;
  final SubscriptionState? Function(String owner)? verifiedAccess;
  final _store = _WearableDiaryPairStore();
  StreamSubscription<WearableDiaryVisit?>? _authChanges;
  Future<void> _serial = Future.value();
  Future<void>? _drainJob;
  bool _started = false;
  bool _disposed = false;
  bool _needsDrain = false;
  bool _pairRetired = false;
  int _revision = 0;
  WearableDiaryVisit? _observed;
  ({WearableDiaryVisit visit, DateTime start, DateTime end})? _window;
  Timer? _expiry;

  bool available = false;
  bool paired = false;
  bool get canPair => available && _observed != null;
  bool get pairing => _window != null;

  Future<T> _run<T>(Future<T> Function() operation) {
    final job = _serial.then((_) => operation());
    _serial = job.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return job;
  }

  Future<void> start() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    await attachNativeTransport();
  }

  @visibleForTesting
  Future<void> attachNativeTransport() async {
    if (_started || _disposed) return;
    _started = true;
    _observed = _visit();
    _authChanges = visitChanges?.listen(
      _activate,
      onError: (Object _, StackTrace _) {},
    );
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'requestsChanged') {
        unawaited(drain());
      }
    });
    try {
      final supported = await _channel.invokeMethod<bool>('available') == true;
      if (_disposed) return;
      available = supported;
      notifyListeners();
      if (available) await drain();
    } on MissingPluginException {
      // Phones without the matching native companion channel have no pairing control.
    } on PlatformException {
      // The native channel can be temporarily unavailable during phone setup.
    }
  }

  void _activate(WearableDiaryVisit? next) {
    if (_disposed || next == _observed) return;
    final wasSignedIn = _observed != null;
    _revision++;
    _observed = next;
    _window = null;
    _expiry?.cancel();
    if (wasSignedIn) {
      _pairRetired = true;
      unawaited(
        _run(() async {
          try {
            await _store.clear();
          } on PlatformException {
            // A saved pairing is still fenced by its authenticated session ID.
          }
        }),
      );
    }
    paired = false;
    notifyListeners();
    if (available) unawaited(drain());
  }

  bool openPairingWindow() {
    final current = _visit();
    if (_disposed || !available || current == null || current != _observed) {
      return false;
    }
    final now = DateTime.fromMillisecondsSinceEpoch(
      DateTime.now().millisecondsSinceEpoch,
      isUtc: true,
    );
    _window = (visit: current, start: now, end: now.add(_pairingLifetime));
    _expiry?.cancel();
    _expiry = Timer(_pairingLifetime, () {
      _window = null;
      if (!_disposed) notifyListeners();
    });
    notifyListeners();
    unawaited(drain());
    return true;
  }

  Future<bool> unlink() async {
    if (_disposed) return false;
    _revision++;
    _window = null;
    _expiry?.cancel();
    _pairRetired = true;
    paired = false;
    notifyListeners();
    try {
      await _run(_store.clear);
    } on PlatformException {
      return false;
    }
    return true;
  }

  Future<void> drain() {
    if (_disposed || !available) return Future.value();
    _needsDrain = true;
    return _drainJob ??= _drainQueued();
  }

  Future<void> _drainQueued() async {
    try {
      await _run(() async {
        while (_needsDrain && !_disposed) {
          _needsDrain = false;
          await _drainBatch();
        }
      });
    } on MissingPluginException {
      // The engine may detach while reconnecting to the native transport.
    } on PlatformException {
      // Native preserves unread requests for a subsequent resume.
    } finally {
      _drainJob = null;
    }
  }

  Future<void> _drainBatch() async {
    final visit = _visit();
    if (visit == null || visit != _observed) return;
    final revision = _revision;
    final database = _database();
    if (database.localOwnerId != visit.owner) return;
    bool current() =>
        !_disposed &&
        revision == _revision &&
        visit == _visit() &&
        identical(database, _database());

    WearableDiaryPair? pair;
    try {
      pair = _pairRetired ? null : await _store.read(visit);
    } on PlatformException {
      return;
    }
    if (!current()) return;
    if (paired != (pair != null)) {
      paired = pair != null;
      notifyListeners();
    }
    final inbox = await _channel.invokeListMethod<Object?>('drain');
    if (inbox == null || !current()) return;
    for (final item in inbox) {
      if (!current()) return;
      if (item is! Map || item['peer'] is! String || item['body'] is! String) {
        continue;
      }
      final peer = item['peer'] as String;
      if (peer.isEmpty || peer.length > 192) continue;
      final request = WearableDiaryRequest.parse(item['body'] as String);
      if (request == null) continue;

      _Reply reply;
      try {
        if (request.action == WearableDiaryAction.pair &&
            (pair == null ||
                !pair.belongsTo(peer, request) ||
                pair.requestId != request.id)) {
          final window = _window;
          final now = DateTime.now().toUtc();
          final instant = request.instant!;
          if (window == null ||
              window.visit != visit ||
              !now.isBefore(window.end) ||
              instant.isBefore(window.start) ||
              !instant.isBefore(window.end) ||
              instant.isAfter(now.add(_clockSkew))) {
            reply = const _Reply('rejected', reason: 'pairing_window_closed');
          } else {
            final approved = WearableDiaryPair.create(
              owner: visit.owner,
              peer: peer,
              request: request,
            );
            final ready = await _snapshot(
              database,
              approved,
              request,
              'paired',
            );
            if (!current()) return;
            if (_window != window ||
                !DateTime.now().toUtc().isBefore(window.end)) {
              reply = const _Reply('rejected', reason: 'pairing_window_closed');
            } else {
              await _store.write(visit, approved);
              if (!current()) {
                // This write was serialized ahead of any later pairing.
                await _store.clear();
                return;
              }
              pair = approved;
              _pairRetired = false;
              paired = true;
              _window = null;
              _expiry?.cancel();
              notifyListeners();
              reply = ready;
            }
          }
        } else {
          reply = await _process(
            database: database,
            request: request,
            pair: pair,
            peer: peer,
            owner: visit.owner,
            current: current,
          );
        }
      } on FormatException {
        reply = const _Reply('retry', reason: 'day_unavailable');
      } on Object {
        reply = const _Reply('retry', reason: 'storage_unavailable');
      }
      if (!current()) return;
      final queued = await _channel.invokeMethod<bool>('reply', {
        'peer': peer,
        'body': jsonEncode({
          'v': 1,
          'id': request.id,
          'watchId': request.watchId,
          'status': reply.status,
          if (reply.reason != null) 'reason': reply.reason,
          ...reply.values,
        }),
      });
      if (queued == true && reply.status != 'retry') {
        await _channel.invokeMethod<bool>('acknowledge', {
          'peer': peer,
          'id': request.id,
        });
      }
    }
  }

  Future<_Reply> _process({
    required AppDatabase database,
    required WearableDiaryRequest request,
    required WearableDiaryPair? pair,
    required String peer,
    required String owner,
    required bool Function() current,
  }) async {
    if (pair == null ||
        !pair.belongsTo(peer, request) ||
        (request.action != WearableDiaryAction.pair &&
            request.epoch != pair.epoch)) {
      return const _Reply('rejected', reason: 'pairing_required');
    }
    if (request.action == WearableDiaryAction.pair) {
      return _snapshot(database, pair, request, 'paired');
    }
    if (request.action == WearableDiaryAction.refresh) {
      return _snapshot(database, pair, request, 'ready');
    }
    if (!pair.acceptsDay(request)) {
      return const _Reply('rejected', reason: 'invalid_ticket');
    }
    if (request.instant!.isAfter(DateTime.now().toUtc().add(_clockSkew))) {
      return const _Reply('rejected', reason: 'request_from_future');
    }
    final food = pair.foodOfferFor(request);
    if (request.action == WearableDiaryAction.food && food == null) {
      return const _Reply('rejected', reason: 'food_changed');
    }
    final result = await WearableDiaryEntryRepository(
      database,
    ).record(request, ownerId: owner, isCurrent: current, food: food);
    return switch (result) {
      WearableDiaryEntryResult.stored => const _Reply('stored'),
      WearableDiaryEntryResult.ownerChanged => const _Reply(
        'retry',
        reason: 'owner_unavailable',
      ),
      WearableDiaryEntryResult.idConflict => const _Reply(
        'rejected',
        reason: 'operation_conflict',
      ),
      WearableDiaryEntryResult.diaryClosed => const _Reply(
        'rejected',
        reason: 'diary_closed',
      ),
      WearableDiaryEntryResult.foodChanged => const _Reply(
        'rejected',
        reason: 'food_changed',
      ),
    };
  }

  Future<_Reply> _snapshot(
    AppDatabase database,
    WearableDiaryPair pair,
    WearableDiaryRequest request,
    String status,
  ) => database.transaction(() async {
    final policy = await _policy(database);
    final day = policy.resolve(occurredAt: DateTime.now());
    final date = day.localDisplayDate;
    final water = await WaterRepository(database).totalForDay(date);
    Map<String, Object>? nutrition;
    Map<String, Object>? familiarFoods;
    if (request.requestsNutrition) {
      final ledger = await DailyLogRepository(database).readLedger(date);
      final schedule = await NutritionGoalScheduleRepository(
        PreferencesRepository(database),
      ).read();
      final goal = resolveDailyNutritionGoal(
        schedule: schedule,
        date: date,
        defaultGoal: defaultGoal?.call(),
      );
      nutrition = wearableNutritionSnapshot(
        now: DateTime.now().toUtc(),
        day: day,
        ledger: ledger,
        calorieGoal: goal?.calories,
        subscription: verifiedAccess?.call(pair.owner),
      );
    }
    if (request.requestsFamiliarFood) {
      final portions = await MealRepository(
        database,
      ).familiarDiaryPortions(date);
      final normalExpiry = DateTime.now().toUtc().add(
        const Duration(minutes: 2),
      );
      final expiry = day.nextBoundaryInstant.isBefore(normalExpiry)
          ? day.nextBoundaryInstant
          : normalExpiry;
      familiarFoods = {
        'expiresAtMs': expiry.millisecondsSinceEpoch,
        'items': [
          for (final portion in portions)
            {
              'name': portion.name,
              'quantity': portion.item.quantity,
              'unit': portion.unit,
              'caloriesKcal': ?portion.calories,
              'offerTicket': pair.issueFoodOffer(
                day: day,
                itemId: portion.item.id,
                stamp: portion.stamp,
                expires: expiry,
              ),
            },
        ],
      };
    }
    if (!DateTime.now().isBefore(day.nextBoundaryInstant)) {
      throw const FormatException('Wearable diary day changed during refresh');
    }
    return _Reply(
      status,
      values: {
        'epoch': pair.epoch,
        'dayKey': day.dayKey,
        'dayStartsAtMs': day.dayStartInstant.millisecondsSinceEpoch,
        'dayEndsAtMs': day.nextBoundaryInstant.millisecondsSinceEpoch,
        'dayTicket': pair.issueDayTicket(day),
        'waterMl': water,
        if (request.requestsQuickCalories) 'quickCalorieV': 1,
        'nutrition': ?nutrition,
        'familiarFoods': ?familiarFoods,
      },
    );
  });

  @override
  void dispose() {
    _disposed = true;
    _expiry?.cancel();
    unawaited(_authChanges?.cancel());
    if (_started) _channel.setMethodCallHandler(null);
    super.dispose();
  }
}

class _Reply {
  const _Reply(this.status, {this.reason, this.values = const {}});
  final String status;
  final String? reason;
  final Map<String, Object> values;
}

class _WearableDiaryPairStore {
  static const _installed = 'bil.wearable_diary.initialized.v1';
  static const _pair = 'bil.wearable_diary.pair.v1';
  final _secure = const FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );

  Future<WearableDiaryPair?> read(WearableDiaryVisit visit) async {
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getBool(_installed) != true) return null;
    final payload = await _secure.read(key: _pair);
    if (payload == null) return null;
    final prefix = '${visit.session}\n';
    if (!payload.startsWith(prefix)) return null;
    final record = WearableDiaryPair.decode(payload.substring(prefix.length));
    return record?.owner == visit.owner ? record : null;
  }

  Future<void> write(WearableDiaryVisit visit, WearableDiaryPair record) async {
    // The phone-install marker prevents a surviving Keychain item from restoring
    // pairing after reinstall. Write fresh authority before creating the marker.
    await _secure.write(
      key: _pair,
      value: '${visit.session}\n${record.encode()}',
    );
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.setBool(_installed, true)) {
      throw PlatformException(code: 'wearable_pair_marker_write_failed');
    }
  }

  Future<void> clear() async {
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.remove(_installed)) {
      throw PlatformException(code: 'wearable_pair_marker_remove_failed');
    }
    await _secure.delete(key: _pair);
  }
}
