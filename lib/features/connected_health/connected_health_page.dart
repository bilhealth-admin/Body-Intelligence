import '../../shared/widgets/bil_compact_activity_indicator.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_expansion_indicator.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_arrow.dart';
import '../../shared/widgets/bil_pearl_material.dart';
import '../../shared/widgets/bil_navigation_feedback.dart';
import '../commerce/presentation/optional_access_offer.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/premium_design_tokens.dart';
import '../../app/localization/app_localizations.dart';
import '../../app/theme/bil_semantic_icons.dart';
import '../../app/theme/bil_flat_icon.dart';
import '../../app/localization/runtime_copy_connected_health.dart';
import '../../shared/widgets/premium_surface.dart';
import '../commerce/domain/commerce_plan.dart';
import '../commerce/domain/subscription_state.dart';
import '../commerce/providers/commerce_providers.dart';
import '../global_platform/fitness_devices/ble_fitness_device_platform.dart';
import '../global_platform/fitness_devices/fitness_ble_release_policy.dart';
import '../global_platform/wearables/diary/wearable_diary_controls.dart';
import 'connected_health_model.dart';
import 'connected_health_display_scope.dart';
import 'connected_health_copy.dart';
import 'device_compatibility.dart';
import 'providers/connected_health_provider.dart';
import 'providers/fitness_device_provider.dart';
import 'widgets/food_name_health_sync_card.dart';
import 'widgets/live_health_watch.dart';
import 'widgets/apple_health_permission_review.dart';
import 'widgets/connected_health_access_status.dart';
import 'widgets/apple_water_export_control.dart';
import '../visual_2026/bil_calm_visual_scope.dart';

part 'connected_health_components.dart';
part 'connected_health_signal_row.dart';
part 'connected_health_source_card.dart';
part 'connected_health_page_search.dart';

@visibleForTesting
bool connectedHealthCanRequestPermissions(ConnectedHealthStatus status) =>
    status == ConnectedHealthStatus.permissionRequired ||
    status == ConnectedHealthStatus.permissionDenied;

// Android can report current system grants separately from a BIL request.
bool _hasHealthSourceReadAccess(ConnectedHealthSnapshot snapshot) =>
    kIsWeb ||
    defaultTargetPlatform != TargetPlatform.android ||
    (snapshot.bilReadRequestRecorded == true &&
        snapshot.androidReadPermissionGranted == true);

String connectedHealthStatusText(
  BuildContext context,
  ConnectedHealthStatus status,
) {
  String tr(String en, String ar) => connectedHealthText(context, en, ar);
  return switch (status) {
    ConnectedHealthStatus.unavailable => tr(
      'Unavailable on this device.',
      'غير متاح على هذا الجهاز.',
    ),
    ConnectedHealthStatus.updateRequired => tr(
      'The health provider must be installed or updated.',
      'يلزم تثبيت مصدر الصحة أو تحديثه.',
    ),
    ConnectedHealthStatus.permissionRequired => tr(
      'BIL needs explicit permission before reading health data.',
      'يحتاج BIL إلى إذن صريح قبل قراءة البيانات الصحية.',
    ),
    ConnectedHealthStatus.permissionDenied => tr(
      'Permission was denied. You can grant it later in system settings.',
      'تم رفض الإذن. يمكنك منحه لاحقًا من إعدادات النظام.',
    ),
    ConnectedHealthStatus.authorizationRequested => tr(
      'The Health access request completed. Apple does not reveal read permission status; only records it provides will appear.',
      'اكتمل طلب الوصول إلى الصحة. لا تكشف Apple حالة إذن القراءة؛ لن تظهر إلا السجلات التي يوفرها النظام.',
    ),
    ConnectedHealthStatus.ready => tr(
      'Ready to synchronize.',
      'جاهز للمزامنة.',
    ),
    ConnectedHealthStatus.syncing => tr(
      'Synchronizing now.',
      'تتم المزامنة الآن.',
    ),
    ConnectedHealthStatus.synchronized => tr(
      'Connected and synchronized.',
      'متصل ومتزامن.',
    ),
    ConnectedHealthStatus.degraded => tr(
      'The native source could not be reached. Local data was not affected.',
      'تعذر الوصول إلى المصدر الأصلي. البيانات المحلية لم تتأثر.',
    ),
  };
}

class ConnectedHealthPage extends ConsumerStatefulWidget {
  const ConnectedHealthPage({super.key});

  @override
  ConsumerState<ConnectedHealthPage> createState() =>
      _ConnectedHealthPageState();
}

