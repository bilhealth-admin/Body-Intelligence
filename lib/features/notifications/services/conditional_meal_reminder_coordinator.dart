import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/database_provider.dart';
import '../../../data/repositories/meal_repository.dart';
import '../../../data/repositories/preferences_repository.dart';
import '../../daily_log/domain/diary_day_policy.dart';
import '../../daily_log/providers/diary_day_policy_provider.dart';
import '../../daily_log/providers/diary_meal_slots_provider.dart';
import '../../foods/providers/food_provider.dart' show mealRepositoryProvider;
import '../domain/conditional_meal_reminder.dart';
import '../domain/notification_delivery_preferences.dart';
import 'bil_notification_navigation.dart';
import 'bil_notification_service.dart';
import 'conditional_meal_schedule.dart';
import 'meal_reminder_preferences.dart';

typedef _MealReminderInputs = ({
  PreferencesRepository? owner,
  String? scope,
  DiaryDayPolicy? policy,
  List<MealReminderRule> rules,
  MealRepository? meals,
});

final _mealReminderInputsProvider = Provider.autoDispose<_MealReminderInputs>((
  ref,
) {
  final owner = ref.watch(mealReminderOwnerProvider);
  const empty = (
    owner: null,
    scope: null,
    policy: null,
    rules: <MealReminderRule>[],
    meals: null,
  );
  if (owner == null) return empty;
  final database = ref.watch(databaseProvider);
  final savedRules = ref.watch(mealReminderRulesProvider(owner));
  final rules = savedRules.isLoading || savedRules.hasError
      ? null
      : savedRules.asData?.value;
  if (rules == null || !rules.any((rule) => rule.enabled)) {
    return (
      owner: owner,
      scope: database.localStorageScope,
      policy: null,
      rules: const [],
      meals: null,
    );
  }
  final policyState = ref.watch(diaryDayPolicyProvider);
  final policy = policyState.isLoading || policyState.hasError
      ? null
      : policyState.asData?.value;
  final slotsState = ref.watch(diaryMealSlotsProvider);
  final slots = slotsState.isLoading || slotsState.hasError
      ? null
      : slotsState.asData?.value;
  return (
    owner: owner,
    scope: database.localStorageScope,
    policy: policy,
    rules: slots == null
        ? const []
        : MealReminderPreferences.forActiveSlots(
            slots,
            rules,
          ).where((rule) => rule.enabled).toList(growable: false),
    meals: ref.watch(mealRepositoryProvider),
  );
});

class ConditionalMealReminderCoordinator extends ConsumerStatefulWidget {
  const ConditionalMealReminderCoordinator({required this.child, super.key});
  final Widget child;

  @override
  ConsumerState<ConditionalMealReminderCoordinator> createState() =>
      _ConditionalMealReminderCoordinatorState();
}

class _ConditionalMealReminderCoordinatorState
    extends ConsumerState<ConditionalMealReminderCoordinator>
    with WidgetsBindingObserver {
  final _service = BilNotificationService(FlutterLocalNotificationsPlugin());
  final _delivery = NotificationDeliveryPreferencesStore();
  late final _schedule = ConditionalMealSchedule(_service);
  StreamSubscription<void>? _deliverySubscription;
  StreamSubscription<Set<MealReminderEligibility>>? _recordedSubscription;
  Timer? _nextRefresh;
  Locale? _locale;
  String? _preparedScope;
  var _ownerChecked = false;
  var _generation = 0;

  bool get _supported =>
      !kIsWeb &&
      BilNotificationNavigation.supportsPlatform(defaultTargetPlatform);

  @override
  void initState() {
    super.initState();
    if (!_supported) return;
    WidgetsBinding.instance.addObserver(this);
    _deliverySubscription = NotificationDeliveryPreferencesStore.changes.listen(
      (_) => _refresh(),
    );
    ref.listenManual(_mealReminderInputsProvider, (_, _) => _refresh());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_supported) return;
    final locale = Localizations.localeOf(context);
    if (_locale == locale) return;
    _locale = locale;
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _refresh() {
    final locale = _locale;
    if (!mounted || !_supported || locale == null) return;
    final generation = ++_generation;
    _nextRefresh?.cancel();
    unawaited(_recordedSubscription?.cancel());
    _recordedSubscription = null;
    unawaited(_prepare(generation, locale.toLanguageTag()));
  }

  Future<void> _prepare(int generation, String languageCode) async {
    bool current() => mounted && generation == _generation;
    final inputs = ref.read(_mealReminderInputsProvider);
    final scope = inputs.scope;
    Future<void> reconcile(
      List<MealReminderOccurrence> plan, {
      Set<MealReminderEligibility> recordedSlots = const {},
    }) => _schedule.reconcile(
      ownerScope: scope,
      plan: plan,
      recordedSlots: recordedSlots,
      languageCode: languageCode,
      isCurrent: current,
    );

    try {
      if (!_ownerChecked || _preparedScope != scope) {
        await reconcile(const []);
        if (!current()) return;
        _preparedScope = scope;
        _ownerChecked = true;
      }
      // This clears existing owned one-shots immediately for absent accounts,
      // unresolved preferences and revoked device permission.
      if (scope == null ||
          inputs.policy == null ||
          inputs.rules.isEmpty ||
          await _service.permissionState() !=
              BilNotificationPermissionState.granted) {
        await reconcile(const []);
        return;
      }
      if (!current()) return;
      final quiet = await _delivery.load();
      final zone = await _service.conditionalMealPhoneZone();
      if (!current()) return;
      final planned = planMealReminders(
        now: DateTime.now(),
        phoneZone: zone,
        diaryPolicy: inputs.policy!,
        delivery: quiet,
        rules: inputs.rules,
        loggedOrRetired: const {},
      );
      final days = planned.map((row) => row.eligibility.dayKey).toSet();
      _recordedSubscription = inputs.meals!
          .watchRecordedMealSlots(days)
          .listen(
            (recorded) {
              if (!current()) return;
              unawaited(
                reconcile(
                  planned,
                  recordedSlots: recorded,
                ).catchError((Object _, StackTrace _) {}),
              );
            },
            onError: (Object _, StackTrace _) {
              if (current()) {
                unawaited(
                  reconcile(const []).catchError((Object _, StackTrace _) {}),
                );
              }
            },
          );
      // Refill the bounded horizon and refresh phone zone/permissions if
      // the app stays open across midnight or a daylight-saving change.
      _nextRefresh = Timer(const Duration(hours: 6), _refresh);
    } on Object {
      // A missing zone or unreadable preference must not reuse a prior
      // owner's plan or schedule at an invented time.
      if (current()) {
        await reconcile(const []).catchError((Object _, StackTrace _) {});
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    _nextRefresh?.cancel();
    unawaited(_deliverySubscription?.cancel());
    unawaited(_recordedSubscription?.cancel());
    if (_supported) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
