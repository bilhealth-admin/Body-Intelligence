import 'package:body_intelligence_log/app/analytics/bil_local_launch_preview.dart';
import 'package:test/test.dart';

void main() {
  late DateTime now;
  late BilLocalLaunchPreview preview;
  setUp(() {
    now = DateTime.utc(2026, 11, 15, 8);
    preview = BilLocalLaunchPreview(now: () => now);
  });

  test('requires explicit opt-in, then an actual foreground visit', () {
    preview.qualifiedForegroundVisit();
    expect(preview.expectMealCommit(), isNull);
    expect(preview.metrics, isNull);

    preview.setEnabled(true);
    expect(preview.metrics!.firstDayOpened, 0);
    expect(preview.expectMealCommit(), isNull);
    preview.qualifiedForegroundVisit();
    expect(preview.metrics!.firstDayOpened, 1);
  });

  test('commits once only when the native success callback runs', () {
    preview.setEnabled(true);
    preview.qualifiedForegroundVisit();
    // A rolled-back, abandoned, or failed write never calls the ticket.
    expect(preview.expectMealCommit(), isNotNull);
    now = now.add(const Duration(hours: 25));
    expect(preview.metrics!.completed24HourWindows, 1);
    expect(preview.metrics!.firstMealWithin24Hours, 0);

    preview.setEnabled(false);
    preview.setEnabled(true);
    preview.qualifiedForegroundVisit();
    final commit = preview.expectMealCommit()!;
    expect(commit(), isTrue);
    expect(commit(), isFalse);
    now = now.add(const Duration(hours: 24));
    expect(preview.metrics!.firstMealWithin24Hours, 1);
  });

  test(
    'retires tickets after another visit, revocation, or owner replacement',
    () {
      preview.setEnabled(true);
      preview.qualifiedForegroundVisit();
      final oldVisitCommit = preview.expectMealCommit()!;
      preview.qualifiedForegroundVisit();
      expect(oldVisitCommit(), isFalse);

      final revokedCommit = preview.expectMealCommit()!;
      preview.setEnabled(false);
      expect(preview.metrics, isNull);
      preview.setEnabled(true);
      preview.qualifiedForegroundVisit();
      expect(revokedCommit(), isFalse);

      final replacementOwner = BilLocalLaunchPreview(now: () => now);
      expect(replacementOwner.metrics, isNull);
      expect(replacementOwner.expectMealCommit(), isNull);
    },
  );

  test('counts committed saves only in separate qualifying return visits', () {
    preview.setEnabled(true);
    preview.qualifiedForegroundVisit();
    expect(preview.expectMealCommit()!(), isTrue);

    now = DateTime.utc(2026, 11, 22, 9);
    // Saving during the original still-open visit does not count as return.
    expect(preview.expectMealCommit()!(), isFalse);
    now = DateTime.utc(2026, 11, 23);
    expect(preview.metrics!.completedDay7Windows, 1);
    expect(preview.metrics!.returnedAndLoggedDay7, 0);

    now = DateTime.utc(2026, 12, 15, 9);
    preview.qualifiedForegroundVisit();
    final commit = preview.expectMealCommit()!;
    expect(commit(), isTrue);
    expect(commit(), isFalse);
    expect(preview.expectMealCommit()!(), isFalse);
    now = DateTime.utc(2026, 12, 16);
    expect(preview.metrics!.completedDay30Windows, 1);
    expect(preview.metrics!.returnedAndLoggedDay30, 1);
  });
}
