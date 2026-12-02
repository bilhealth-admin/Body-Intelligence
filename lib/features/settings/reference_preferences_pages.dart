import '../../shared/widgets/bil_pearl_feature_welcome.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_expansion_indicator.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../../shared/widgets/bil_pearl_alert_dialog.dart';
import '../../shared/widgets/bil_navigation_feedback.dart';
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import '../nutrition/presentation/nutrition_entry_fields.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/environment/app_environment.dart';
import '../../app/localization/app_localizations.dart';
import '../../app/services/app_settings_provider.dart';
import '../../data/repositories/preferences_repository.dart';
import '../profile/providers/user_profile_provider.dart';
import '../nutrition/domain/macro_goal_editor.dart';
import '../dashboard/providers/dashboard_preferences_provider.dart';
import '../nutrition/domain/nutrient_daily_references.dart';
import '../nutrition/domain/nutrition_goal_snapshot.dart';
import '../nutrition/providers/nutrition_goal_snapshot_provider.dart';
import '../nutrition/providers/nutrition_goal_defaults_provider.dart';
import '../commerce/domain/commerce_entitlement.dart';
import '../commerce/domain/subscription_state.dart';
import '../commerce/providers/commerce_providers.dart';
import 'data/diary_sharing_support_repository.dart';
import '../visual_2026/bil_calm_visual_scope.dart';

part 'reference_preferences_controls.dart';
part 'reference_preferences_number_field.dart';
part 'reference_preferences_numeric.dart';
part 'reference_preferences_macros.dart';
part 'reference_preferences_goal_legacy.dart';
part 'reference_preferences_goal_sources.dart';
part 'reference_preferences_goal_writes.dart';
part 'reference_preferences_goal_editor_help.dart';
part 'reference_preferences_email.dart';
part 'reference_preferences_appearance.dart';

final _macroLockProvider = StreamProvider.family<bool, String>(
  (ref, key) => ref
      .watch(preferencesRepositoryProvider)
      .watch(key)
      .map((value) => value == 'true'),
);

bool diarySharingAccessKeyLengthIsValid(String key) {
  final characterCount = key.runes.length;
  return characterCount >= 16 && characterCount <= 128;
}

class ReferenceDiarySettingsPage extends ConsumerWidget {
  const ReferenceDiarySettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _PreferenceListPage(
      title: _diaryText(context, 'Diary settings'),
      children: const [
        _PremiumFeature(
          'Show carbs, protein and fat by meal',
          'View carbs, protein and fat by gram or percent.',
          '/settings/diary/macro-display',
        ),
        _StoredSwitch(
          'diary.showAllMeals',
          'Show all meals in diary tabs',
          true,
        ),
        _StoredSwitch(
          'diary.multiAddByDefault',
          'Use multi-add by default',
          false,
        ),
        _StoredSwitch('diary.foodInsights', 'Show diary food insights', true),
        _StoredSwitch(
          'diary.alwaysShowWater',
          'Always show water in diary',
          true,
        ),
        _PreferenceRoute('Default search tab', '/settings/diary/search-tab'),
        _PreferenceRoute('Diary sharing', '/settings/diary/sharing'),
        _PreferenceRoute('Customize meal names', '/settings/diary/meal-names'),
        _StoredChoice(
          'diary.nutrientDashboard',
          'Customize nutrient dashboard',
          ['Calories and macros', 'Heart healthy', 'Low carb', 'Custom'],
          'Calories and macros',
        ),
        _StoredSwitch('diary.useNetCarbs', 'Track net carbs', false),
        _StoredSwitch(
          'diary.showFoodTimestamps',
          'Show food timestamps',
          false,
        ),
      ],
    );
  }
}

class _PreferenceRoute extends StatelessWidget {
  const _PreferenceRoute(this.label, this.route);
  final String label, route;
  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(_diaryText(context, label)),
    trailing: const BilNavigationFeedback(
      child: Icon(Icons.chevron_right_rounded),
    ),
    onTap: () => context.push(route),
  );
}

class ReferenceUnitPreferencesPage extends ConsumerWidget {
  const ReferenceUnitPreferencesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _PreferenceListPage(
      title: _diaryText(context, 'Unit preferences'),
      children: const [
        _SectionLabel('Weight'),
        _StoredChoice('units.weight', 'Weight', [
          'Pounds',
          'Kilograms',
          'Stone',
        ], 'Kilograms'),
        _SectionLabel('Height'),
        _StoredChoice('units.height', 'Height', [
          'Feet/Inches',
          'Centimeters',
        ], 'Centimeters'),
        _SectionLabel('Distance'),
        _StoredChoice('units.distance', 'Distance', [
          'Miles',
          'Kilometers',
        ], 'Kilometers'),
        _SectionLabel('Energy'),
        _StoredChoice('units.energy', 'Energy', [
          'Calories',
          'Kilojoules',
        ], 'Calories'),
        _SectionLabel('Water'),
        _StoredChoice('units.water', 'Water', [
          'Cups',
          'Milliliters',
          'Fluid ounces',
        ], 'Milliliters'),
      ],
    );
  }
}

