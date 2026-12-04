import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/localization/app_localizations.dart';
import '../../app/localization/bil_locale_names.dart';
import '../../app/localization/bil_locale_policy.dart';
import '../../app/localization/diary_recorded_wake_copy.dart';
import '../../data/database/app_database.dart';
import '../../data/database/date_keys.dart';
import '../../data/database/nutrient_evidence.dart';
import '../../data/repositories/food_repository.dart';
import '../../data/repositories/meal_repository.dart';
import '../../data/repositories/preferences_repository.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../cloud_platform/services/local_data_account_boundary.dart';
import '../cloud_platform/services/web_diary_sync.dart';
import '../community/services/community_owner_operation.dart';
import '../daily_log/domain/diary_day_policy.dart';
import '../daily_log/domain/diary_meal_slot.dart';
import '../daily_log/presentation/daily_log_nutrition_evidence.dart';
import '../daily_log/domain/diary_day_observation.dart';
import '../daily_log/providers/diary_day_policy_configuration.dart'
    show diaryDayTimeZonesProvider;
import '../nutrition/presentation/nutrition_entry_fields.dart'
    show parseNutritionNumber;
import '../specialist/specialist_share_adapters.dart';
import '../specialist/specialist_proposal_draft_store.dart';
import '../specialist/specialist_share_page.dart';
import '../specialist/specialist_share_repository.dart';
import 'google_health_qa_action.dart';
import 'google_health_qa_link.dart';
import 'web_diary_activity.dart';
import 'web_diary_auth_redirect.dart';
import 'web_diary_copy.dart';
import 'web_diary_day_selection.dart';
import 'web_diary_print.dart';

part 'web_diary_auth.dart';
part 'web_diary_language.dart';
part 'web_diary_portion_action.dart';
part 'web_diary_restore_day_action.dart';
part 'web_diary_specialist_draft_action.dart';

final class _WebDiaryPage extends ConsumerStatefulWidget {
  const _WebDiaryPage({
    required this.client,
    required this.ownerId,
    required this.clock,
    this.googleHealthQa,
    super.key,
  });
  final SupabaseClient client;
  final String ownerId;
  final DateTime Function() clock;
  final GoogleHealthQaConfiguration? googleHealthQa;
  @override
  ConsumerState<_WebDiaryPage> createState() => _WebDiaryPageState();
}

final class _WebDiaryPageState extends ConsumerState<_WebDiaryPage> {
  late final _database = AppDatabase(localOwnerId: widget.ownerId);
  late final _meals = MealRepository(_database);
  late final _foods = FoodRepository(_database);
  late final _binding = LocalDataAccountBoundary(
    _database,
  ).bindAuthenticatedOwner(widget.ownerId);
  late final _sync = WebDiarySync(
    client: widget.client,
    database: _database,
    ownerId: widget.ownerId,
    pageIsCurrent: () => _current,
  );
  final _query = TextEditingController();
  final _selection = WebDiaryDaySelection();
  DateTime? _date;
  Stream<List<MealWithItems>>? _day;
  WebDiaryActivitySyncReport? _activityReport;
  Future<WebDiaryActivityDay?>? _activity;
  int _activityRound = 0;
  Timer? _boundary;
  late final StreamSubscription<AuthState> _authEvents;
  StreamSubscription<DiaryDayPolicy>? _policyEvents;
  bool _retired = false, _policyPending = true;
  String _meal = 'breakfast';
  bool _busy = false;
  _DiaryStatus? _status;
  List<Food> _results = const [];
  int _searchTicket = 0;

  bool get _current =>
      mounted &&
      !_retired &&
      signedWebDiaryOwner(widget.client.auth.currentSession) == widget.ownerId;

  @override
  void initState() {
    super.initState();
    _authEvents = widget.client.auth.onAuthStateChange.listen((event) {
      final session = communityOwnerEventSession(
        event,
        widget.client.auth.currentSession,
      );
      if (signedWebDiaryOwner(session) != widget.ownerId) _retire();
    }, onError: (Object _) => _retire());
    unawaited(_watchPolicy());
  }

