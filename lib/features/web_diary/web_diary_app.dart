import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/database/app_database.dart';
import '../../data/database/nutrient_evidence.dart';
import '../../data/repositories/food_repository.dart';
import '../../data/repositories/meal_repository.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../cloud_platform/services/local_data_account_boundary.dart';
import '../cloud_platform/services/web_diary_sync.dart';
import '../daily_log/presentation/daily_log_nutrition_evidence.dart';
import '../nutrition/presentation/nutrition_entry_fields.dart'
    show parseNutritionNumber;
import '../specialist/specialist_share_adapters.dart';
import '../specialist/specialist_share_page.dart';
import '../specialist/specialist_share_repository.dart';
import 'web_diary_print.dart';

String _text(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

final class WebDiaryApp extends StatelessWidget {
  const WebDiaryApp({this.client, super.key});
  final SupabaseClient? client;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Body Intelligence Log',
    debugShowCheckedModeBanner: false,
    supportedLocales: const [Locale('en'), Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF174985)),
      useMaterial3: true,
      visualDensity: VisualDensity.standard,
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    home: client == null
        ? Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: Text(
                  _text(
                    context,
                    'Private diary unavailable',
                    'اليوميات الخاصة غير متاحة',
                  ),
                ),
              ),
            ),
          )
        : _WebDiaryAuth(client: client!),
  );
}

final class _WebDiaryAuth extends StatefulWidget {
  const _WebDiaryAuth({required this.client});
  final SupabaseClient client;
  @override
  State<_WebDiaryAuth> createState() => _WebDiaryAuthState();
}

