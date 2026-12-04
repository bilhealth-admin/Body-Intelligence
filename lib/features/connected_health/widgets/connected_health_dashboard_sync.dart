part of 'connected_health_card.dart';

final class _DashboardSyncAttempt {
  const _DashboardSyncAttempt(this.outcome, this.finishedAt);

  final _DashboardSyncOutcome outcome;
  final DateTime finishedAt;
}

class _DashboardSyncReading extends StatefulWidget {
  const _DashboardSyncReading({
    required this.lastSync,
    required this.attempt,
    required this.languageCode,
    required this.onSync,
    required this.syncing,
    required this.accessNeeded,
    required this.compact,
  });

  final DateTime? lastSync;
  final _DashboardSyncAttempt? attempt;
  final String languageCode;
  final VoidCallback? onSync;
  final bool syncing;
  final bool accessNeeded;
  final bool compact;

  @override
  State<_DashboardSyncReading> createState() => _DashboardSyncReadingState();
}

class _DashboardSyncReadingState extends State<_DashboardSyncReading> {
  Timer? _progressTimer;
  int _phase = 0;

  @override
  void initState() {
    super.initState();
    _updateProgress();
  }

  @override
  void didUpdateWidget(_DashboardSyncReading oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.syncing != widget.syncing) _updateProgress();
  }

  void _updateProgress() {
    _progressTimer?.cancel();
    _phase = 0;
    if (widget.syncing) {
      _progressTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        setState(() => _phase = (_phase + 1) % 3);
      });
    }
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    super.dispose();
  }

  String tr(String en, String ar) =>
      connectedHealthTextForLanguage(widget.languageCode, en, ar);

  String _progressLabel() => switch (_phase) {
    1 => tr('Checking sources…', 'جارٍ التحقق من المصادر…'),
    2 => tr('Waiting for data…', 'بانتظار البيانات…'),
    _ => tr('Synchronizing…', 'تتم المزامنة…'),
  };

  String? _outcomeHint(_DashboardSyncOutcome? outcome) => switch (outcome) {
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
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    String time(DateTime at) =>
        TimeOfDay.fromDateTime(at.toLocal()).format(context);
    final lastSync = widget.lastSync;
    final attempt = widget.attempt;
    final String label;
    String? detail;
    if (widget.syncing) {
      label = _progressLabel();
    } else if (lastSync != null || attempt != null) {
      final lastSyncLabel = tr('Last sync', 'آخر مزامنة');
      label = '$lastSyncLabel  ${lastSync == null ? '—' : time(lastSync)}';
      if (attempt != null &&
          attempt.outcome != _DashboardSyncOutcome.completed) {
        detail =
            "${tr('Last attempt', 'آخر محاولة')}  ${time(attempt.finishedAt)}";
      }
    } else {
      label = widget.accessNeeded
          ? tr('Access needed', 'يلزم إذن الوصول')
          : tr('Sync now', 'تحديث الساعة');
    }

    final hint = widget.syncing ? null : _outcomeHint(attempt?.outcome);
    final button = OutlinedButton.icon(
      key: const Key('dashboard-fitness-last-sync'),
      // Busy taps should not bubble to the surrounding health card.
      onPressed: widget.onSync ?? () {},
      style: widget.compact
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
      icon: widget.syncing
          ? const SizedBox.square(
              dimension: 17,
              child: BilCompactActivityIndicator(),
            )
          : BilNavigationFeedback(
              child: Icon(Icons.sync_rounded, size: widget.compact ? 14 : 17),
            ),
      label: Semantics(
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, textAlign: TextAlign.center),
            if (detail != null)
              Text(
                detail,
                key: const Key('dashboard-fitness-last-attempt'),
                textAlign: TextAlign.center,
              ),
          ],
        ),
      ),
    );
    return hint == null ? button : Tooltip(message: hint, child: button);
  }
}
