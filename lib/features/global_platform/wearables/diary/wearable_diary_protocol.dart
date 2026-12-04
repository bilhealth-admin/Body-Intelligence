import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../../../daily_log/domain/diary_day_policy.dart';

enum WearableDiaryAction { pair, refresh, water, calories, food }

const wearableWaterPresetsMl = {250, 350, 500};
const _mealTypes = {'breakfast', 'lunch', 'dinner', 'snack'};
final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
final _dayKey = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _epoch = RegExp(r'^[0-9a-f]{32}$');
final _secret = RegExp(r'^[0-9a-f]{64}$');

String? wearableUuid(Object? value) {
  if (value is! String) return null;
  final normalized = value.toLowerCase();
  return _uuid.hasMatch(normalized) ? normalized : null;
}

DateTime? _instant(Object? value) =>
    value is int && value >= 946684800000 && value < 7258118400000
    ? DateTime.fromMillisecondsSinceEpoch(value, isUtc: true)
    : null;

DateTime? wearableCivilDate(Object? value) {
  if (value is! String || !_dayKey.hasMatch(value)) return null;
  final parsed = DateTime.tryParse(value);
  return parsed != null && parsed.toIso8601String().startsWith('${value}T')
      ? DateTime(parsed.year, parsed.month, parsed.day, 12)
      : null;
}

final class WearableDiaryRequest {
  const WearableDiaryRequest._({
    required this.id,
    required this.watchId,
    required this.action,
    this.epoch,
    this.dayKey,
    this.instant,
    this.amountMl,
    this.amountKcal,
    this.mealType,
    this.offerTicket,
    this.dayTicket,
    this.requestsNutrition = false,
    this.requestsQuickCalories = false,
    this.requestsFamiliarFood = false,
  });

  final String id;
  final String watchId;
  final WearableDiaryAction action;
  final String? epoch;
  final String? dayKey;
  final DateTime? instant;
  final int? amountMl;
  final int? amountKcal;
  final String? mealType;
  final String? offerTicket;
  final String? dayTicket;
  final bool requestsNutrition;
  final bool requestsQuickCalories;
  final bool requestsFamiliarFood;

