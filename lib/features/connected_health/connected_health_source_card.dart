part of 'connected_health_page.dart';

/// Keep status and the explicit import action visible. Secondary permission
/// controls expand separately and never squeeze long translations into columns.
class _HealthSourceCard extends ConsumerWidget {
  const _HealthSourceCard({
    required this.snapshot,
    required this.onOpenSettings,
    required this.title,
  });

  final ConnectedHealthSnapshot snapshot;
  final Future<void> Function() onOpenSettings;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String tr(String en, String ar) => connectedHealthText(context, en, ar);
    final controller = ref.read(connectedHealthProvider.notifier);
    final isIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final waterExport = isIos ? ref.watch(appleWaterExportProvider) : null;
    final hasReadAccess = _hasHealthSourceReadAccess(snapshot);
    final status = hasReadAccess
        ? snapshot.status
        : switch (snapshot.status) {
            ConnectedHealthStatus.unavailable ||
            ConnectedHealthStatus.updateRequired ||
            ConnectedHealthStatus.permissionRequired ||
            ConnectedHealthStatus.permissionDenied => snapshot.status,
            _
                when snapshot.bilReadRequestRecorded == false ||
                    snapshot.androidReadPermissionGranted == false =>
              ConnectedHealthStatus.permissionRequired,
            _ => ConnectedHealthStatus.degraded,
          };
    final supportsSync = switch (status) {
      ConnectedHealthStatus.ready ||
      ConnectedHealthStatus.syncing ||
      ConnectedHealthStatus.synchronized ||
      ConnectedHealthStatus.authorizationRequested ||
      ConnectedHealthStatus.degraded => true,
      _ => false,
    };
    return PremiumSurface(
      key: const Key('connected-health-source-card'),
      dashboardGlass: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Semantics(
            label: tr('Connection status', 'حالة الاتصال'),
            child: Text(
              hasReadAccess &&
                      snapshot.failureCode == 'health_history_sync_incomplete'
                  ? tr(
                      connectedHealthHistoryIncompleteEnglish,
                      connectedHealthHistoryIncompleteArabic,
                    )
                  : connectedHealthStatusText(context, status),
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (isIos || isAndroid) ...[
            ConnectedHealthAccessStatus(
              snapshot: snapshot,
              isIos: isIos,
              isAndroid: isAndroid,
              onReviewAccess: () async {
                if (isIos) {
                  await showAppleHealthPermissionReview(
                    context,
                    onOpenSettings: onOpenSettings,
                  );
                } else {
                  await onOpenSettings();
                }
              },
              onRefresh: () async {
                await controller.refresh();
              },
            ),
            const SizedBox(height: 16),
          ],
          if (hasReadAccess && supportsSync)
            FilledButton.icon(
              key: const Key('connected-health-sync-now'),
              onPressed: snapshot.isBusy ? null : controller.synchronize,
              icon: snapshot.isBusy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: BilCompactActivityIndicator(),
                    )
                  : const BilNavigationFeedback(
                      child: Icon(Icons.sync_rounded),
                    ),
              label: Text(
                snapshot.isBusy
                    ? tr('Synchronizing…', 'تتم المزامنة…')
                    : tr('Sync now', 'تحديث الساعة'),
                textAlign: TextAlign.center,
              ),
            ),
          if (connectedHealthCanRequestPermissions(status))
            FilledButton.icon(
              onPressed: snapshot.isBusy
                  ? null
                  : () async {
                      await controller.requestPermissions();
                      if (context.mounted &&
                          ref
                                  .read(connectedHealthProvider)
                                  .value
                                  ?.failureCode ==
                              'health_permissions_review_required') {
                        await showAppleHealthPermissionReview(
                          context,
                          onOpenSettings: onOpenSettings,
                        );
                      }
                    },
              icon: const Icon(Icons.verified_user_outlined),
              label: Text(
                isIos
                    ? tr('Continue', 'متابعة')
                    : tr('Grant health access', 'منح إذن الصحة'),
                textAlign: TextAlign.center,
              ),
            ),
          ExpansionTile(
            key: const Key('connected-health-source-settings'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: Text(tr('Manage fitness sources', 'إدارة مصادر اللياقة')),

            trailing: const BilCrystalExpansionIndicator(),
            children: [
              if (waterExport != null &&
                  status != ConnectedHealthStatus.unavailable &&
                  status != ConnectedHealthStatus.updateRequired)
                AppleWaterExportControl(
                  key: ObjectKey(waterExport),
                  gateway: waterExport,
                ),
              if (hasReadAccess && snapshot.deviceVerified) ...[
                if (!kIsWeb &&
                    connectedHealthWriteTypeNamesForPlatform(
                      defaultTargetPlatform,
                    ).isNotEmpty) ...[
                  const SizedBox(height: 8),
                  if (isIos)
                    Text(
                      tr('Allow weight export', 'السماح بتصدير الوزن'),
                    ),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const Key('connected-health-weight-export'),
                      onPressed: snapshot.isBusy
                          ? null
                          : controller.requestWeightWritePermission,
                      icon: const Icon(Icons.monitor_weight_outlined),
                      label: Text(
                        isIos
                            ? tr('Continue', 'متابعة')
                            : tr(
                                'Allow weight and nutrition export',
                                'السماح بتصدير الوزن والتغذية',
                              ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: snapshot.isBusy
                      ? null
                      : controller.revokePermissions,
                  icon: const Icon(Icons.link_off_rounded),
                  label: Text(
                    tr('Disconnect health source', 'فصل مصدر الصحة'),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