final class _WebDiaryAuthState extends State<_WebDiaryAuth> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  String? _sentTo;
  bool _busy = false, _error = false;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    if (_busy) return;
    final email = _email.text.trim(), code = _code.text.trim(), sent = _sentTo;
    if (sent == null ? !email.contains('@') : code.isEmpty) return;
    setState(() {
      _busy = true;
      _error = false;
    });
    try {
      if (sent == null) {
        await widget.client.auth.signInWithOtp(
          email: email,
          shouldCreateUser: false,
        );
        if (mounted) setState(() => _sentTo = email);
      } else {
        await widget.client.auth.verifyOTP(
          email: sent,
          token: code,
          type: OtpType.email,
        );
        if (mounted) {
          _code.clear();
          setState(() => _sentTo = null);
        }
      }
    } on Object {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: widget.client.auth.onAuthStateChange,
    builder: (context, _) {
      final owner = signedWebDiaryOwner(widget.client.auth.currentSession);
      if (owner != null) {
        return _WebDiaryPage(
          key: ValueKey(owner),
          client: widget.client,
          ownerId: owner,
        );
      }
      final sent = _sentTo != null;
      return Scaffold(
        appBar: AppBar(
          title: Text(_text(context, 'Private diary', 'يومياتي الخاصة')),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                Text(
                  _text(
                    context,
                    'Sign in to view your diary',
                    'سجّل الدخول لعرض يومياتك',
                  ),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: sent ? _code : _email,
                  key: ValueKey(sent),
                  keyboardType: sent
                      ? TextInputType.number
                      : TextInputType.emailAddress,
                  autofillHints: [
                    sent ? AutofillHints.oneTimeCode : AutofillHints.email,
                  ],
                  decoration: InputDecoration(
                    labelText: sent
                        ? _text(context, 'Email code', 'رمز البريد')
                        : _text(context, 'BIL email', 'بريد حساب BIL'),
                  ),
                  onSubmitted: (_) => _continue(),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _busy ? null : _continue,
                  child: Text(
                    sent
                        ? _text(context, 'Verify code', 'تأكيد الرمز')
                        : _text(
                            context,
                            'Send sign-in code',
                            'إرسال رمز الدخول',
                          ),
                  ),
                ),
                if (sent)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _code.clear();
                            _sentTo = null;
                            _error = false;
                          }),
                    child: Text(
                      _text(
                        context,
                        'Change email or resend',
                        'تغيير البريد أو إعادة الإرسال',
                      ),
                    ),
                  ),
                if (_error)
                  Text(
                    _text(
                      context,
                      'Sign-in could not be completed. Try again.',
                      'تعذّر إكمال تسجيل الدخول. حاول مجددًا.',
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

final class _WebDiaryPage extends StatefulWidget {
  const _WebDiaryPage({required this.client, required this.ownerId, super.key});
  final SupabaseClient client;
  final String ownerId;
  @override
  State<_WebDiaryPage> createState() => _WebDiaryPageState();
}

final class _WebDiaryPageState extends State<_WebDiaryPage> {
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
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  late Stream<List<MealWithItems>> _day = _meals.watchMealsForDate(_date);
  String _meal = 'breakfast';
  bool _busy = false;
  String? _status;
  List<Food> _results = const [];
  int _searchTicket = 0;

  bool get _current =>
      mounted &&
      signedWebDiaryOwner(widget.client.auth.currentSession) == widget.ownerId;

  @override
  void dispose() {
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

  Future<void> _act(Future<String?> Function() operation) async {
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
          () => _status = _text(
            context,
            'Could not complete the change.',
            'تعذّر إكمال التغيير.',
          ),
        );
      }
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _portion({Food? add, MealItem? edit}) => _act(() async {
    final date = _date, meal = _meal;
    var quantity = '${edit?.quantity ?? add!.servingSize}';
    var submitted = false;
    final saved = await showDialog<double>(
      context: context,
      builder: (context) => BilPearlMaterialAlertDialog(
        title: Text(_text(context, 'Quantity', 'الكمية')),
        content: TextFormField(
          initialValue: quantity,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (value) => quantity = value,
          decoration: InputDecoration(
            labelText:
                add?.servingUnit ??
                _text(context, 'Existing unit', 'الوحدة الحالية'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              if (submitted) return;
              submitted = true;
              Navigator.pop(context);
            },
            child: Text(_text(context, 'Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () {
              if (submitted) return;
              final amount = parseNutritionNumber(quantity);
              if (amount != null && amount > 0 && amount <= 100000) {
                submitted = true;
                Navigator.pop(context, amount);
              }
            },
            child: Text(_text(context, 'Save', 'حفظ')),
          ),
        ],
      ),
    );
    if (!_current || saved == null) return null;
    if (edit != null) {
      await _meals.updateMealItem(id: edit.id, quantity: saved);
    } else {
      await _meals.addReviewedMealItemsAtomically(
        date: date,
        mealType: meal,
        items: [(foodId: add!.id, quantity: saved)],
        quantitiesInGrams: add.servingUnit == 'g',
      );
    }
    if (!mounted || !_current) return null;
    _query.clear();
    _results = const [];
    _searchTicket++;
    return _text(
      context,
      'Saved on this device. Sync to update your other device.',
      'حُفظ على هذا الجهاز. زامِن لتحديث جهازك الآخر.',
    );
  });

  Future<void> _synchronize() => _act(() async {
    final outcome = await _sync.run();
    if (!mounted || !_current) return null;
    if (outcome.completed) {
      return _text(context, 'Diary synchronized.', 'تمت مزامنة اليوميات.');
    }
    if (outcome.conflicts > 0) {
      return _text(
        context,
        'Two changes overlap. This browser kept your edits and paused their upload.',
        'يوجد تعارض بين تعديلين. احتفظ هذا المتصفح بتعديلاتك وأوقف رفعها مؤقتًا.',
      );
    }
    if (outcome.reason == 'nutrition_consent_required' ||
        outcome.reason == 'consentMissing') {
      return _text(
        context,
        'Enable nutrition backup in BIL’s privacy settings, then try again.',
        'فعّل النسخ الاحتياطي للتغذية من إعدادات الخصوصية في BIL ثم حاول مجددًا.',
      );
    }
    if (outcome.reason == 'mobile_backup_key_required') {
      return _text(
        context,
        'Complete one nutrition sync in BIL on your phone first.',
        'أكمل مزامنة التغذية في BIL على هاتفك أولًا.',
      );
    }
    return _text(
      context,
      'Sync paused. Your edits are saved here.',
      'توقفت المزامنة مؤقتًا. تعديلاتك محفوظة هنا.',
    );
  });

  String _mealName(String type) => switch (type) {
    'breakfast' => _text(context, 'Breakfast', 'الفطور'),
    'lunch' => _text(context, 'Lunch', 'الغداء'),
    'dinner' => _text(context, 'Dinner', 'العشاء'),
    _ => _text(context, 'Snacks', 'وجبات خفيفة'),
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_text(context, 'BIL Diary', 'يوميات BIL')),
      actions: [
        if (specialistSharingEnabled)
          IconButton(
            tooltip: specialistText(
              context,
              'Specialist sharing',
              'المشاركة مع الأخصائي',
            ),
            icon: const Icon(Icons.person_add_alt),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SpecialistSharePage(
                  gateway: SupabaseSpecialistShareGateway(widget.client),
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
        if (!binding.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return StreamBuilder<List<MealWithItems>>(
          key: ValueKey(_date),
          stream: _day,
          builder: (context, snapshot) => _body(snapshot),
        );
      },
    ),
  );

  Widget _body(AsyncSnapshot<List<MealWithItems>> snapshot) {
    final groups = snapshot.data ?? const [];
    final evidence = DailyLogNutritionEvidence.forMeals(groups);
    String total(TrackedNutrient nutrient) =>
        evidence.total(nutrient, emptyAsZero: true)?.round().toString() ?? '—';
    final kcal = total(TrackedNutrient.calories);
    final protein = total(TrackedNutrient.protein);
    final carbs = total(TrackedNutrient.carbohydrates);
    final fat = total(TrackedNutrient.fat);
    final dateLabel = MaterialLocalizations.of(context).formatFullDate(_date);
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
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(dateLabel),
                  onPressed: _busy
                      ? null
                      : () async {
                          final date = await showDatePicker(
                            context: context,
                            initialDate: _date,
                            firstDate: DateTime(1900),
                            lastDate: DateTime(2100),
                          );
                          if (_current && date != null && date != _date) {
                            setState(() {
                              _date = date;
                              _day = _meals.watchMealsForDate(_date);
                            });
                          }
                        },
                ),
                FilledButton.icon(
                  onPressed: _busy ? null : _synchronize,
                  icon: const Icon(Icons.sync),
                  label: Text(_text(context, 'Sync diary', 'زامن اليوميات')),
                ),
                OutlinedButton.icon(
                  onPressed: snapshot.hasData
                      ? () => _print(dateLabel, groups, [
                          _text(context, '$kcal kcal', '$kcal سعرة'),
                          _text(
                            context,
                            '$protein g protein',
                            '$protein غ بروتين',
                          ),
                          _text(context, '$carbs g carbs', '$carbs غ كارب'),
                          _text(context, '$fat g fat', '$fat غ دهون'),
                        ])
                      : null,
                  icon: const Icon(Icons.print_outlined),
                  label: Text(_text(context, 'Print day', 'طباعة اليوم')),
                ),
              ],
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_status != null)
              Semantics(liveRegion: true, child: Text(_status!)),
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
                  Text(_text(context, '$kcal kcal', '$kcal سعرة')),
                  Text(
                    _text(context, '$protein g protein', '$protein غ بروتين'),
                  ),
                  Text(_text(context, '$carbs g carbs', '$carbs غ كارب')),
                  Text(_text(context, '$fat g fat', '$fat غ دهون')),
                ],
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
                _mealName(group.meal.type),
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
    return Text(_text(context, '$calories kcal', '$calories سعرة'));
  }

  String _itemCalories(MealItem item, String? ownerKey) {
    final value = DailyLogNutritionEvidence.forItems([
      item,
    ], ownerKey: ownerKey).total(TrackedNutrient.calories);
    return value?.round().toString() ?? '—';
  }

  void _print(String date, List<MealWithItems> groups, List<String> totals) {
    if (!_current) return;
    final title = _text(context, 'Daily diary · $date', 'اليوميات · $date');
    final lines = [
      totals.join(' · '),
      for (final group in groups) ...[
        _mealName(group.meal.type),
        for (final item in group.items)
          '${group.foodsById[item.foodId]?.name ?? _text(context, 'Logged food', 'طعام مسجل')} · ${_itemCalories(item, group.ownerKey)} ${_text(context, 'kcal', 'سعرة')}',
      ],
    ];
    if (!printWebDiary(
      title,
      lines,
      rtl: Directionality.of(context) == TextDirection.rtl,
    )) {
      setState(
        () => _status = _text(
          context,
          'The browser blocked the print window.',
          'حجب المتصفح نافذة الطباعة.',
        ),
      );
    }
  }
}