  static WearableDiaryRequest? parse(String body) {
    if (body.length > 8192) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic> ||
        decoded['v'] is! int ||
        decoded['v'] != 1) {
      return null;
    }
    final id = wearableUuid(decoded['id']);
    final watchId = wearableUuid(decoded['watchId']);
    if (id == null || watchId == null) return null;
    final instant = _instant(decoded['occurredAtMs']);
    final epoch = decoded['epoch'];
    final hasNutritionVersion = decoded.containsKey('nutritionV');
    final hasQuickCalorieVersion = decoded.containsKey('quickCalorieV');
    final hasFamiliarFoodVersion = decoded.containsKey('familiarFoodV');
    bool versionOne(Object? candidate) => candidate is int && candidate == 1;
    if ((hasNutritionVersion && !versionOne(decoded['nutritionV'])) ||
        (hasQuickCalorieVersion && !versionOne(decoded['quickCalorieV'])) ||
        (hasFamiliarFoodVersion && !versionOne(decoded['familiarFoodV']))) {
      return null;
    }
    switch (decoded['type']) {
      case 'pair':
        if (instant == null) return null;
        return WearableDiaryRequest._(
          id: id,
          watchId: watchId,
          action: WearableDiaryAction.pair,
          instant: instant,
          requestsNutrition: hasNutritionVersion,
          requestsQuickCalories: hasQuickCalorieVersion,
          requestsFamiliarFood: hasFamiliarFoodVersion,
        );
      case 'refresh':
        if (epoch is! String || !_epoch.hasMatch(epoch)) return null;
        return WearableDiaryRequest._(
          id: id,
          watchId: watchId,
          action: WearableDiaryAction.refresh,
          epoch: epoch,
          requestsNutrition: hasNutritionVersion,
          requestsQuickCalories: hasQuickCalorieVersion,
          requestsFamiliarFood: hasFamiliarFoodVersion,
        );
      case 'water':
      case 'calories':
      case 'food':
        final day = decoded['dayKey'];
        final ticket = decoded['dayTicket'];
        final action = switch (decoded['type']) {
          'water' => WearableDiaryAction.water,
          'calories' => WearableDiaryAction.calories,
          _ => WearableDiaryAction.food,
        };
        final amountMl = decoded['amountMl'];
        final amountKcal = decoded['amountKcal'];
        final meal = decoded['mealType'];
        final offer = decoded['offerTicket'];
        final validPayload = switch (action) {
          WearableDiaryAction.water =>
            amountMl is int &&
                wearableWaterPresetsMl.contains(amountMl) &&
                !decoded.containsKey('amountKcal') &&
                !decoded.containsKey('mealType') &&
                !decoded.containsKey('offerTicket'),
          WearableDiaryAction.calories =>
            amountKcal is int &&
                amountKcal > 0 &&
                amountKcal <= 10000 &&
                _mealTypes.contains(meal) &&
                !decoded.containsKey('amountMl') &&
                !decoded.containsKey('offerTicket'),
          WearableDiaryAction.food =>
            offer is String &&
                offer.isNotEmpty &&
                offer.length <= 512 &&
                _mealTypes.contains(meal) &&
                !decoded.containsKey('amountMl') &&
                !decoded.containsKey('amountKcal'),
          _ => false,
        };
        if (hasNutritionVersion ||
            hasQuickCalorieVersion ||
            hasFamiliarFoodVersion ||
            epoch is! String ||
            !_epoch.hasMatch(epoch) ||
            day is! String ||
            wearableCivilDate(day) == null ||
            !validPayload ||
            instant == null ||
            ticket is! String ||
            ticket.isEmpty ||
            ticket.length > 512) {
          return null;
        }
        return WearableDiaryRequest._(
          id: id,
          watchId: watchId,
          action: action,
          epoch: epoch,
          dayKey: day,
          instant: instant,
          amountMl: amountMl as int?,
          amountKcal: amountKcal as int?,
          mealType: meal as String?,
          offerTicket: offer as String?,
          dayTicket: ticket,
        );
      default:
        return null;
    }
  }

  String get fingerprint => sha256
      .convert(
        utf8.encode(
          jsonEncode([
            watchId,
            epoch,
            dayKey,
            instant?.millisecondsSinceEpoch,
            amountMl,
            dayTicket,
            if (action == WearableDiaryAction.calories) ...[
              action.name,
              amountKcal,
              mealType,
            ],
            if (action == WearableDiaryAction.food) ...[
              action.name,
              offerTicket,
              mealType,
            ],
          ]),
        ),
      )
      .toString();
}

typedef WearableFoodOffer = ({int itemId, String stamp});

final class WearableDiaryPair {
  const WearableDiaryPair._({
    required this.owner,
    required this.peer,
    required this.watchId,
    required this.requestId,
    required this.epoch,
    required String secret,
  }) : _signingKey = secret;

  factory WearableDiaryPair.create({
    required String owner,
    required String peer,
    required WearableDiaryRequest request,
  }) {
    final random = Random.secure();
    final key = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return WearableDiaryPair._(
      owner: owner,
      peer: peer,
      watchId: request.watchId,
      requestId: request.id,
      epoch: const Uuid().v4().replaceAll('-', ''),
      secret: key,
    );
  }

  final String owner;
  final String peer;
  final String watchId;
  final String requestId;
  final String epoch;
  final String _signingKey;

