import 'dart:async';

import '../../../shared/widgets/bil_compact_activity_indicator.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/premium_design_tokens.dart';
import '../../../app/localization/runtime_copy_connected_health.dart';
import '../../../shared/widgets/premium_surface.dart';
import '../../commerce/presentation/premium_nutrition_glass.dart';
import '../../dashboard/widgets/dashboard_carousel.dart';
import '../../global_platform/health_data/unified_health_data_integration.dart';
import '../../global_platform/fitness_devices/ble_fitness_device_platform.dart';
import '../connected_health_model.dart';
import '../connected_health_display_scope.dart';
import '../connected_health_copy.dart';
import '../providers/connected_health_provider.dart';
import '../providers/fitness_device_provider.dart';
import 'connected_health_primitives.dart';
import 'health_hub_empty_state.dart';
import 'live_health_watch.dart';

part 'connected_health_dashboard_snapshot.dart';
part 'connected_health_dashboard_sync.dart';
part 'connected_health_signal_presentation.dart';

/// Groups existing dashboard summaries beside the unchanged health source.
class DashboardHealthSidePanel extends InheritedWidget {
  const DashboardHealthSidePanel({
    super.key,
    required super.child,
    required this.panel,
  });
  final Widget panel;
  static Widget? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DashboardHealthSidePanel>()
      ?.panel;
  @override
  bool updateShouldNotify(DashboardHealthSidePanel oldWidget) =>
      panel != oldWidget.panel;
}

class ConnectedHealthCard extends ConsumerStatefulWidget {
  const ConnectedHealthCard({
    super.key,
    required this.languageCode,
    this.compact = false,
    this.dashboardCompact = false,
    this.hiddenSignalKeys = const <String>{},
  });

  final String languageCode;
  final bool compact;
  final bool dashboardCompact;
  final Set<String> hiddenSignalKeys;

  @override
  ConsumerState<ConnectedHealthCard> createState() =>
      _ConnectedHealthCardState();
}

class _ConnectedHealthCardState extends ConsumerState<ConnectedHealthCard> {
  bool _refreshing = false;
  _DashboardSyncAttempt? _syncAttempt;
  ConnectedHealthController? _resultHealthController;
  FitnessDeviceController? _resultFitnessController;

