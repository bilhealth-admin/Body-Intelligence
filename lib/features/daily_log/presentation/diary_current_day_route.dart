part of 'diary_route_day_scope.dart';

/// A notification records when its visit started. A previous diary visit's
/// manual date is never used as the notification's day.
final class DiaryCurrentDayRoute {
  DiaryCurrentDayRoute(this.enteredAt);

  final DateTime enteredAt;
  DiaryRouteDay? _resolved;
}

final _currentDiaryRouteDayProvider = FutureProvider.autoDispose
    .family<DiaryRouteDay?, DiaryCurrentDayRoute>((ref, request) async {
      final database = ref.watch(databaseProvider);
      bool isCurrent() =>
          ref.mounted && identical(ref.read(databaseProvider), database);

      request._resolved = null;
      final assignment = await resolveDiaryCaptureDay(
        container: ref.container,
        database: database,
        isCurrent: isCurrent,
        enteredAt: request.enteredAt,
      );
      if (assignment == null || !isCurrent()) return null;

      return request._resolved = DiaryRouteDay(
        date: assignment.localDisplayDate,
        database: database,
        assignment: assignment,
      );
    });

class _DiaryCurrentDayBoundary extends ConsumerWidget {
  const _DiaryCurrentDayBoundary({required this.request, required this.child});

  final DiaryCurrentDayRoute request;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _currentDiaryRouteDayProvider(request);
    Widget retry() => Center(
      child: TextButton(
        onPressed: () => ref.invalidate(provider),
        child: Text(context.strings.text('Could not open your local data')),
      ),
    );
    return ref
        .watch(provider)
        .when(
          skipLoadingOnRefresh: false,
          data: (day) => day == null
              ? retry()
              : _DiaryRouteDayScope(day: day, child: child),
          loading: () => const Center(child: BilCompactActivityIndicator()),
          error: (_, _) => retry(),
        );
  }
}
