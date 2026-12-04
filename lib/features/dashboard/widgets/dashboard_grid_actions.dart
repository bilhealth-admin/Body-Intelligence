part of 'dashboard_grid.dart';

Future<int> _saveDashboardWater(
  WidgetRef ref,
  DateTime occurredAt,
  int amountMl,
) async {
  final day = ref
      .read(dashboardDiaryPolicyProvider)
      .resolve(occurredAt: occurredAt);
  final repository = ref.read(waterRepositoryProvider);
  final context = ref.context;
  final evidence = await captureLocalDiaryDayEvidence(
    day,
    occurredAt: occurredAt,
  );
  if (!context.mounted ||
      !identical(repository, ref.read(waterRepositoryProvider))) {
    throw StateError('Water diary owner changed');
  }
  return repository.addRecorded(
    occurredAt: occurredAt,
    diaryDate: day.localDisplayDate,
    amountMl: amountMl,
    evidence: evidence,
  );
}

Future<void> _addDashboardWater({
  required BuildContext context,
  required DashboardHydrationCommand command,
  required String Function(String, String) tr,
  required int amountMl,
}) async {
  await command.addWater(amountMl);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        tr('$amountMl ml added to today.', 'تمت إضافة $amountMl مل إلى اليوم.'),
      ),
    ),
  );
}

void _openDashboardCanonicalAction(BuildContext context, String? actionId) {
  switch (actionId) {
    case 'continue-plan':
      context.push('/plan?origin=dashboard');
    case 'increase-protein':
    case 'rebalance-electrolytes':
      openDashboardDiaryToday(
        context,
        '/daily-log?foodLog=1&from=%2Fdashboard',
      );
    case 'protect-sleep':
    case 'increase-activity':
      openDashboardDiaryToday(context, '/daily-log?from=%2Fdashboard');
    case 'audit-plateau-inputs':
      context.go('/analytics');
    case null:
      break;
    default:
      context.push('/intelligence-center');
  }
}

void _openDashboardFallbackAction(
  BuildContext context,
  BestActionType action,
  DashboardHydrationCommand hydrationCommand,
  String Function(String, String) tr,
) {
  switch (action) {
    case BestActionType.weighIn:
      context.push('/daily-check-in');
    case BestActionType.completeLogging:
    case BestActionType.protein:
      openDashboardDiaryToday(
        context,
        '/daily-log?foodLog=1&from=%2Fdashboard',
      );
    case BestActionType.hydration:
      _addDashboardWater(
        context: context,
        command: hydrationCommand,
        tr: tr,
        amountMl: 250,
      );
    case BestActionType.holdPlan:
    case BestActionType.none:
      break;
  }
}