  Future<void> _watchPolicy() async {
    try {
      final binding = await _binding;
      if (!_current || binding.requiresAccountResolution) return;
      _policyEvents = watchWebDiaryDayPolicy(
        database: _database,
        ownerId: widget.ownerId,
        isCurrent: () => _current,
        loadLocations: () => ref.read(diaryDayTimeZonesProvider.future),
      ).listen(_setPolicy, onError: (Object _) => _setPolicy(null));
    } on Object {
      _setPolicy(null);
    }
  }

  void _setPolicy(DiaryDayPolicy? policy) {
    if (!_current) return;
    setState(() {
      _policyPending = false;
      _selection.policy = policy;
      _refreshDay();
    });
  }

  void _refreshDay() {
    final now = widget.clock();
    final implicit = _selection.currentAssignment(now);
    final next = _selection.dateAt(now);
    if (next != _date) {
      _date = next;
      _day = next == null ? null : _meals.watchMealsForDate(next);
      _refreshActivity();
    }
    _boundary?.cancel();
    if (implicit == null) return;
    final delay = implicit.nextBoundaryInstant.difference(
      implicit.eventInstant,
    );
    if (delay > Duration.zero) {
      _boundary = Timer(delay, () {
        if (_current) setState(_refreshDay);
      });
    }
  }

  void _retire() {
    if (!mounted || _retired) return;
    setState(() {
      _retired = true;
      _clearActivity();
    });
  }

  void _clearActivity() {
    _activityRound++;
    _activityReport = null;
    _activity = null;
  }

  void _refreshActivity() {
    final report = _activityReport;
    final day = _date;
    final round = _activityRound;
    _activity =
        day == null ||
            report == null ||
            (!report.waterReady && !report.exerciseReady)
        ? null
        : WebDiaryActivityDay.read(
            database: _database,
            ownerId: widget.ownerId,
            day: day,
            waterReady: report.waterReady,
            exerciseReady: report.exerciseReady,
            isCurrent: () =>
                _current && _activityRound == round && _date == day,
          );
  }

  static final _firstDate = DateTime.utc(1900);
  static final _lastDate = DateTime.utc(2100);

  Future<void> _chooseDay() async {
    if (!_current || _busy) return;
    final selected = await showDatePicker(
      context: context,
      initialDate: _date ?? widget.clock(),
      firstDate: _firstDate,
      lastDate: _lastDate,
    );
    if (selected != null && _current && !_busy) _selectDay(selected);
  }

  void _selectDay(DateTime date) {
    if (!_current || _busy) return;
    setState(() {
      _selection.choose(date);
      _refreshDay();
    });
  }

  @override
  void dispose() {
    _retired = true;
    _boundary?.cancel();
    unawaited(_authEvents.cancel());
    unawaited(_policyEvents?.cancel());
    _query.dispose();
    unawaited(_database.close());
    super.dispose();
  }

  Future<void> _search() async {
    final query = _query.text.trim(), ticket = ++_searchTicket;
    if (query.isEmpty) {
      setState(() => _results = const []);
      return;
    }
    try {
      final matches = await _foods.search(query, limit: 24);
      if (_current && ticket == _searchTicket) {
        setState(() => _results = matches);
      }
    } on Object {
      if (_current && ticket == _searchTicket) {
        setState(() => _results = const []);
      }
    }
  }

