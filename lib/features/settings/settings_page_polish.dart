part of 'settings_page.dart';

class _MorePremiumIcon extends StatelessWidget {
  const _MorePremiumIcon({
    required this.kind,
    this.danger = false,
    this.materialIcon,
    this.appleIcon,
  });

  final BilSemanticIconKind kind;
  final bool danger;
  final IconData? materialIcon;
  final IconData? appleIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = danger
        ? theme.colorScheme.error
        : theme.colorScheme.onSurfaceVariant;
    return BilFlatIcon(
      key: Key('more-premium-icon-${kind.name}'),
      kind: kind,
      size: 34,
      iconSize: 20,
      color: foreground,
      materialIcon: danger ? Icons.delete_outline_rounded : materialIcon,
      appleIcon: danger ? Icons.delete_outline_rounded : appleIcon,
      useNativeSymbol: !danger && materialIcon == null && appleIcon == null,
    );
  }
}

class _CloudSyncRow extends ConsumerStatefulWidget {
  const _CloudSyncRow({required this.label, required this.status});

  final String label;
  final CloudManualSyncStatus status;

  @override
  ConsumerState<_CloudSyncRow> createState() => _CloudSyncRowState();
}

class _CloudSyncRowState extends ConsumerState<_CloudSyncRow> {
  Timer? _completionTimer;
  CloudManualSyncStatusController? _completedController;
  DateTime? _completedAt;

  @override
  void dispose() {
    _completionTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    return ListTile(
      key: const Key('settings-cloud-sync-status-row'),
      minTileHeight: 54,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      horizontalTitleGap: 8,
      leading: status.isSyncing
          ? const SizedBox.square(
              dimension: 34,
              child: Center(
                child: SizedBox.square(
                  dimension: 18,
                  child: BilFeatureWelcomeStatus(),
                ),
              ),
            )
          : const _MorePremiumIcon(kind: BilSemanticIconKind.cloudSync),
      title: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(widget.label, style: _moreRowTitleStyle(context)),
          cloudManualSyncInlineStatus(
            context,
            status,
            recentlyCompleted:
                _completedAt != null &&
                _completedAt == status.lastSuccessfulSyncAt &&
                identical(
                  _completedController,
                  ref.read(cloudManualSyncStatusProvider.notifier),
                ),
          ),
        ],
      ),
      onTap: status.isSyncing ? null : _runSync,
    );
  }

  Future<void> _runSync() async {
    if (ref.read(cloudManualSyncStatusProvider).isSyncing) return;
    final controller = ref.read(cloudManualSyncStatusProvider.notifier);
    _completionTimer?.cancel();
    if (_completedAt != null) setState(() => _completedAt = null);
    try {
      final result = await controller.runOnce();
      if (!mounted ||
          !identical(
            controller,
            ref.read(cloudManualSyncStatusProvider.notifier),
          ))
        return;
      final accepted = ref.read(cloudManualSyncStatusProvider);
      final completedAt = result.completedAt?.toUtc();
      if (!result.completed ||
          completedAt == null ||
          accepted.phase != CloudManualSyncPhase.idle ||
          accepted.lastSuccessfulSyncAt != completedAt)
        return;
      setState(() {
        _completedController = controller;
        _completedAt = completedAt;
      });
      _completionTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _completedAt = null);
      });
    } on Object {
      // The controller has already published the inline unavailable status.
    }
  }
}

class _MoreActionRow extends StatelessWidget {
  const _MoreActionRow({
    required this.label,
    required this.kind,
    required this.onTap,
    super.key,
  });

  final String label;
  final BilSemanticIconKind kind;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        minTileHeight: 54,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        horizontalTitleGap: 8,
        leading: _MorePremiumIcon(kind: kind),
        title: Text(label, style: _moreRowTitleStyle(context)),
        trailing: BilNavigationFeedback(
          child: Icon(
            Directionality.of(context) == TextDirection.rtl
                ? Icons.chevron_left_rounded
                : Icons.chevron_right_rounded,
            size: 22,
            color: const Color(0xFF61738D),
          ),
        ),
        onTap: onTap,
      ),
      const Divider(height: 1, indent: 58, endIndent: 16),
    ],
  );
}