  static WearableDiaryPair? decode(String value) {
    final Object? decoded;
    try {
      decoded = jsonDecode(value);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    final owner = decoded['owner'];
    final peer = decoded['peer'];
    final watchId = wearableUuid(decoded['watchId']);
    final requestId = wearableUuid(decoded['requestId']);
    final epoch = decoded['epoch'];
    final secret = decoded['key'];
    if (owner is! String ||
        owner.isEmpty ||
        peer is! String ||
        peer.isEmpty ||
        peer.length > 192 ||
        watchId == null ||
        requestId == null ||
        epoch is! String ||
        !_epoch.hasMatch(epoch) ||
        secret is! String ||
        !_secret.hasMatch(secret)) {
      return null;
    }
    return WearableDiaryPair._(
      owner: owner,
      peer: peer,
      watchId: watchId,
      requestId: requestId,
      epoch: epoch,
      secret: secret,
    );
  }

  String encode() => jsonEncode({
    'owner': owner,
    'peer': peer,
    'watchId': watchId,
    'requestId': requestId,
    'epoch': epoch,
    'key': _signingKey,
  });

  bool belongsTo(String incomingPeer, WearableDiaryRequest request) =>
      peer == incomingPeer && watchId == request.watchId;

  String issueDayTicket(DiaryDayAssignment day) {
    final data = base64UrlEncode(
      utf8.encode(
        jsonEncode([
          epoch,
          day.dayKey,
          day.dayStartInstant.millisecondsSinceEpoch,
          day.nextBoundaryInstant.millisecondsSinceEpoch,
        ]),
      ),
    );
    return '$data.${_sign(data)}';
  }

  /// A capability for one exact portion. Only the phone can authorize a
  /// source, and the watch queues this opaque choice without the food name.
  String issueFoodOffer({
    required DiaryDayAssignment day,
    required int itemId,
    required String stamp,
    required DateTime expires,
  }) {
    final data = base64UrlEncode(
      utf8.encode(
        jsonEncode([
          'food',
          epoch,
          day.dayKey,
          itemId,
          stamp,
          expires.millisecondsSinceEpoch,
        ]),
      ),
    );
    return '$data.${_sign(data)}';
  }

  WearableFoodOffer? foodOfferFor(WearableDiaryRequest request) {
    final offer = request.offerTicket;
    final instant = request.instant;
    if (request.action != WearableDiaryAction.food ||
        offer == null ||
        instant == null ||
        request.epoch != epoch) {
      return null;
    }
    final parts = offer.split('.');
    if (parts.length != 2 || !_matchesSignature(parts[0], parts[1])) {
      return null;
    }
    try {
      final value = jsonDecode(utf8.decode(base64Url.decode(parts[0])));
      if (value is! List ||
          value.length != 6 ||
          value[0] != 'food' ||
          value[1] != epoch ||
          value[2] != request.dayKey) {
        return null;
      }
      final itemId = value[3];
      final stamp = value[4];
      final expiry = _instant(value[5]);
      if (itemId is! int ||
          itemId <= 0 ||
          stamp is! String ||
          !_secret.hasMatch(stamp) ||
          expiry == null ||
          !instant.isBefore(expiry)) {
        return null;
      }
      return (itemId: itemId, stamp: stamp);
    } on FormatException {
      return null;
    }
  }

  bool acceptsDay(WearableDiaryRequest request) {
    final ticket = request.dayTicket;
    final instant = request.instant;
    if (ticket == null || instant == null || request.epoch != epoch) {
      return false;
    }
    final parts = ticket.split('.');
    if (parts.length != 2 || !_matchesSignature(parts[0], parts[1])) {
      return false;
    }
    try {
      final values = jsonDecode(utf8.decode(base64Url.decode(parts[0])));
      if (values is! List ||
          values.length != 4 ||
          values[0] != epoch ||
          values[1] != request.dayKey) {
        return false;
      }
      final start = _instant(values[2]);
      final end = _instant(values[3]);
      return start != null &&
          end != null &&
          !instant.isBefore(start) &&
          instant.isBefore(end);
    } on FormatException {
      return false;
    }
  }

  String _sign(String data) => Hmac(
    sha256,
    utf8.encode(_signingKey),
  ).convert(utf8.encode(data)).toString();

  bool _matchesSignature(String data, String signature) {
    final expected = _sign(data);
    if (expected.length != signature.length) return false;
    var difference = 0;
    for (var i = 0; i < expected.length; i++) {
      difference |= expected.codeUnitAt(i) ^ signature.codeUnitAt(i);
    }
    return difference == 0;
  }
}