class ReferenceDiarySearchTabPage extends ConsumerStatefulWidget {
  const ReferenceDiarySearchTabPage({super.key});
  @override
  ConsumerState<ReferenceDiarySearchTabPage> createState() =>
      _DiarySearchTabState();
}

class _DiarySearchTabState extends ConsumerState<ReferenceDiarySearchTabPage> {
  String selected = 'my_foods';
  bool loading = true;
  bool saving = false;
  Object? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final value = await ref
          .read(preferencesRepositoryProvider)
          .get('diary.defaultSearchTab');
      if (!mounted) return;
      setState(() {
        if (const {'my_foods', 'meals', 'recipes'}.contains(value)) {
          selected = value!;
        }
        loading = false;
      });
    } catch (caught) {
      if (mounted) {
        setState(() {
          loading = false;
          error = caught;
        });
      }
    }
  }

  Future<void> _select(String value) async {
    if (saving || loading || error != null || value == selected) return;
    final previous = selected;
    setState(() {
      selected = value;
      saving = true;
    });
    try {
      await ref
          .read(preferencesRepositoryProvider)
          .set('diary.defaultSearchTab', value);
    } catch (_) {
      if (mounted) {
        setState(() => selected = previous);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.strings.text('Could not save changes.')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: loading
        ? Scaffold(
            appBar: AppBar(
              title: Text(_diaryText(context, 'Default search tab')),
            ),
            body: const Center(child: BilFeatureWelcomeStatus()),
          )
        : error != null
        ? Scaffold(
            appBar: AppBar(
              title: Text(_diaryText(context, 'Default search tab')),
            ),
            body: Center(
              child: FilledButton.icon(
                onPressed: _load,
                icon: const BilNavigationFeedback(
                  child: Icon(Icons.refresh_rounded),
                ),
                label: Text(context.strings.text('Retry')),
              ),
            ),
          )
        : _ChoiceScaffold(
            title: _diaryText(context, 'Default search tab'),
            options: const ['my_foods', 'meals', 'recipes'],
            selected: selected,
            enabled: !saving,
            label: (value) => _diaryText(context, value),
            onSelected: _select,
          ),
  );
}

final diarySharingClientProvider = Provider<SupabaseClient?>(
  (ref) =>
      AppEnvironment.supabaseRuntimeReady ? Supabase.instance.client : null,
);

class ReferenceDiarySharingPage extends ConsumerStatefulWidget {
  const ReferenceDiarySharingPage({super.key});
  @override
  ConsumerState<ReferenceDiarySharingPage> createState() =>
      _DiarySharingState();
}

class _DiarySharingState extends ConsumerState<ReferenceDiarySharingPage> {
  static const _sharingImpact =
      'If you share your diary, your weight and eating habits may be visible to the people you choose.';

  String _sharingImpactText(BuildContext context) =>
      _diaryCopy[Localizations.localeOf(
        context,
      ).languageCode]?['sharing_warning'] ??
      context.strings.text(_sharingImpact);

  String selected = 'private';
  String? _accessKeyHash;
  bool loading = true;
  bool saving = false;
  bool _prompting = false;
  Object? error;
  @override
  void initState() {
    super.initState();
    ref.listenManual(preferencesRepositoryProvider, (_, _) => _loadSharing());
    _loadSharing();
  }

  Future<void> _loadSharing() async {
    setState(() {
      loading = true;
      error = null;
    });
    final repository = ref.read(preferencesRepositoryProvider);
    bool isCurrent() =>
        mounted &&
        identical(ref.read(preferencesRepositoryProvider), repository);
    try {
      final values = await Future.wait([
        repository.get('diary.sharing'),
        repository.get('diary.sharingKeySha256'),
      ]);
      if (!isCurrent()) return;
      setState(() {
        final value = values.first;
        selected =
            const {'private', 'public', 'friends', 'locked'}.contains(value)
            ? value!
            : 'private';
        _accessKeyHash = values.last;
        loading = false;
      });
    } catch (caught) {
      if (isCurrent()) {
        setState(() {
          loading = false;
          error = caught;
        });
      }
    }
  }

  Future<void> _select(String value) async {
    if (_prompting ||
        saving ||
        loading ||
        error != null ||
        (value == selected && value != 'locked')) {
      return;
    }
    final preferences = ref.read(preferencesRepositoryProvider);
    final client = ref.read(diarySharingClientProvider);
    final session = client?.auth.currentSession;
    if (preferences.localOwnerId != session?.user.id) return;
    bool isCurrent() =>
        mounted &&
        identical(ref.read(preferencesRepositoryProvider), preferences) &&
        identical(ref.read(diarySharingClientProvider), client) &&
        identical(client?.auth.currentSession, session);

    if (value != 'private' && session == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.strings.text('Sign in to manage cloud sync.')),
        ),
      );
      return;
    }

    String? accessKeyHash;
    if (value == 'public' || value == 'friends') {
      _prompting = true;
      try {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => BilPearlAlertDialog(
            title: Text(_diaryText(dialogContext, 'Diary sharing')),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_diaryText(dialogContext, value)),
                const SizedBox(height: 8),
                Text(_sharingImpactText(dialogContext)),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(_diaryText(dialogContext, 'Cancel')),
              ),
              FilledButton(
                key: const Key('diary-sharing-confirm'),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(_diaryText(dialogContext, 'Save')),
              ),
            ],
          ),
        );
        if (confirmed != true || !isCurrent()) return;
      } finally {
        _prompting = false;
      }
    }

    if (value == 'locked') {
      if (!mounted) return;
      _prompting = true;
      final controller = TextEditingController();
      final key = await showDialog<String>(
        context: context,
        builder: (dialogContext) => BilPearlMaterialAlertDialog(
          title: Text(_diaryText(context, 'Create access key')),
          content: TextField(
            controller: controller,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 128,
            decoration: InputDecoration(
              labelText: _diaryText(context, 'Access key'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(_diaryText(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: Text(_diaryText(context, 'Save')),
            ),
          ],
        ),
      );
      controller.dispose();
      _prompting = false;
      if (!isCurrent()) return;
      if (key == null || !diarySharingAccessKeyLengthIsValid(key)) {
        if (mounted && key != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                _diaryText(context, 'Key must contain 16 to 128 characters'),
              ),
            ),
          );
        }
        return;
      }
      accessKeyHash = sha256.convert(utf8.encode(key)).toString();
    }

    final cloudRepository = client == null || session == null
        ? null
        : DiarySharingSupportRepository(client);
    final previous = selected;
    final previousAccessKeyHash = _accessKeyHash;
    setState(() => saving = true);
    try {
      if (session != null) {
        await cloudRepository?.setDiarySharing(
          session: session,
          visibility: value,
          accessKeySha256: accessKeyHash,
        );
      }
      if (!isCurrent()) return;
      await preferences.mutateIfUnchanged(
        expected: const {},
        isCurrent: isCurrent,
        set: {'diary.sharing': value, 'diary.sharingKeySha256': ?accessKeyHash},
        remove: accessKeyHash == null
            ? const ['diary.sharingKeySha256']
            : const [],
      );
      if (mounted && isCurrent()) {
        setState(() {
          selected = value;
          _accessKeyHash = accessKeyHash;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_diaryText(context, 'Saved'))));
      }
    } catch (_) {
      // If the local commit fails after the server accepted the new policy,
      // restore the previous server policy so the UI never reports a stale
      // privacy choice. A failed rollback is intentionally swallowed; the
      // original failure remains the actionable result for the user.
      if (isCurrent() && session != null) {
        try {
          await cloudRepository?.setDiarySharing(
            session: session,
            visibility: previous,
            accessKeySha256: previous == 'locked'
                ? previousAccessKeyHash
                : null,
          );
        } on Object {
          // Best-effort consistency rollback.
        }
      }
      if (mounted && isCurrent()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.strings.text('Could not save changes.')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      appBar: AppBar(title: Text(_diaryText(context, 'Diary sharing'))),
      body: loading
          ? const Center(child: BilFeatureWelcomeStatus())
          : error != null
          ? Center(
              child: FilledButton.icon(
                onPressed: _loadSharing,
                icon: const BilNavigationFeedback(
                  child: Icon(Icons.refresh_rounded),
                ),
                label: Text(context.strings.text('Retry')),
              ),
            )
          : ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(_sharingImpactText(context)),
                ),
                for (final option in const [
                  'private',
                  'friends',
                  'public',
                  'locked',
                ])
                  ListTile(
                    key: Key('diary-sharing-$option'),
                    title: Text(_diaryText(context, option)),
                    trailing: selected == option
                        ? option == 'locked'
                              ? const Icon(Icons.key_rounded)
                              : const Icon(Icons.check_rounded)
                        : null,
                    onTap: saving ? null : () => _select(option),
                  ),
                if (saving)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    child: BilFeatureWelcomeStatus(),
                  ),
              ],
            ),
    ),
  );
}