  Future<void> _synchronizeSnapshot() async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _syncAttempt = null;
    });
    final health = ref.read(connectedHealthProvider).value;
    final devices = ref.read(fitnessDeviceProvider);
    final healthController = ref.read(connectedHealthProvider.notifier);
    final fitnessController = ref.read(fitnessDeviceProvider.notifier);
    final hasBle = _dashboardBleIsConnected(devices);
    final readHealth = !hasBle || health?.deviceVerified == true;
    // The refresh control follows the source actually represented on the
    // face. A BLE-only user must not silently get an unrelated HealthKit call.
    try {
      if (hasBle) {
        await fitnessController.refreshMeasurements();
      }
      if (!mounted ||
          !identical(
            healthController,
            ref.read(connectedHealthProvider.notifier),
          ) ||
          !identical(
            fitnessController,
            ref.read(fitnessDeviceProvider.notifier),
          )) {
        return;
      }
      if (readHealth) await healthController.synchronize();
      if (!mounted ||
          !widget.dashboardCompact ||
          !identical(
            healthController,
            ref.read(connectedHealthProvider.notifier),
          ) ||
          !identical(
            fitnessController,
            ref.read(fitnessDeviceProvider.notifier),
          )) {
        return;
      }
      final outcome = _combineDashboardSyncOutcomes([
        if (hasBle)
          _dashboardBleReadOutcome(devices, ref.read(fitnessDeviceProvider)),
        if (readHealth)
          _dashboardHealthReadOutcome(
            health,
            ref.read(connectedHealthProvider).value,
          ),
      ]);
      _syncAttempt = _DashboardSyncAttempt(outcome, DateTime.now());
      _resultHealthController = healthController;
      _resultFitnessController = fitnessController;
    } on Object {
      if (!mounted) return;
      if (!widget.dashboardCompact) rethrow;
      _syncAttempt = _DashboardSyncAttempt(
        _DashboardSyncOutcome.failed,
        DateTime.now(),
      );
      _resultHealthController = healthController;
      _resultFitnessController = fitnessController;
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  String tr(String en, String ar) =>
      connectedHealthTextForLanguage(widget.languageCode, en, ar);

  // Daily activity reads retain generic busy state in the controller. Only
  // an explicit/full sync should replace the compact card's prior outcome.
  bool _visibleSyncInProgress(ConnectedHealthSnapshot snapshot) =>
      _refreshing ||
      (widget.dashboardCompact
          ? snapshot.status == ConnectedHealthStatus.syncing
          : snapshot.isBusy);

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(connectedHealthProvider);
    final fitnessDevices = ref.watch(fitnessDeviceProvider);
    return Semantics(
      container: true,
      label: tr('Health Hub', 'المركز الصحي'),
      child: PremiumSurface(
        key: const Key('connected-health-card'),
        dashboardGlass: true,
        padding: widget.compact
            ? const EdgeInsets.all(PremiumDesignTokens.spaceSm)
            : PremiumDesignTokens.cardPaddingLarge,
        child: state.when(
          loading: () => const Center(child: BilCompactActivityIndicator()),
          error: (_, _) => ConnectedHealthErrorContent(
            languageCode: Localizations.localeOf(context).toLanguageTag(),
            onRetry: () => ref.read(connectedHealthProvider.notifier).refresh(),
          ),
          data: (snapshot) => _ConnectedHealthContent(
            snapshot: snapshot.copyWith(
              isBusy: _visibleSyncInProgress(snapshot),
            ),
            fitnessDevices: fitnessDevices,
            languageCode: Localizations.localeOf(context).toLanguageTag(),
            compact: widget.compact,
            dashboardCompact: widget.dashboardCompact,
            syncAttempt:
                _syncAttempt != null &&
                    identical(
                      _resultHealthController,
                      ref.read(connectedHealthProvider.notifier),
                    ) &&
                    identical(
                      _resultFitnessController,
                      ref.read(fitnessDeviceProvider.notifier),
                    )
                ? _syncAttempt
                : null,
            hiddenSignalKeys: widget.hiddenSignalKeys,
            onManage: () => context.push('/connected-health'),
            onSync:
                _visibleSyncInProgress(snapshot) ||
                    snapshot.status == ConnectedHealthStatus.syncing
                ? null
                : _synchronizeSnapshot,
          ),
        ),
      ),
    );
  }
}

/// A compact, readable Today-only window onto the device artwork.
class _DashboardDevicePreview extends StatelessWidget {
  const _DashboardDevicePreview({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inherited = MediaQuery.of(context);
    final scale = inherited.textScaler.scale(1).clamp(1.0, 2.0).toDouble();
    // Give the watch a little more breathing room in the dashboard card.
    // The extra width is intentional: it keeps four readings legible without
    // pushing the device outside its bounded square.
    final previewSide = 224 + ((scale - 1) * 112);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: previewSide,
          maxHeight: previewSide,
        ),
        child: AspectRatio(aspectRatio: 1, child: child),
      ),
    );
  }
}

class _ConnectedHealthContent extends StatelessWidget {
  const _ConnectedHealthContent({
    required this.snapshot,
    required this.fitnessDevices,
    required this.languageCode,
    required this.compact,
    required this.dashboardCompact,
    required this.syncAttempt,
    required this.hiddenSignalKeys,
    required this.onManage,
    required this.onSync,
  });

  final ConnectedHealthSnapshot snapshot;
  final FitnessDeviceSnapshot fitnessDevices;
  final String languageCode;
  final bool compact;
  final bool dashboardCompact;
  final _DashboardSyncAttempt? syncAttempt;
  final Set<String> hiddenSignalKeys;
  final VoidCallback onManage;
  final VoidCallback? onSync;

  String tr(String en, String ar) =>
      connectedHealthTextForLanguage(languageCode, en, ar);

  bool get _hasConnectedSource =>
      snapshot.deviceVerified ||
      snapshot.signals.isNotEmpty ||
      snapshot.status == ConnectedHealthStatus.ready ||
      snapshot.status == ConnectedHealthStatus.syncing ||
      snapshot.status == ConnectedHealthStatus.synchronized ||
      (snapshot.status == ConnectedHealthStatus.degraded &&
          snapshot.lastSyncAt != null);

