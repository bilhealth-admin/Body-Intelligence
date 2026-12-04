part of 'intelligence_center_page.dart';

enum _CoachVoiceMode { idle, dictation, liveCall }

enum _CoachReplyPhase { idle, preparing, searching, failed }

/// Injectable navigation boundary for focused action success/failure tests.
/// Production delegates only allow-listed paths to go_router.
typedef IntelligenceCenterNavigationExecutor =
    Future<void> Function(BuildContext context, String path, bool push);

final intelligenceCenterNavigationExecutorProvider =
    Provider<IntelligenceCenterNavigationExecutor>((ref) => _navigateCoachPath);

typedef IntelligenceCenterDiaryNavigationExecutor =
    Future<void> Function(
      BuildContext context,
      String path,
      bool push,
      DiaryRouteDay day,
    );

final intelligenceCenterDiaryNavigationExecutorProvider =
    Provider<IntelligenceCenterDiaryNavigationExecutor>(
      (ref) =>
          (context, path, push, day) =>
              _navigateCoachPath(context, path, push, day: day),
    );

Future<void> _navigateCoachPath(
  BuildContext context,
  String path,
  bool push, {
  DiaryRouteDay? day,
}) async {
  if (push) {
    unawaited(context.push(path, extra: day));
  } else {
    context.go(path, extra: day);
  }
}

enum _CoachActionExecutionPhase { idle, running, failed }

String _coachActionExecutionKey(IntelligenceAction action) =>
    action.operationId == null
    ? '${action.type.name}:${action.id}'
    : 'operation:${action.operationId}';
