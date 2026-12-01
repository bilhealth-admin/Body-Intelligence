import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/water_repository.dart';
import 'package:body_intelligence_log/features/daily_log/daily_water_page.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_input_sections.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('water shortcut records chosen units on the selected day', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = WaterRepository(database);
    final selectedDate = DateTime(2026, 8, 21);
    final router = GoRouter(
      initialLocation: '/daily-log',
      routes: [
        GoRoute(
          path: '/daily-log',
          builder: (context, _) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) => DailyWaterShortcut(
                entries: ref.watch(dailyWaterProvider),
                onTap: () => context.go('/daily-log/water?from=/daily-log'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/daily-log/water',
          builder: (_, state) =>
              DailyWaterPage(returnPath: state.uri.queryParameters['from']),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          waterRepositoryProvider.overrideWithValue(repository),
          selectedLogDateProvider.overrideWith((ref) => selectedDate),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final shortcut = find.byKey(const Key('daily-log-water-shortcut'));
    expect(shortcut, findsOneWidget);
    expect(
      tester.getSize(
        find.descendant(
          of: shortcut,
          matching: find.byKey(const Key('bil-crystal-arrow-bubble')),
        ),
      ),
      const Size.square(32),
    );
    final shortcutArtwork = find.byKey(const Key('daily-water-shortcut-art'));
    expect(tester.getSize(shortcutArtwork), const Size.square(40));
    expect(find.byKey(const Key('daily-log-water-section')), findsNothing);

    await tester.tap(find.byKey(const Key('daily-log-water-shortcut')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('daily-water-page')), findsOneWidget);
    final empty = find.byKey(const Key('daily-water-empty'));
    final emptyAdd = find.byKey(const Key('daily-water-empty-add'));
    expect(empty, findsOneWidget);
    expect(emptyAdd.hitTestable(), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Water total: 0 ml'), findsNothing);
    final emptyArtwork = find.byKey(const Key('daily-water-empty-art'));
    expect(tester.getSize(emptyArtwork), const Size.square(112));

    await tester.tap(emptyAdd);
    await tester.pumpAndSettle();
    expect(empty, findsNothing);
    expect(await repository.totalForDay(selectedDate), 0);
    expect(find.byKey(const Key('daily-log-water-section')), findsOneWidget);
    expect(find.text('Water total: 0 ml'), findsNothing);
    final entryArtwork = find.byKey(const Key('daily-water-entry-art'));
    expect(tester.getSize(entryArtwork), const Size(64, 52));

    await tester.tap(find.widgetWithText(ActionChip, '+250 ml'));
    await tester.pumpAndSettle();
    expect(await repository.totalForDay(selectedDate), 250);
    expect(find.text('Water total: 250 ml'), findsOneWidget);

    final unit = find.byKey(const Key('daily-log-water-unit'));
    await tester.tap(unit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('US fl oz').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, '+8 US fl oz'));
    await tester.pumpAndSettle();
    expect(await repository.totalForDay(selectedDate), 487);

    await tester.tap(unit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('L').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '٠٫٣٥');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('daily_log_add_water_action')));
    await tester.pumpAndSettle();
    expect(await repository.totalForDay(selectedDate), 837);
    expect(find.text('Water total: 0.837 L'), findsOneWidget);
    expect(
      await repository.totalForDay(selectedDate.add(const Duration(days: 1))),
      0,
    );

    final back = find.byType(BackButton);
    final backTarget = tester.getRect(back);
    expect(backTarget.width, greaterThanOrEqualTo(48));
    expect(backTarget.height, greaterThanOrEqualTo(48));
    expect(
      tester.getSize(
        find.descendant(
          of: back,
          matching: find.byKey(const Key('bil-crystal-arrow-bubble')),
        ),
      ),
      const Size.square(32),
    );
    await tester.tapAt(Offset(backTarget.center.dx, backTarget.top + 3));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('daily-log-water-shortcut')), findsOneWidget);
    expect(find.text('837 ml'), findsOneWidget);
    expect(
      find.text('Today: 837 ml'),
      findsNothing,
      reason: 'A historical selected day must not be labelled Today',
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(Duration.zero);
    await tester.idle();
    router.dispose();
    await database.close();
    await tester.pump();
  });
}
