import '../../../shared/widgets/bil_page_heading.dart';
import 'package:body_intelligence_log/shared/widgets/bil_refresh_indicator.dart';
import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_arrow.dart';
import '../../../shared/widgets/bil_pearl_popup_menu.dart';
import '../../../app/theme/bil_navigation_press_style.dart';
import '../../../shared/widgets/bil_pearl_material.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/localization/bil_locale_policy.dart';
import '../../../app/localization/runtime_copy_release_polish.dart';
import '../../../data/database/database_provider.dart';
import '../../commerce/domain/subscription_state.dart';
import '../../commerce/domain/commerce_plan.dart';
import '../../commerce/presentation/premium_collection_item_gate.dart';
import '../../commerce/presentation/premium_label_badge.dart';
import '../../commerce/presentation/premium_route_glass_gate.dart';
import '../../commerce/providers/commerce_providers.dart';
import '../../daily_log/providers/daily_log_provider.dart';
import '../../daily_log/providers/diary_capture_day.dart';
import '../domain/static_workout_artwork.dart';
import '../domain/workout_source_link.dart';
import '../domain/gym_six_month_plan.dart';
import '../domain/wellness_content_pack.dart';
import '../domain/workout_routine_contract.dart';
import '../domain/workout_free_preview_policy.dart';
import '../repositories/gym_six_month_plan_repository.dart';
import '../services/wellness_content_pack_manager.dart';
import '../services/wellness_media_cache.dart';
import '../services/wellness_video_resume.dart';
import 'workout_access_policy.dart';
import 'wellness_copy.dart';
import 'wellness_tools_pages.dart' show DiaryWorkoutEntry;
import 'workout_video_group_copy.dart';
import '../../visual_2026/bil_calm_visual_scope.dart';

part 'bil_workout_routines_list.dart';
part 'bil_workout_offline_banner.dart';
part 'bil_workout_routine_details.dart';
part 'bil_workout_routine_media.dart';
part 'bil_workout_fullscreen_copy.dart';
part 'bil_workout_fullscreen_video.dart';
part 'bil_workout_video_access_gate.dart';
part 'bil_workout_fullscreen_view.dart';
part 'bil_workout_routine_presenters.dart';
part 'bil_workout_routine_visuals.dart';
part 'bil_custom_workout_routines.dart';
part 'bil_workout_routines_states.dart';
part 'bil_workout_routines_library.dart';
part 'bil_workout_videos_wall.dart';

enum _WorkoutLibraryScope { all, gym, home }

enum _WorkoutLibraryAction { programs, downloads }

typedef WorkoutLibraryLoader =
    Future<List<WellnessContentItem>> Function(String locale);
typedef WorkoutLogHandler = Future<void> Function(WellnessContentItem workout);
typedef CustomRoutineWriter = Future<bool> Function(List<String> encodedRows);
typedef GymPlanLoader = Future<GymSixMonthPlan> Function();

SubscriptionState? _usableVerifiedSubscription(
  AsyncValue<SubscriptionState> snapshot,
) => snapshot.when(
  data: (value) => value,
  error: (_, _) => null,
  loading: () => null,
);

/// A verified, offline-first workout-routine browser.
///
/// The page only renders release-approved discovery items or installed items
/// that passed [WellnessContentPackManager]'s trusted-item boundary. Discovery
/// rows contain no executable routine steps or playable downloaded media. A
/// video surface is shown as playable only when an installed item carries
/// integrity metadata for licensed media; an image or an unverified URL is
/// never presented as a workout video.
class BilWorkoutRoutinesPage extends ConsumerStatefulWidget {
  const BilWorkoutRoutinesPage({
    super.key,
    this.manager,
    this.loader,
    this.onLogWorkout,
    this.mediaCache,
    this.customRoutineWriter,
    this.gymPlanLoader,
    this.offline = false,
    this.initialItemId,
    this.diaryEntry,
    this.returnToCallerAfterInitialItem = false,
  });