class _ConnectedHealthPageState extends ConsumerState<ConnectedHealthPage>
    with WidgetsBindingObserver {
  bool _connectedOnly = false;
  bool _refreshAfterSystemSettings = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Apps & Devices is the explicit entry point for native health status.
    // Do not construct the dashboard/coach with a HealthKit read in flight.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(connectedHealthProvider.notifier).refresh());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_refreshAfterSystemSettings) {
      return;
    }
    _refreshAfterSystemSettings = false;
    // A page observer can receive resume before the controller observes it.
    scheduleMicrotask(() {
      if (!mounted) return;
      unawaited(ref.read(connectedHealthProvider.notifier).refresh());
    });
  }

  Future<void> _openSystemSettings() async {
    _refreshAfterSystemSettings = true;
    await ref.read(connectedHealthProvider.notifier).openSystemSettings();
  }

  @override
  Widget build(BuildContext context) {
    String tr(String en, String ar) => connectedHealthText(context, en, ar);
    final state = ref.watch(connectedHealthProvider);
    final subscription = ref.watch(verifiedSubscriptionAccessProvider);
    final verified = subscription.asData?.value;
    final confirmedFree = ref.watch(verifiedFreePresentationProvider);
    final fitnessDevicesUnlocked =
        verified?.authority == EntitlementAuthority.verifiedServer &&
        verified?.plan != CommercePlan.free;
    final pageTitle = defaultTargetPlatform == TargetPlatform.android
        ? tr('Health Connect', 'Health Connect')
        : tr('Apps & Devices', 'التطبيقات والأجهزة');
    final titleStyle =
        Theme.of(context).appBarTheme.titleTextStyle ??
        Theme.of(context).textTheme.titleLarge!;
    // These are the explicit AppBar slot widths below, not a text scale-down.
    final availableTitleWidth = math.max(
      1.0,
      MediaQuery.sizeOf(context).width - 56 - 96 - 32,
    );
    final toolbarHeight = math.max(
      56.0,
      _healthTextHeight(context, pageTitle, titleStyle, availableTitleWidth) +
          16,
    );
    final tabStyle = Theme.of(
      context,
    ).textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w800);
    final tabWidth = MediaQuery.sizeOf(context).width / 2;
    final tabHeight = math.max(
      54.0,
      math.max(
            _healthTextHeight(context, tr('All', 'الكل'), tabStyle, tabWidth),
            _healthTextHeight(
              context,
              tr('Connected', 'المتصلة'),
              tabStyle,
              tabWidth,
            ),
          ) +
          16,
    );

    return BilCalmVisualScope(
      builder: (context) => Scaffold(
        appBar: AppBar(
          leadingWidth: 56,
          titleSpacing: 16,
          toolbarHeight: toolbarHeight,
          leading: IconButton(
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/dashboard'),
            icon: const BilCrystalArrow(child: BackButtonIcon()),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          ),
          title: Text(
            pageTitle,
            key: const Key('connected-health-page-title'),
            style: titleStyle,
            maxLines: 10,
            softWrap: true,
            overflow: TextOverflow.visible,
          ),
          actions: [
            SizedBox(
              width: 48,
              child: IconButton(
                tooltip: tr('Connection capabilities', 'قدرات الاتصال'),
                onPressed: () => context.push('/connected-health/capabilities'),
                icon: const Icon(Icons.fact_check_outlined),
              ),
            ),
            SizedBox(
              width: 48,
              child: IconButton(
                tooltip: tr('Search connections', 'بحث في الاتصالات'),
                onPressed: () => _showConnectionSearch(context),
                icon: const Icon(Icons.search_rounded),
              ),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: Size.fromHeight(tabHeight),
            child: Row(
              children: [
                Expanded(
                  child: _ConnectionTab(
                    label: tr('All', 'الكل'),
                    selected: !_connectedOnly,
                    height: tabHeight,
                    onTap: () => setState(() => _connectedOnly = false),
                  ),
                ),
                Expanded(
                  child: _ConnectionTab(
                    label: tr('Connected', 'المتصلة'),
                    selected: _connectedOnly,
                    height: tabHeight,
                    onTap: () => setState(() => _connectedOnly = true),
                  ),
                ),
              ],
            ),
          ),
        ),
        body: _connectedOnly
            ? _ConnectedSourcesView(
                snapshot: state,
                onConnect: () => setState(() => _connectedOnly = false),
              )
            : SafeArea(
                child: Semantics(
                  container: true,
                  label: tr('Health Hub', 'المركز الصحي'),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
                    children: [
                      const WearableDiaryControl(),
                      state.when(
                        loading: () =>
                            const Center(child: BilCompactActivityIndicator()),
                        error: (_, _) => PremiumSurface(
                          dashboardGlass: true,
                          child: Text(
                            tr(
                              'Health Hub status could not be read.',
                              'تعذر قراءة حالة المركز الصحي.',
                            ),
                          ),
                        ),
                        data: (snapshot) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // A verified phone source is sufficient; a watch
                            // is an optional data producer, not an access gate.
                            if (_hasHealthSourceReadAccess(snapshot) &&
                                liveHealthWatchCanShowMetrics(snapshot)) ...[
                              PremiumSurface(
                                key: const Key(
                                  'connected-health-live-watch-card',
                                ),
                                dashboardGlass: true,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            tr(
                                              'Fitness readings',
                                              'قراءات اللياقة',
                                            ),
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleLarge
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w900,
                                                ),
                                          ),
                                        ),
                                        IconButton(
                                          key: const Key(
                                            'connected-health-watch-refresh',
                                          ),
                                          tooltip: tr(
                                            'Sync now',
                                            'تحديث الساعة',
                                          ),
                                          onPressed: snapshot.isBusy
                                              ? null
                                              : () => ref
                                                    .read(
                                                      connectedHealthProvider
                                                          .notifier,
                                                    )
                                                    .synchronize(),
                                          icon: const BilNavigationFeedback(
                                            child: Icon(Icons.sync_rounded),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(
                                      height: PremiumDesignTokens.spaceSm,
                                    ),
                                    Center(
                                      child: SizedBox.square(
                                        dimension:
                                            248 +
                                            ((MediaQuery.textScalerOf(
                                                      context,
                                                    ).scale(1).clamp(1.0, 2.0) -
                                                    1) *
                                                68),
                                        child: LiveHealthWatch(
                                          snapshot: snapshot,
                                          languageCode: Localizations.localeOf(
                                            context,
                                          ).toLanguageTag(),
                                          // Keep the same compact watch face used
                                          // by the external dashboard preview.
                                          compact: true,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(
                                height: PremiumDesignTokens.spaceMd,
                              ),
                            ],
                            _HealthSourceCard(
                              snapshot: snapshot,
                              title: _platformSourceTitle(context, snapshot),
                              onOpenSettings: _openSystemSettings,
                            ),
                            const SizedBox(height: PremiumDesignTokens.spaceMd),
                            if (fitnessBleAvailableOnCurrentPlatform)
                              _FitnessDeviceSection(
                                accessGranted: fitnessDevicesUnlocked,
                                checking:
                                    subscription.isLoading && !confirmedFree,
                                verifiedDenied: confirmedFree,
                                onRequestAccess: () {
                                  if (confirmedFree) {
                                    showOptionalAccessOffer(
                                      context,
                                      ref,
                                      verifiedDenied: true,
                                    );
                                    return;
                                  }
                                  // A pending or unverified owner entitlement
                                  // remains locked, but is never an upsell signal.
                                  if (!subscription.isLoading) {
                                    ref.invalidate(
                                      verifiedSubscriptionStateProvider,
                                    );
                                  }
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        subscription.isLoading
                                            ? tr(
                                                'Checking subscription',
                                                'جارٍ التحقق من الاشتراك',
                                              )
                                            : tr(
                                                'Subscription check unavailable',
                                                'تعذر التحقق من الاشتراك',
                                              ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            if (!kIsWeb &&
                                defaultTargetPlatform ==
                                    TargetPlatform.android) ...[
                              const SizedBox(
                                height: PremiumDesignTokens.spaceMd,
                              ),
                              const FoodNameHealthSyncCard(
                                key: Key('connected-health-food-sync-card'),
                              ),
                            ],
                            const SizedBox(height: PremiumDesignTokens.spaceMd),
                            const _CompatibilitySection(),
                            const SizedBox(height: PremiumDesignTokens.spaceMd),
                            PremiumSurface(
                              dashboardGlass: true,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    tr(
                                      'Privacy and data flow',
                                      'الخصوصية وتدفق البيانات',
                                    ),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleLarge,
                                  ),
                                  const SizedBox(
                                    height: PremiumDesignTokens.spaceSm,
                                  ),
                                  Text(
                                    tr(
                                      'Only approved health categories are read. Sync stays local and keeps the original source of every value.',
                                      'تُقرأ فئات الصحة التي توافق عليها فقط. تبقى المزامنة محلية وتحفظ المصدر الأصلي لكل قيمة.',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (snapshot.signals.any(
                              (signal) =>
                                  connectedHealthDeviceSignalIsSupported(
                                    signal.key,
                                  ),
                            )) ...[
                              const SizedBox(
                                height: PremiumDesignTokens.spaceMd,
                              ),
                              PremiumSurface(
                                key: const Key('connected-health-signals-card'),
                                dashboardGlass: true,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      tr(
                                        'Recent synchronized signals',
                                        'أحدث الإشارات المتزامنة',
                                      ),
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleLarge,
                                    ),
                                    const SizedBox(
                                      height: PremiumDesignTokens.spaceSm,
                                    ),
                                    for (final signal in snapshot.signals.where(
                                      (signal) =>
                                          connectedHealthDeviceSignalIsSupported(
                                            signal.key,
                                          ),
                                    ))
                                      _ConnectedSignalRow(
                                        contentPadding: EdgeInsets.zero,
                                        leading: BilFlatIcon(
                                          kind:
                                              BilSemanticIcons.kindForHealthSignal(
                                                signal.key,
                                              ),
                                          size: 38,
                                          iconSize: 21,
                                        ),
                                        title: Text(
                                          connectedHealthDataTypeText(
                                            context,
                                            signal.key,
                                          ),
                                        ),
                                        subtitle: Text(
                                          '${context.strings.text('Measured')}: '
                                          '${MaterialLocalizations.of(context).formatFullDate(signal.observedAt.toLocal())}'
                                          ' • ${TimeOfDay.fromDateTime(signal.observedAt.toLocal()).format(context)}',
                                          key: Key(
                                            'connected-health-signal-measured-${signal.key}',
                                          ),
                                        ),
                                        trailing: Text(
                                          connectedHealthSignalValueText(
                                            context,
                                            signal,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