  @override
  Widget build(BuildContext context) {
    if (dashboardCompact) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          key: const Key('dashboard-compact-health-hub'),
          onTap: onManage,
          borderRadius: BorderRadius.circular(28),
          child: _DashboardHealthDeviceSection(
            snapshot: snapshot,
            fitnessDevices: fitnessDevices,
            languageCode: languageCode,
            syncAttempt: syncAttempt,
            onSync: onSync,
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Health Hub', 'المركز الصحي'),
                style: compact
                    ? Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      )
                    : Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            ConnectedHealthStatusDot(status: snapshot.status),
          ],
        ),
        const SizedBox(height: PremiumDesignTokens.spaceXs),
        Text(
          tr(
            'Your verified health sources and smart-watch readings in one place.',
            'مصادرك الصحية الموثقة وقراءة الساعة الذكية في مكان واحد.',
          ),
          maxLines: compact ? 2 : null,
          overflow: compact ? TextOverflow.ellipsis : null,
          style: compact ? Theme.of(context).textTheme.bodySmall : null,
        ),
        SizedBox(
          height: compact
              ? PremiumDesignTokens.spaceSm
              : PremiumDesignTokens.spaceMd,
        ),
        if (!_hasConnectedSource)
          HealthHubEmptyState(
            snapshot: snapshot,
            languageCode: languageCode,
            compact: compact,
            onConnect: onManage,
          )
        else ...[
          DashboardCarousel(
            key: const Key('health-hub-device-carousel'),
            height: MediaQuery.textScalerOf(context)
                .scale(compact ? 280 : 218)
                .clamp(compact ? 280.0 : 218.0, compact ? 300.0 : 280.0),
            viewportFraction: .88,
            compactControls: compact,
            semanticLabel: tr('Health Hub', 'المركز الصحي'),
            pages: _buildPages(context),
          ),
          const SizedBox(height: PremiumDesignTokens.spaceSm),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: PremiumDesignTokens.spaceXs,
            runSpacing: PremiumDesignTokens.spaceXs,
            children: [
              if (snapshot.status == ConnectedHealthStatus.ready ||
                  snapshot.status == ConnectedHealthStatus.synchronized ||
                  snapshot.status == ConnectedHealthStatus.degraded)
                OutlinedButton.icon(
                  onPressed: onSync,
                  icon: const BilNavigationFeedback(
                    child: Icon(Icons.sync_rounded),
                  ),
                  label: Text(tr('Sync now', 'تحديث الساعة')),
                ),
              FilledButton.tonalIcon(
                onPressed: onManage,
                icon: const Icon(Icons.tune_rounded),
                label: Text(tr('Manage sources', 'إدارة المصادر')),
              ),
            ],
          ),
        ],
      ],
    );
  }

  List<Widget> _buildPages(BuildContext context) {
    final pages = <Widget>[
      HealthSlide(
        title: tr('Smart-watch reading', 'قراءة الساعة الذكية'),
        result: _statusLabel(snapshot.status),
        explanation: snapshot.failureCode == 'health_history_sync_incomplete'
            ? tr(
                connectedHealthHistoryIncompleteEnglish,
                connectedHealthHistoryIncompleteArabic,
              )
            : _statusExplanation(snapshot.status),
        footer: _displaySource(snapshot.platformSource),
        icon: Icons.watch_outlined,
      ),
      HealthSlide(
        title: tr('Latest synchronization', 'آخر مزامنة'),
        result: snapshot.lastSyncAt == null
            ? tr('Waiting for first sync', 'بانتظار أول مزامنة')
            : TimeOfDay.fromDateTime(snapshot.lastSyncAt!).format(context),
        explanation: ConnectedHealthRuntimeCopy.format(
          context,
          ConnectedHealthRuntimeCopy.importedRecords,
          count: MaterialLocalizations.of(
            context,
          ).formatDecimal(snapshot.importedCount),
        ),
        footer: snapshot.availableSources.isEmpty
            ? tr('No connected sources', 'لا توجد مصادر متصلة')
            : snapshot.availableSources.map(_displaySource).join(' • '),
        icon: Icons.sync_rounded,
      ),
    ];
    var premiumLabelAvailable = true;
    for (final signal
        in snapshot.signals
            .where(
              (signal) =>
                  connectedHealthDeviceSignalIsSupported(signal.key) &&
                  !BilHealthScope.excludesKey(signal.key) &&
                  !hiddenSignalKeys.contains(signal.key),
            )
            .take(4)) {
      final nutritionSignal = signal.key.startsWith('nutrition');
      pages.add(
        _connectedSignalSlide(
          context,
          signal,
          showPremiumLabel: nutritionSignal && premiumLabelAvailable,
        ),
      );
      if (nutritionSignal) premiumLabelAvailable = false;
    }
    return pages;
  }
}