  final WellnessContentPackManager? manager;
  final WorkoutLibraryLoader? loader;
  final WorkoutLogHandler? onLogWorkout;
  final WellnessMediaCache? mediaCache;
  final CustomRoutineWriter? customRoutineWriter;
  final GymPlanLoader? gymPlanLoader;
  final String? initialItemId;
  final DiaryWorkoutEntry? diaryEntry;

  /// Set only for verified movement opened from an active Smart Plan session.
  /// Normal library browsing and ordinary deep links are unaffected.
  final bool returnToCallerAfterInitialItem;

  /// Set by the owning connectivity provider. Installed packs remain usable
  /// while this is true; no remote availability is inferred by this page.
  final bool offline;

  @override
  ConsumerState<BilWorkoutRoutinesPage> createState() =>
      _BilWorkoutRoutinesPageState();
}

class _BilWorkoutRoutinesPageState extends ConsumerState<BilWorkoutRoutinesPage>
    with SingleTickerProviderStateMixin {
  static const _routineIdsKey = 'bil.saved_workout_routine_ids.v1';
  static const _customRoutinesKey = 'bil.custom_workout_routines.v1';
  static const _emptyInjectedGymPlan = GymSixMonthPlan(
    sourcePath: 'injected-catalog',
    sourceContractId: 'injected-catalog',
    sourceSha256: '',
    releaseManifestPath: 'injected-catalog',
    releaseManifestSha256: '',
    months: [],
    sessions: [],
    warmups: GymPlanWarmups(exerciseIds: [], groups: []),
    libraryPages: [],
    exerciseIds: [],
  );

  late final WellnessContentPackManager _manager =
      widget.manager ?? WellnessContentPackManager();
  late final WellnessMediaCache _mediaCache =
      widget.mediaCache ?? WellnessMediaCache();
  late final TabController _tabs;
  late final DiaryWorkoutEntry? _diaryEntry;
  final _searchController = TextEditingController();
  Future<List<WellnessContentItem>>? _items;
  Future<GymSixMonthPlan>? _gymPlan;
  String? _loadedLocale;
  String _query = '';
  String? _category;
  _WorkoutLibraryScope _scope = _WorkoutLibraryScope.all;
  _WorkoutPresenterFilter _presenterFilter = _WorkoutPresenterFilter.all;
  Set<String> _routineIds = const {};
  List<_CustomWorkoutRoutine> _customRoutines = const [];
  bool _customMutationBusy = false;
  bool _initialItemHandled = false;

  /// Owns UI mutations initiated by the split library-surface extension.
  void _mutateWorkoutLibrary(VoidCallback mutation) {
    if (mounted) setState(mutation);
  }

  @override
  void initState() {
    super.initState();
    _diaryEntry = widget.diaryEntry;
    _tabs = TabController(length: 2, vsync: this)..addListener(_onTabChanged);
    _loadRoutineIds();
  }

  Future<GymSixMonthPlan> _loadBundledGymPlan() async {
    const repository = GymSixMonthPlanRepository();
    final sources = await Future.wait([
      rootBundle.loadString(GymSixMonthPlanRepository.artifactPath),
      rootBundle.loadString(GymSixMonthPlanRepository.releaseManifestPath),
    ]);
    return repository.parse(
      sources[0],
      releaseManifestBytes: utf8.encode(sources[1]),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    if (_loadedLocale == locale) return;
    _loadedLocale = locale;
    _reload();
  }

  @override
  void dispose() {
    _tabs
      ..removeListener(_onTabChanged)
      ..dispose();
    _searchController.dispose();
    if (widget.mediaCache == null) _mediaCache.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (!_tabs.indexIsChanging && mounted) setState(() {});
  }

  Future<void> _loadRoutineIds() async {
    final preferences = await SharedPreferences.getInstance();
    if (!mounted) return;
    final custom = <_CustomWorkoutRoutine>[];
    final customIds = <String>{};
    for (final encoded
        in preferences.getStringList(_customRoutinesKey) ?? const <String>[]) {
      try {
        final routine = _CustomWorkoutRoutine.fromJson(
          jsonDecode(encoded) as Map<String, dynamic>,
        );
        if (customIds.add(routine.id)) custom.add(routine);
      } catch (_) {
        // Ignore only the malformed entry; keep every valid user routine.
      }
    }
    setState(() {
      _routineIds = (preferences.getStringList(_routineIdsKey) ?? const [])
          .toSet();
      _customRoutines = custom;
    });
  }

  Future<bool> _persistCustomRoutines(List<_CustomWorkoutRoutine> next) async {
    if (_customMutationBusy) return false;
    setState(() => _customMutationBusy = true);
    try {
      final encoded = next
          .map((routine) => jsonEncode(routine.toJson()))
          .toList(growable: false);
      final customWriter = widget.customRoutineWriter;
      final saved = customWriter != null
          ? await customWriter(encoded)
          : await (await SharedPreferences.getInstance()).setStringList(
              _customRoutinesKey,
              encoded,
            );
      if (!saved) throw StateError('Preference write was rejected.');
      if (mounted) setState(() => _customRoutines = next);
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _copy(
                context,
                'The routine could not be saved. Try again.',
                'تعذّر حفظ الروتين. حاول مجددًا.',
              ),
            ),
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _customMutationBusy = false);
    }
  }

  void _reload() {
    final locale = _loadedLocale ?? 'en';
    setState(() {
      _gymPlan = null;
      _items =
          widget.loader?.call(locale) ??
          _manager.loadWorkoutLibraryItems(locale: locale);
    });
  }

  Future<void> _toggleRoutine(WellnessContentItem item) async {
    final next = {..._routineIds};
    final saved = !next.remove(item.stableId);
    if (saved) next.add(item.stableId);
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList(_routineIdsKey, next.toList()..sort());
      if (!mounted) return;
      setState(() => _routineIds = next);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved
                ? _copy(context, 'Saved to My Routines', 'حُفظ في روتيناتي')
                : _copy(
                    context,
                    'Removed from My Routines',
                    'أُزيل من روتيناتي',
                  ),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _copy(
              context,
              'The routine could not be saved. Try again.',
              'تعذّر حفظ الروتين. حاول مجددًا.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _logTrustedRoutine(WellnessContentItem item) async {
    final subscription = _usableVerifiedSubscription(
      ref.read(verifiedSubscriptionAccessProvider),
    );
    if (!workoutItemAccessGranted(item, subscription)) {
      throw StateError(
        '${item.minimumAccess.name.toUpperCase()} access is required.',
      );
    }
    final customHandler = widget.onLogWorkout;
    if (customHandler != null) {
      await customHandler(item);
      return;
    }
    await _appendRoutine({
      'kind': 'trusted_workout_routine',
      'id': item.stableId,
      'title': item.title,
      'durationMinutes': item.durationMinutes,
      'source': item.sourceUrl.toString(),
    });
  }

  Future<void> _logCustomRoutine(
    _CustomWorkoutRoutine routine,
    List<WellnessContentItem> acceptedItems,
  ) async {
    if (acceptedItems.isEmpty) {
      throw StateError('No trusted movements are available.');
    }
    await _appendRoutine({
      'kind': 'custom_workout_routine',
      'id': routine.id,
      'title': routine.name,
      'movementIds': acceptedItems.map((item) => item.id).toList(),
      'movementCount': acceptedItems.length,
    });
  }

  Future<void> _appendRoutine(Map<String, Object?> fields) async {
    final diaryEntry = _diaryEntry;
    final database = ref.read(databaseProvider);
    final repository = ref.read(dailyLogRepositoryProvider);
    bool current() =>
        mounted &&
        (diaryEntry?.isCurrent() ?? true) &&
        identical(ref.read(dailyLogRepositoryProvider), repository);

    if (!current()) throw StateError('diary_workout_visit_retired');
    final occurredAt = ref.read(dailyLogCalendarClockProvider)();
    final day = await resolveDiaryCaptureDay(
      container: ProviderScope.containerOf(context, listen: false),
      database: database,
      isCurrent: current,
      enteredAt: occurredAt,
      explicitDate: diaryEntry?.date,
    );
    if (day == null || !current()) {
      throw StateError('diary_workout_visit_retired');
    }
    final evidence = await captureLocalDiaryDayEvidence(
      day,
      occurredAt: occurredAt,
    );
    if (!current()) throw StateError('diary_workout_visit_retired');
    final entry = jsonEncode({
      ...fields,
      'recordedAt': occurredAt.toUtc().toIso8601String(),
    });
    await repository.appendRecordedExerciseNotes(
      date: day.localDisplayDate,
      encodedEntries: [entry],
      evidence: evidence,
      isCurrent: current,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Keep paid rows fail-closed while entitlement is loading and rebuild the
    // library immediately if the verified server snapshot changes.
    ref.watch(verifiedSubscriptionAccessProvider);
    final future = _items;
    final pageTitle = _workoutHubCopy(context, 'Workouts');
    final titleStyle = bilPageHeadingStyle(context);
    final titleMeasure =
        TextPainter(
          text: TextSpan(text: pageTitle, style: titleStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.localeOf(context),
        )..layout(
          maxWidth:
              (MediaQuery.sizeOf(context).width -
                      MediaQuery.paddingOf(context).horizontal -
                      56 -
                      48 -
                      32)
                  .clamp(1.0, double.infinity),
        );
    final toolbarHeight = (titleMeasure.height + 16).clamp(
      kToolbarHeight,
      double.infinity,
    );
    titleMeasure.dispose();
    return BilCalmVisualScope(
      builder: (context) => Scaffold(
        appBar: AppBar(
          toolbarHeight: toolbarHeight,
          titleSpacing: 16,
          leading: IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => context.canPop()
                ? context.pop()
                : context.go('/wellness-library'),
            icon: const BilCrystalArrow(child: BackButtonIcon()),
          ),
          title: Text(
            pageTitle,
            key: const ValueKey('workout-videos-routines-title'),
            maxLines: 10,
            softWrap: true,
            overflow: TextOverflow.visible,
            style: titleStyle,
          ),
          actions: [
            bilPearlPopupMenuButton<_WorkoutLibraryAction>(
              key: const ValueKey('workout-library-options'),
              tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (action) => context.push(
                switch (action) {
                  _WorkoutLibraryAction.programs => '/wellness/workouts/log',
                  _WorkoutLibraryAction.downloads => '/wellness/content-packs',
                },
                extra: action == _WorkoutLibraryAction.programs
                    ? _diaryEntry
                    : null,
              ),
              itemBuilder: (context) => [
                PopupMenuItem(
                  key: const ValueKey('workout-programs-action'),
                  value: _WorkoutLibraryAction.programs,
                  child: Text(
                    _copy(context, 'Wellness programs', 'برامج العافية'),
                  ),
                ),
                PopupMenuItem(
                  key: const ValueKey('workout-packs-action'),
                  value: _WorkoutLibraryAction.downloads,
                  child: Text(
                    WorkoutRoutinesStateCopy.of(context).manageReviewedPacks,
                  ),
                ),
              ],
            ),
          ],
          bottom: TabBar(
            controller: _tabs,
            tabs: [
              Tab(text: _copy(context, 'Explore', 'استكشف')),
              Tab(text: _workoutHubCopy(context, 'My plans')),
            ],
          ),
        ),
        body: future == null
            ? const Center(child: BilFeatureWelcomeStatus())
            : FutureBuilder<List<WellnessContentItem>>(
                future: future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const _WorkoutLibraryLoading();
                  }
                  if (snapshot.hasError) {
                    return _WorkoutLibraryError(
                      offline: widget.offline,
                      onRetry: _reload,
                    );
                  }
                  final items = snapshot.data ?? const <WellnessContentItem>[];
                  _scheduleInitialItem(items);
                  return FutureBuilder<GymSixMonthPlan>(
                    // Attach the error boundary when starting this load. A
                    // previously started future could fail while the outer
                    // library was still loading, before it had a listener.
                    future: _gymPlan ??= Future.sync(
                      () =>
                          widget.gymPlanLoader?.call() ??
                          (widget.loader == null
                              ? _loadBundledGymPlan()
                              : Future.value(_emptyInjectedGymPlan)),
                    ),
                    builder: (context, planSnapshot) {
                      if (planSnapshot.connectionState !=
                          ConnectionState.done) {
                        return const _WorkoutLibraryLoading();
                      }
                      if (planSnapshot.hasError || planSnapshot.data == null) {
                        return _WorkoutLibraryError(
                          offline: widget.offline,
                          onRetry: _reload,
                        );
                      }
                      return _buildLibrary(items, planSnapshot.data!);
                    },
                  );
                },
              ),
      ),
    );
  }

  Future<void> _showCustomRoutineBuilder(
    List<WellnessContentItem> items,
  ) async {
    await showBilPearlBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: !_customMutationBusy,
      enableDrag: !_customMutationBusy,
      builder: (_) => _CustomWorkoutRoutineBuilder(
        items: items,
        onSave: (routine) =>
            _persistCustomRoutines([..._customRoutines, routine]),
      ),
    );
  }

  Future<void> _deleteCustomRoutine(_CustomWorkoutRoutine routine) async {
    await _persistCustomRoutines(
      _customRoutines
          .where((item) => item.id != routine.id)
          .toList(growable: false),
    );
  }

  Future<void> _openDetails(WellnessContentItem item) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BilWorkoutRoutineDetailsPage(
          item: item,
          initiallySaved: _routineIds.contains(item.stableId),
          onToggleSaved: () => _toggleRoutine(item),
          onLogWorkout: _logTrustedRoutine,
          mediaCache: _mediaCache,
          offline: widget.offline,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openInitialItemDetails(WellnessContentItem item) async {
    await _openDetails(item);
    if (!mounted || !widget.returnToCallerAfterInitialItem) return;
    // Only unwind our own library route after its detail has closed. Do not
    // pop another destination if the user navigated away while it was open.
    if (ModalRoute.of(context)?.isCurrent == true && context.canPop()) {
      context.pop();
    }
  }

  void _scheduleInitialItem(List<WellnessContentItem> items) {
    if (_initialItemHandled) return;
    final requested = widget.initialItemId?.trim();
    if (requested == null || requested.isEmpty) {
      _initialItemHandled = true;
      return;
    }
    final matches = items.where((item) => item.stableId == requested);
    if (matches.isEmpty) {
      _initialItemHandled = true;
      return;
    }
    final item = matches.first;
    final access = ref.read(verifiedSubscriptionAccessProvider);
    final verified = access.asData?.value;
    // A paid deep link is an intent, not proof of a Free subscription. Keep
    // that intent until the real authority resolves; build observes this
    // provider and retries without opening Plans for a loading paid member.
    if (!WorkoutFreePreviewPolicy.isPreview(item) &&
        (access.isLoading ||
            access.hasError ||
            verified?.authority != EntitlementAuthority.verifiedServer)) {
      return;
    }
    _initialItemHandled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentAccess = ref.read(verifiedSubscriptionAccessProvider);
      final latest = currentAccess.asData?.value;
      if (!WorkoutFreePreviewPolicy.isPreview(item) &&
          (currentAccess.isLoading ||
              currentAccess.hasError ||
              latest?.authority != EntitlementAuthority.verifiedServer)) {
        _initialItemHandled = false;
        return;
      }
      // A deep link opens its requested detail, never an unsolicited paywall.
      // The detail retains its real content gate and explicit upgrade action.
      unawaited(_openInitialItemDetails(item));
    });
  }

  bool _isLocked(WellnessContentItem item) {
    final subscription = _usableVerifiedSubscription(
      ref.read(verifiedSubscriptionAccessProvider),
    );
    return !workoutItemAccessGranted(item, subscription);
  }
}
