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
  _DashboardSyncOutcome? _syncOutcome;
  Timer? _completionTimer;
  ConnectedHealthController? _resultHealthController;
  FitnessDeviceController? _resultFitnessController;

  @override
  void dispose() {
    _completionTimer?.cancel();
    super.dispose();
  }

  Future<void> _synchronizeSnapshot() async {
    if (_refreshing) return;
    _completionTimer?.cancel();
    setState(() {
      _refreshing = true;
      _syncOutcome = null;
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
      _syncOutcome = outcome;
      _resultHealthController = healthController;
      _resultFitnessController = fitnessController;
      if (outcome == _DashboardSyncOutcome.completed) {
        _completionTimer = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => _syncOutcome = null);
        });
      }
    } on Object {
      if (!mounted) return;
      if (!widget.dashboardCompact) rethrow;
      _syncOutcome = _DashboardSyncOutcome.failed;
      _resultHealthController = healthController;
      _resultFitnessController = fitnessController;
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  String tr(String en, String ar) =>
      connectedHealthTextForLanguage(widget.languageCode, en, ar);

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
            snapshot: snapshot.copyWith(isBusy: snapshot.isBusy || _refreshing),
            fitnessDevices: fitnessDevices,
            languageCode: Localizations.localeOf(context).toLanguageTag(),
            compact: widget.compact,
            dashboardCompact: widget.dashboardCompact,
            syncOutcome:
                _syncOutcome != null &&
                    identical(
                      _resultHealthController,
                      ref.read(connectedHealthProvider.notifier),
                    ) &&
                    identical(
                      _resultFitnessController,
                      ref.read(fitnessDeviceProvider.notifier),
                    )
                ? _syncOutcome
                : null,
            hiddenSignalKeys: widget.hiddenSignalKeys,
            onManage: () => context.push('/connected-health'),
            onSync:
                _refreshing ||
                    snapshot.isBusy ||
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
    required this.syncOutcome,
    required this.hiddenSignalKeys,
    required this.onManage,
    required this.onSync,
  });

  final ConnectedHealthSnapshot snapshot;
  final FitnessDeviceSnapshot fitnessDevices;
  final String languageCode;
  final bool compact;
  final bool dashboardCompact;
  final _DashboardSyncOutcome? syncOutcome;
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
            syncOutcome: syncOutcome,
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
    required this.syncOutcome,
  });

  final ConnectedHealthSnapshot snapshot;
  final FitnessDeviceSnapshot fitnessDevices;
  final String languageCode;
  final VoidCallback? onSync;
  final _DashboardSyncOutcome? syncOutcome;

  String tr(String en, String ar) =>
      connectedHealthTextForLanguage(languageCode, en, ar);

  @override
  Widget build(BuildContext context) {
    final watchSnapshot = dashboardWatchSnapshot(snapshot, fitnessDevices);
    final hasMeasuredData =
        liveHealthWatchCanShowMetrics(watchSnapshot) &&
        <ConnectedHealthSignalView>[
          ...watchSnapshot.signals,
          ...watchSnapshot.stepHistory,
        ].any(liveHealthWatchSignalIsActual);
    final showLastSync =
        liveHealthWatchCanShowMetrics(watchSnapshot) &&
        watchSnapshot.lastSyncAt != null;
    final label = _syncLabel(
      context,
      showLastSync ? watchSnapshot.lastSyncAt : null,
    );
    final hasData = hasMeasuredData || label != null;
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
                  if (label != null && sideBySide)
                    Flexible(
                      child: _DashboardSyncReading(
                        label: label,
                        onSync: onSync,
                        syncing: snapshot.isBusy,
                        compact: true,
                      ),
                    )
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
                if (label != null)
                  _DashboardSyncReading(
                    label: label,
                    onSync: onSync,
                    syncing: snapshot.isBusy,
                    compact: true,
                  ),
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
        if (hasData) ...[
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (label != null)
                _DashboardSyncReading(
                  label: label,
                  onSync: onSync,
                  syncing: snapshot.isBusy,
                ),
            ],
          ),
        ],
      ],
    );
  }

  String? _syncLabel(BuildContext context, DateTime? previous) {
    if (snapshot.isBusy) return tr('Synchronizing…', 'تتم المزامنة…');
    final outcome = syncOutcome;
    if (outcome != null) {
      return switch (outcome) {
        _DashboardSyncOutcome.completed => tr('Synced', 'تمت المزامنة'),
        _DashboardSyncOutcome.partial => tr(
          'Partial sync · Retry',
          'مزامنة جزئية · أعد المحاولة',
        ),
        _DashboardSyncOutcome.noRecords => tr('No records', 'لا توجد سجلات'),
        _DashboardSyncOutcome.noNewRecords => tr(
          'No new records',
          'لا توجد سجلات جديدة',
        ),
        _DashboardSyncOutcome.accessNeeded => tr(
          'Access needed',
          'يلزم إذن الوصول',
        ),
        _DashboardSyncOutcome.failed => tr(
          'Sync failed · Retry',
          'تعذرت المزامنة · أعد المحاولة',
        ),
      };
    }
    if (previous != null) {
      return '${tr('Last sync', 'آخر مزامنة')}  ${TimeOfDay.fromDateTime(previous.toLocal()).format(context)}';
    }
    if (_dashboardBleIsConnected(fitnessDevices)) {
      return tr('Sync now', 'تحديث الساعة');
    }
    if (_dashboardHealthNeedsAccess(snapshot)) {
      return tr('Access needed', 'يلزم إذن الوصول');
    }
    return null;
  }
}

class _DashboardSyncReading extends StatelessWidget {
  const _DashboardSyncReading({
    required this.label,
    required this.onSync,
    required this.syncing,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onSync;
  final bool syncing;
  final bool compact;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: const Key('dashboard-fitness-last-sync'),
    // Consume taps while busy too: they must not reach the parent card's
    // navigation gesture. The controller also coalesces repeated requests.
    onPressed: onSync ?? () {},
    style: compact
        ? OutlinedButton.styleFrom(
            foregroundColor: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF82C4F2)
                : null,
            side: BorderSide.none,
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            textStyle: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(fontSize: 10),
          )
        : Theme.of(context).brightness == Brightness.dark
        ? OutlinedButton.styleFrom(foregroundColor: const Color(0xFF82C4F2))
        : null,
    icon: syncing
        ? const SizedBox.square(
            dimension: 17,
            child: BilCompactActivityIndicator(),
          )
        : BilNavigationFeedback(
            child: Icon(Icons.sync_rounded, size: compact ? 14 : 17),
          ),
    label: Semantics(
      liveRegion: true,
      child: Text(label, textAlign: TextAlign.center),
    ),
  );
}