  Future<void> _act(Future<_DiaryStatus?> Function() operation) async {
    if (_busy || !_current) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final status = await operation();
      if (_current) setState(() => _status = status);
    } on Object {
      if (_current) {
        setState(
          () => _status = _message(
            'Could not complete the change.',
            'تعذّر إكمال التغيير.',
          ),
        );
      }
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _synchronize() => _act(() async {
    setState(_clearActivity);
    WebDiaryActivitySyncReport activity;
    try {
      activity = await _sync.runActivity();
    } on Object {
      activity = (
        waterReady: false,
        exerciseReady: false,
        partial: true,
        attempted: true,
      );
    }
    if (!_current) return null;
    setState(() {
      _activityReport = activity;
      _refreshActivity();
    });
    // Apply exercise occurrences before the nutrition restore can close a day.
    final outcome = await _sync.run();
    if (!mounted || !_current) return null;
    if (outcome.completed && !activity.partial) {
      return _message('Diary synchronized.', 'تمت مزامنة اليوميات.');
    }
    if (outcome.conflicts > 0) {
      return _message(
        'Two changes overlap. This browser kept your edits and paused their upload.',
        'يوجد تعارض بين تعديلين. احتفظ هذا المتصفح بتعديلاتك وأوقف رفعها مؤقتًا.',
      );
    }
    if (outcome.reason == 'nutrition_consent_required' ||
        outcome.reason == 'consentMissing') {
      return _message(
        'Enable nutrition backup in BIL’s privacy settings, then try again.',
        'فعّل النسخ الاحتياطي للتغذية من إعدادات الخصوصية في BIL ثم حاول مجددًا.',
      );
    }
    if (outcome.reason == 'mobile_backup_key_required') {
      return _message(
        'Complete one nutrition sync in BIL on your phone first.',
        'أكمل مزامنة التغذية في BIL على هاتفك أولًا.',
      );
    }
    return _message(
      'Sync paused. Your edits are saved here.',
      'توقفت المزامنة مؤقتًا. تعديلاتك محفوظة هنا.',
    );
  });

  String _mealName(String type, {String? recordedName}) => switch (type) {
    'breakfast' => _text(context, 'Breakfast', 'الفطور'),
    'lunch' => _text(context, 'Lunch', 'الغداء'),
    'dinner' => _text(context, 'Dinner', 'العشاء'),
    _ when isCustomDiaryMealSlotId(type) =>
      recordedName != null &&
              recordedName.trim().isNotEmpty &&
              recordedName != type
          ? recordedName
          : context.strings.text('Meal'),
    _ => _text(context, 'Snacks', 'وجبات خفيفة'),
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_text(context, 'BIL Diary', 'يوميات BIL')),
      actions: [
        _languageMenu(context),
        if (widget.googleHealthQa case final configuration?)
          GoogleHealthQaAction(
            client: widget.client,
            config: configuration,
            ownerId: widget.ownerId,
            clock: widget.clock,
            useArabic: _localeTag(context) == 'ar',
          ),
        if (specialistSharingEnabled)
          IconButton(
            tooltip: _text(
              context,
              'Specialist sharing',
              'المشاركة مع الأخصائي',
            ),
            icon: const Icon(Icons.person_add_alt),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SpecialistSharePage(
                  gateway: SupabaseSpecialistShareGateway(widget.client),
                  loadDraftStore: _loadSpecialistDraftStore,
                  loadSnapshot: (owner, period, scopes, isCurrent) async {
                    final binding = await _binding;
                    if (!_current ||
                        !isCurrent() ||
                        binding.requiresAccountResolution) {
                      throw const SpecialistSessionChanged();
                    }
                    return loadSpecialistJournalSnapshot(
                      _database,
                      owner,
                      period,
                      scopes,
                      isCurrent,
                    );
                  },
                ),
              ),
            ),
          ),
        TextButton(
          onPressed: () =>
              widget.client.auth.signOut(scope: SignOutScope.local),
          child: Text(_text(context, 'Sign out', 'خروج')),
        ),
      ],
    ),
    body: FutureBuilder<LocalDataAccountBinding>(
      future: _binding,
      builder: (context, binding) {
        if (!_current ||
            binding.hasError ||
            binding.data?.requiresAccountResolution == true) {
          return Center(
            child: Text(
              _text(
                context,
                'Unable to open this account’s diary.',
                'تعذّر فتح يوميات هذا الحساب.',
              ),
            ),
          );
        }
        if (!binding.hasData || _policyPending) {
          return const Center(child: CircularProgressIndicator());
        }
        final date = _date;
        if (date == null) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : _chooseDay,
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(
                    _text(context, 'Choose a diary date', 'اختر تاريخ اليومية'),
                  ),
                ),
                _restoreDaySettingButton(context),
                if (_busy) const CircularProgressIndicator(),
                if (_status != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(_text(context, _status!.en, _status!.ar)),
                  ),
              ],
            ),
          );
        }
        return StreamBuilder<List<MealWithItems>>(
          key: ValueKey(date),
          stream: _day,
          builder: (context, snapshot) => _body(date, snapshot),
        );
      },
    ),
  );

  Widget _body(DateTime date, AsyncSnapshot<List<MealWithItems>> snapshot) {
    final groups = snapshot.data ?? const [];
    final evidence = DailyLogNutritionEvidence.forMeals(groups);
    String total(TrackedNutrient nutrient) =>
        _wholeNumber(context, evidence.total(nutrient, emptyAsZero: true));
    final kcal = total(TrackedNutrient.calories);
    final protein = total(TrackedNutrient.protein);
    final carbs = total(TrackedNutrient.carbohydrates);
    final fat = total(TrackedNutrient.fat);
    final dateLabel = MaterialLocalizations.of(context).formatFullDate(date);
    final previous = WebDiaryDaySelection.step(date, -1);
    final next = WebDiaryDaySelection.step(date, 1);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                IconButton(
                  onPressed: _busy || previous.isBefore(_firstDate)
                      ? null
                      : () => _selectDay(previous),
                  icon: Icon(rtl ? Icons.chevron_right : Icons.chevron_left),
                  tooltip: _text(context, 'Previous day', 'اليوم السابق'),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(dateLabel),
                  onPressed: _busy ? null : _chooseDay,
                ),
                IconButton(
                  onPressed: _busy || next.isAfter(_lastDate)
                      ? null
                      : () => _selectDay(next),
                  icon: Icon(rtl ? Icons.chevron_left : Icons.chevron_right),
                  tooltip: _text(context, 'Next day', 'اليوم التالي'),
                ),
                if (_selection.policy != null)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _selection.followCurrentDay();
                            _refreshDay();
                          }),
                    child: Text(_text(context, 'Today', 'اليوم')),
                  ),
                FilledButton.icon(
                  onPressed: _busy ? null : _synchronize,
                  icon: const Icon(Icons.sync),
                  label: Text(_text(context, 'Sync diary', 'زامن اليوميات')),
                ),
                _restoreDaySettingButton(context),
                OutlinedButton.icon(
                  onPressed: snapshot.hasData
                      ? () => _print(dateLabel, groups, [
                          _valueText(
                            context,
                            '{value} kcal',
                            '{value} سعرة',
                            kcal,
                          ),
                          _valueText(
                            context,
                            '{value} g protein',
                            '{value} غ بروتين',
                            protein,
                          ),
                          _valueText(
                            context,
                            '{value} g carbs',
                            '{value} غ كارب',
                            carbs,
                          ),
                          _valueText(
                            context,
                            '{value} g fat',
                            '{value} غ دهون',
                            fat,
                          ),
                        ])
                      : null,
                  icon: const Icon(Icons.print_outlined),
                  label: Text(_text(context, 'Print day', 'طباعة اليوم')),
                ),
              ],
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_status != null)
              Semantics(
                liveRegion: true,
                child: Text(_text(context, _status!.en, _status!.ar)),
              ),
            const SizedBox(height: 16),
            Text(
              _text(context, 'Daily progress', 'تقدّم اليوم'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (snapshot.hasError)
              Text(
                _text(
                  context,
                  'Could not read this day.',
                  'تعذرت قراءة هذا اليوم.',
                ),
              ),
            if (snapshot.hasData)
              Wrap(
                spacing: 22,
                runSpacing: 8,
                children: [
                  Text(
                    _valueText(context, '{value} kcal', '{value} سعرة', kcal),
                  ),
                  Text(
                    _valueText(
                      context,
                      '{value} g protein',
                      '{value} غ بروتين',
                      protein,
                    ),
                  ),
                  Text(
                    _valueText(
                      context,
                      '{value} g carbs',
                      '{value} غ كارب',
                      carbs,
                    ),
                  ),
                  Text(
                    _valueText(context, '{value} g fat', '{value} غ دهون', fat),
                  ),
                ],
              ),
            if (_activity case final readback?)
              WebDiaryActivityPanel(
                key: ValueKey((dayKeyFor(date), _activityRound)),
                readback: readback,
              ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _meal,
              decoration: InputDecoration(
                labelText: _text(context, 'Meal', 'الوجبة'),
              ),
              items: [
                for (final type in const [
                  'breakfast',
                  'lunch',
                  'dinner',
                  'snack',
                ])
                  DropdownMenuItem(value: type, child: Text(_mealName(type))),
              ],
              onChanged: _busy
                  ? null
                  : (value) {
                      if (value != null) setState(() => _meal = value);
                    },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _query,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                labelText: _text(
                  context,
                  'Search synced foods',
                  'ابحث في الأطعمة المتزامنة',
                ),
                suffixIcon: IconButton(
                  onPressed: _search,
                  icon: const Icon(Icons.search),
                  tooltip: _text(context, 'Search', 'بحث'),
                ),
              ),
            ),
            for (final food in _results)
              ListTile(
                title: Text(food.name),
                trailing: const Icon(Icons.add),
                enabled: !_busy,
                onTap: () => _portion(add: food),
              ),
            const SizedBox(height: 12),
            for (final group in groups) ...[
              Text(
                _mealName(group.meal.type, recordedName: group.meal.name),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final item in group.items)
                ListTile(
                  title: Text(
                    group.foodsById[item.foodId]?.name ??
                        _text(context, 'Logged food', 'طعام مسجل'),
                  ),
                  subtitle: _loggedCalories(item, group.ownerKey),
                  trailing: IconButton(
                    onPressed: _busy ? null : () => _portion(edit: item),
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: _text(context, 'Edit quantity', 'تعديل الكمية'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _loggedCalories(MealItem item, String? ownerKey) {
    final calories = _itemCalories(item, ownerKey);
    return Text(_valueText(context, '{value} kcal', '{value} سعرة', calories));
  }

  String _itemCalories(MealItem item, String? ownerKey) {
    final value = DailyLogNutritionEvidence.forItems([
      item,
    ], ownerKey: ownerKey).total(TrackedNutrient.calories);
    return _wholeNumber(context, value);
  }

  void _print(String date, List<MealWithItems> groups, List<String> totals) {
    if (!_current) return;
    final title = _valueText(
      context,
      'Daily diary · {value}',
      'اليوميات · {value}',
      date,
    );
    final lines = [
      totals.join(' · '),
      for (final group in groups) ...[
        _mealName(group.meal.type, recordedName: group.meal.name),
        for (final item in group.items)
          '${group.foodsById[item.foodId]?.name ?? _text(context, 'Logged food', 'طعام مسجل')} · ${_itemCalories(item, group.ownerKey)} ${_text(context, 'kcal', 'سعرة')}',
      ],
    ];
    if (!printWebDiary(
      title,
      lines,
      rtl: Directionality.of(context) == TextDirection.rtl,
      localeTag: _localeTag(context),
    )) {
      setState(
        () => _status = _message(
          'The browser blocked the print window.',
          'حجب المتصفح نافذة الطباعة.',
        ),
      );
    }
  }
}