class _DashboardHealthDeviceSection extends StatelessWidget {
  const _DashboardHealthDeviceSection({
    required this.snapshot,
    required this.fitnessDevices,
    required this.languageCode,
    required this.onSync,
    required this.syncAttempt,
  });

  final ConnectedHealthSnapshot snapshot;
  final FitnessDeviceSnapshot fitnessDevices;
  final String languageCode;
  final VoidCallback? onSync;
  final _DashboardSyncAttempt? syncAttempt;

  String tr(String en, String ar) =>
      connectedHealthTextForLanguage(languageCode, en, ar);

  @override
  Widget build(BuildContext context) {
    final watchSnapshot = dashboardWatchSnapshot(snapshot, fitnessDevices);
    final showLastSync =
        liveHealthWatchCanShowMetrics(watchSnapshot) &&
        watchSnapshot.lastSyncAt != null;
    final lastSync = showLastSync ? watchSnapshot.lastSyncAt : null;
    final showSync =
        snapshot.isBusy ||
        syncAttempt != null ||
        lastSync != null ||
        _dashboardBleIsConnected(fitnessDevices) ||
        _dashboardHealthNeedsAccess(snapshot);

    Widget syncReading({bool compact = false}) => _DashboardSyncReading(
      lastSync: lastSync,
      attempt: syncAttempt,
      languageCode: languageCode,
      onSync: onSync,
      syncing: snapshot.isBusy,
      accessNeeded: _dashboardHealthNeedsAccess(snapshot),
      compact: compact,
    );
    final sidePanel = DashboardHealthSidePanel.of(context);
    if (sidePanel != null) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final sideBySide =
              constraints.maxWidth >= 300 &&
              MediaQuery.textScalerOf(context).scale(1) <= 1.35;
          final watch = _DashboardDevicePreview(
            key: const Key('dashboard-live-fitness-watch-slot'),
            child: LiveHealthWatch(
              snapshot: watchSnapshot,
              languageCode: languageCode,
              compact: true,
              showConnectControl: false,
              showMetrics: true,
              onStepsTap: () => context.push('/connected-health/steps/history'),
              onHeartTap: () => context.push('/connected-health/heart'),
              onActiveEnergyTap: () =>
                  context.push('/connected-health/active-energy'),
              onSleepTap: () => context.push('/connected-health/sleep'),
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Fitness snapshot', 'ملخص اللياقة'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  if (showSync && sideBySide)
                    Flexible(child: syncReading(compact: true))
                  else if (!sideBySide)
                    ConnectedHealthStatusDot(status: watchSnapshot.status),
                ],
              ),
              if (sideBySide) ...[
                const SizedBox(height: 8),
                Row(
                  key: const Key('dashboard-fitness-side-by-side'),
                  // Keep the summary physically to the right of the watch,
                  // including Arabic. Text inside each child keeps its locale.
                  textDirection: TextDirection.ltr,
                  children: [
                    Expanded(
                      flex: 6,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ConnectedHealthStatusDot(
                            status: watchSnapshot.status,
                          ),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 194),
                            child: watch,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(flex: 5, child: sidePanel),
                  ],
                ),
              ] else ...[
                const SizedBox(height: 10),
                watch,
                if (showSync) syncReading(compact: true),
                const SizedBox(height: 12),
                sidePanel,
              ],
            ],
          );
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Fitness snapshot', 'ملخص اللياقة'),
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
              ),
            ),
            ConnectedHealthStatusDot(status: watchSnapshot.status),
          ],
        ),
        const SizedBox(height: 10),
        _DashboardDevicePreview(
          key: const Key('dashboard-live-fitness-watch-slot'),
          child: LiveHealthWatch(
            snapshot: watchSnapshot,
            languageCode: languageCode,
            compact: true,
            showConnectControl: false,
            showMetrics: true,
            onStepsTap: () => context.push('/connected-health/steps/history'),
            onHeartTap: () => context.push('/connected-health/heart'),
            onActiveEnergyTap: () =>
                context.push('/connected-health/active-energy'),
            onSleepTap: () => context.push('/connected-health/sleep'),
          ),
        ),
        if (showSync) ...[
          const SizedBox(height: 10),
          Center(child: syncReading()),
        ],
      ],
    );
  }
}