class ReferenceMealNamesPage extends ConsumerWidget {
  const ReferenceMealNamesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repository = ref.watch(preferencesRepositoryProvider);
    return _MealNamesEditor(key: ObjectKey(repository), repository: repository);
  }
}

class _MealNamesEditor extends ConsumerStatefulWidget {
  const _MealNamesEditor({super.key, required this.repository});

  final PreferencesRepository repository;

  @override
  ConsumerState<_MealNamesEditor> createState() => _MealNamesState();
}

class _MealNamesState extends ConsumerState<_MealNamesEditor> {
  static const _defaults = ['Breakfast', 'Lunch', 'Dinner', 'Snack'];
  final controllers = List.generate(4, (_) => TextEditingController());

  // A missing entry is untouched. An entry with null restores localization.
  // An entry with an empty string deliberately hides the meal slot.
  final _draftNames = <int, String?>{};
  List<String?>? _storedNames;
  bool loading = true;
  bool saving = false;
  Object? loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_storedNames != null) _showStoredAndDefaultNames();
  }

  String _keyFor(int index) => 'diary.mealName.$index';

  String _defaultName(int index) => _diaryText(context, _defaults[index]);

  Future<List<String?>> _readNames() => Future.wait([
    for (var i = 0; i < controllers.length; i++)
      widget.repository.get(_keyFor(i)),
  ]);

  void _showStoredAndDefaultNames() {
    final saved = _storedNames!;
    for (var i = 0; i < controllers.length; i++) {
      if (_draftNames[i] != null) continue;
      final display = _draftNames.containsKey(i)
          ? _defaultName(i)
          : saved[i] ?? _defaultName(i);
      if (controllers[i].text != display) controllers[i].text = display;
    }
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      loadError = null;
    });
    try {
      final values = await _readNames();
      if (!mounted) return;
      setState(() {
        _storedNames = values;
        _showStoredAndDefaultNames();
        loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        loading = false;
        loadError = error;
      });
    }
  }

  void _restoreDefault(int index) {
    setState(() {
      _draftNames[index] = null;
      controllers[index].text = _defaultName(index);
    });
  }

  @override
  void dispose() {
    for (final c in controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final saved = _storedNames;
    if (saving || saved == null || _draftNames.isEmpty) return;
    final set = <String, String>{};
    final remove = <String>[];
    final expected = <String, String?>{};
    final nextNames = List<String?>.of(saved);
    for (final entry in _draftNames.entries) {
      final value = entry.value?.trim();
      final key = _keyFor(entry.key);
      if (value == saved[entry.key]) continue;
      if (value == null) {
        remove.add(key);
      } else {
        set[key] = value;
      }
      expected[key] = saved[entry.key];
      nextNames[entry.key] = value;
    }
    setState(() => saving = true);
    var committed = false;
    try {
      committed = await widget.repository.mutateIfUnchanged(
        expected: expected,
        set: set,
        remove: remove,
        isCurrent: () =>
            mounted &&
            identical(
              ref.read(preferencesRepositoryProvider),
              widget.repository,
            ),
      );
      if (!mounted) return;
      final current = committed ? nextNames : await _readNames();
      if (!mounted) return;
      setState(() {
        _storedNames = current;
        if (committed) _draftNames.clear();
        _showStoredAndDefaultNames();
      });
    } catch (_) {
      committed = false;
    } finally {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              committed
                  ? _diaryText(context, 'Saved')
                  : context.strings.text('Could not save changes.'),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      appBar: AppBar(
        title: Text(_diaryText(context, 'Customize meal names')),
        actions: [
          TextButton(
            onPressed: loading || saving || _draftNames.isEmpty ? null : _save,
            child: Text(_diaryText(context, 'Save')),
          ),
        ],
      ),
      body: loading
          ? const Center(child: BilFeatureWelcomeStatus())
          : loadError != null
          ? Center(
              child: FilledButton.icon(
                onPressed: _load,
                icon: const BilNavigationFeedback(
                  child: Icon(Icons.refresh_rounded),
                ),
                label: Text(context.strings.text('Retry')),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  _diaryText(
                    context,
                    'Customize the four supported meal names. Empty slots are hidden from the diary.',
                  ),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < controllers.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextField(
                      key: ValueKey('meal-name-field-$i'),
                      controller: controllers[i],
                      enabled: !saving,
                      maxLength: 40,
                      onChanged: (value) =>
                          setState(() => _draftNames[i] = value),
                      decoration: InputDecoration(
                        labelText: '${_diaryText(context, 'Meal')} ${i + 1}',
                        suffixIcon:
                            (_draftNames.containsKey(i)
                                    ? _draftNames[i]
                                    : _storedNames![i]) !=
                                null
                            ? IconButton(
                                key: ValueKey('meal-name-reset-$i'),
                                tooltip: _diaryText(
                                  context,
                                  'Restore default meal name',
                                ),
                                onPressed: saving
                                    ? null
                                    : () => _restoreDefault(i),
                                icon: const Icon(Icons.restart_alt_rounded),
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
    ),
  );
}
