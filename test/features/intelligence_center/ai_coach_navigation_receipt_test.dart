import '../../support/coach_conversation_entry.dart';

import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/diary_route_day_scope.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/intelligence_center/ai_coach_chat_copy.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/bil_tool_registry.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/coach_context_snapshot.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/intelligence_action.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/intelligence_message.dart';
import 'package:body_intelligence_log/features/intelligence_center/presentation/intelligence_center_page.dart';
import 'package:body_intelligence_log/features/intelligence_center/services/coach_action_presentation_policy.dart';
import 'package:body_intelligence_log/features/intelligence_center/services/coach_context_provider.dart';
import 'package:body_intelligence_log/features/intelligence_center/services/coach_overview_context_provider.dart';
import 'package:body_intelligence_log/features/intelligence_center/services/intelligence_health_context_provider.dart';
import 'package:body_intelligence_log/features/intelligence_center/services/local_model_gateway.dart';
import 'package:body_intelligence_log/shared/widgets/bil_pearl_feature_welcome.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  test('diary navigation requires a complete destination request', () {
    const policy = CoachActionPresentationPolicy();
    for (final command in [
      'Open my diary.',
      'Please open the daily log',
      'Go to my diary',
      'افتح السجل',
      'لو سمحت، افتح يومياتي',
    ]) {
      expect(policy.isExplicitDiaryOpen(command), isTrue, reason: command);
    }
    for (final other in [
      'Review my day',
      'Explain my sleep',
      'Can you explain my diary?',
      'Do not open my diary',
      'Open my diary and log 500 ml',
      'Open my diary for yesterday',
      'How do I open my diary?',
      'Save a note: Open my diary',
      'راجع يومي',
      'لا تفتح السجل',
      'اشرح نومي',
      'خطتي',
      'افتح سجل الماء',
      'افتح السجل ثم سجل ٥٠٠ مل',
    ]) {
      expect(policy.isExplicitDiaryOpen(other), isFalse, reason: other);
    }
  });

  testWidgets(
    'explicit diary commands navigate without a model call or a health write',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final gateway = _RecordingLanguageGateway();
      final opened = <(String, bool)>[];
      await tester.pumpWidget(
        _coachApp(
          database: db,
          gateway: gateway,
          navigation: (_, path, push) async {
            opened.add((path, push));
          },
        ),
      );
      try {
        await openCoachConversationFromOverview(tester);
        await tester.pumpAndSettle();
        for (final input in ['Open my diary', 'افتح السجل']) {
          await _send(tester, input);
          await tester.pumpAndSettle();
        }
        expect(opened, [('/daily-log', false), ('/daily-log', false)]);
        expect(gateway.locales, isEmpty);
        expect(await db.select(db.mealItems).get(), isEmpty);
        expect(await db.select(db.goals).get(), isEmpty);
      } finally {
        await _disposeCoachAndFlushDrift(tester);
      }
    },
  );

  testWidgets('day review English Arabic English switches actual gateway hint', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final gateway = _RecordingLanguageGateway();
    await tester.pumpWidget(
      _coachApp(
        database: database,
        navigation: (context, path, push) async {},
        gateway: gateway,
      ),
    );
    await openCoachConversationFromOverview(tester);
    await tester.pumpAndSettle();
    await _send(tester, 'Review my day');
    await _pumpUntilCalls(tester, gateway, 1);
    await _send(tester, 'اشرح لي تعافي جسمي اليوم');
    await _pumpUntilCalls(tester, gateway, 2);
    await _send(
      tester,
      'Review my day using only records shared in this request. If data is missing, say it cannot be verified. Use a heading and three bullets. Do not log or change anything.',
    );
    await _pumpUntilCalls(tester, gateway, 3);
    expect(gateway.locales, ['en', 'ar', 'en']);
    expect(gateway.detected, everyElement(isTrue));
    await _disposeCoachAndFlushDrift(tester);
  });

  testWidgets(
    'typed replies use current text then the last clear writing language',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final gateway = _RecordingLanguageGateway();
      await tester.pumpWidget(
        _coachApp(
          database: database,
          navigation: (context, path, push) async {},
          gateway: gateway,
        ),
      );
      await openCoachConversationFromOverview(tester);
      await tester.pumpAndSettle();

      await _send(tester, 'اشرح لي تعافي جسمي اليوم');
      await _pumpUntilCalls(tester, gateway, 1);
      await _send(tester, 'protein 30 g');
      await _pumpUntilCalls(tester, gateway, 2);
      await _send(tester, 'hi');
      await _pumpUntilCalls(tester, gateway, 3);

      expect(gateway.locales, <String>['ar', 'ar', 'en']);
      expect(gateway.detected, everyElement(isTrue));
      await _disposeCoachAndFlushDrift(tester);
    },
  );

  testWidgets('overview nutrition uses its day without moving diary history', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final historicalDay = DateTime(2026, 10, 3);
    final opened = <({Uri route, bool push, DateTime? day})>[];
    var now = DateTime.utc(2026, 10, 11, 5);
    String? visibleDay = '2026-10-10';

    await tester.pumpWidget(
      _coachApp(
        database: database,
        navigation: (_, _, _) async => fail('Expected a scoped diary route'),
        diaryNavigation: (_, path, push, day) async {
          opened.add((
            route: Uri.parse(path),
            push: push,
            day: day.selectedDateFor(database),
          ));
        },
        overrides: [
          selectedLogDateProvider.overrideWith((_) => historicalDay),
          intelligenceConversationClockProvider.overrideWithValue(() => now),
          coachDiaryPolicyProvider.overrideWith(
            (_) => DiaryDayPolicy.custom(
              zoneId: tz.UTC.name,
              cutoffMinutes: 240,
              locationForId: (_) => tz.UTC,
            ),
          ),
          coachOverviewPresentationContextProvider.overrideWith(
            (_) => visibleDay == null
                ? null
                : CoachOverviewContext(
                    snapshot: CoachContextSnapshot(
                      generatedAt: now,
                      diaryDayKey: visibleDay,
                      profile: const {},
                      weights: const [],
                      nutritionDays: const [],
                      waterHistory: const [],
                      computedHealth: const {},
                    ),
                  ),
          ),
        ],
      ),
    );
    try {
      await tester.pump(bilFeatureEntryDuration);
      await tester.pumpAndSettle();
      final overview = find.byKey(const Key('coach-reference-workspace'));
      final scope = ProviderScope.containerOf(tester.element(overview));
      await tester.tap(find.text('Calories'));
      await tester.pumpAndSettle();

      visibleDay = null;
      now = DateTime.utc(2026, 10, 11, 1, 30);
      scope.invalidate(coachOverviewPresentationContextProvider);
      await tester.pumpAndSettle();
      for (final macro in ['Protein', 'Carbs', 'Fat']) {
        await tester.tap(find.text(macro));
        await tester.pumpAndSettle();
      }
      expect(
        opened.map((entry) => entry.route.path),
        everyElement('/analytics/nutrition'),
      );
      expect(opened.map((entry) => entry.route.queryParameters['tab']), [
        null,
        'macros',
        'macros',
        'macros',
      ]);
      expect(opened.map((entry) => entry.push), everyElement(isTrue));
      expect(
        opened.map((entry) => entry.day),
        everyElement(DateTime(2026, 10, 10)),
      );
      expect(scope.read(selectedLogDateProvider), historicalDay);
    } finally {
      await _disposeCoachAndFlushDrift(tester);
    }
  });

  testWidgets('screen actions keep route and exact explicit or relative day', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final actions = <IntelligenceAction>[
      const BilToolRegistry().createAction(
        name: 'open_weight_log',
        arguments: const <String, Object?>{},
        label: 'Open weight history',
      )!,
      const IntelligenceAction(
        id: 'open-plan',
        type: IntelligenceActionType.openPlan,
        label: 'Open plan',
        requiresConfirmation: false,
      ),
      const IntelligenceAction(
        id: 'open-meals',
        type: IntelligenceActionType.reviewMeal,
        label: 'Open meals',
        requiresConfirmation: false,
      ),
      const IntelligenceAction(
        id: 'open-meals-yesterday',
        type: IntelligenceActionType.reviewMeal,
        label: 'Open meals yesterday',
        payload: {'dayOffset': -1},
        requiresConfirmation: false,
      ),
      const IntelligenceAction(
        id: 'open-meals-today',
        type: IntelligenceActionType.reviewMeal,
        label: 'Open meals today',
        payload: {'dayOffset': 0},
        requiresConfirmation: false,
      ),
      const IntelligenceAction(
        id: 'open-diary-water',
        type: IntelligenceActionType.openDailyLog,
        label: 'Open water diary',
        payload: {'action': 'water'},
        requiresConfirmation: false,
      ),
      const IntelligenceAction(
        id: 'open-workouts',
        type: IntelligenceActionType.reviewWorkout,
        label: 'Open workouts',
        requiresConfirmation: false,
      ),
    ];
    final message = IntelligenceMessage(
      id: 'coach-route-matrix',
      role: IntelligenceMessageRole.bil,
      kind: IntelligenceMessageKind.action,
      text: 'Choose a screen.',
      createdAt: DateTime.utc(2026, 9, 8),
      actionLinks: actions
          .map(IntelligenceMessageAction.fromAction)
          .whereType<IntelligenceMessageAction>()
          .toList(),
    );
    await PreferencesRepository(database).set(
      'intelligenceConversationV1',
      jsonEncode(<Object?>[message.toJson()]),
    );
    final opened = <(String, bool)>[];
    final diaryDays = <DateTime?>[];
    final rootHistory = DateTime(2026, 10, 3);
    final entryDay = DateTime(2026, 10, 7);
    await tester.pumpWidget(
      _coachApp(
        database: database,
        initialDiaryDay: DiaryRouteDay(date: entryDay, database: database),
        navigation: (_, path, push) async {
          opened.add((path, push));
        },
        diaryNavigation: (_, path, push, day) async {
          opened.add((path, push));
          diaryDays.add(day.selectedDateFor(database));
        },
        overrides: [
          selectedLogDateProvider.overrideWith((_) => rootHistory),
          intelligenceConversationClockProvider.overrideWithValue(
            () => DateTime.utc(2026, 10, 11, 1, 30),
          ),
          coachDiaryPolicyProvider.overrideWith(
            (_) => DiaryDayPolicy.custom(
              zoneId: tz.UTC.name,
              cutoffMinutes: 4 * 60,
              locationForId: (_) => tz.UTC,
            ),
          ),
        ],
      ),
    );
    await openCoachConversationFromOverview(tester);
    await tester.pumpAndSettle();

    // Restoring a chat no longer appends another welcome. Locate each actual
    // action independently of the transcript's sliver implementation.
    for (final action in actions) {
      final finder = find.byKey(
        Key('ai-coach-action-${action.type.name}-${action.id}'),
      );
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    expect(opened, <(String, bool)>[
      ('/weight-history', false),
      ('/plan?origin=dashboard', false),
      ('/daily-log?focus=meal', false),
      ('/daily-log?focus=meal', false),
      ('/daily-log?focus=meal', false),
      ('/daily-log?action=water', false),
      ('/wellness/workouts/log', true),
    ]);
    expect(diaryDays, [
      entryDay,
      DateTime(2026, 10, 9),
      DateTime(2026, 10, 10),
      entryDay,
    ]);
    final root = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
      listen: false,
    );
    expect(root.read(selectedLogDateProvider), rootHistory);
    await _disposeCoachAndFlushDrift(tester);
  });

  testWidgets('failed screen open is explicit and retry runs the same route', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final action = IntelligenceMessageAction.fromAction(
      const IntelligenceAction(
        id: 'open-plan',
        type: IntelligenceActionType.openPlan,
        label: 'Open plan',
        requiresConfirmation: false,
      ),
    )!;
    final message = IntelligenceMessage(
      id: 'coach-open-plan',
      role: IntelligenceMessageRole.bil,
      kind: IntelligenceMessageKind.action,
      text: 'Use the action below to open the requested screen.',
      createdAt: DateTime.utc(2026, 9, 8),
      actionLinks: <IntelligenceMessageAction>[action],
    );
    await PreferencesRepository(database).set(
      'intelligenceConversationV1',
      jsonEncode(<Object?>[message.toJson()]),
    );
    var attempts = 0;
    final openedPaths = <String>[];
    final firstAttempt = Completer<void>();

    await tester.pumpWidget(
      _coachApp(
        database: database,
        navigation: (context, path, push) async {
          attempts += 1;
          if (attempts == 1) await firstAttempt.future;
          openedPaths.add(path);
        },
      ),
    );
    await openCoachConversationFromOverview(tester);
    await tester.pumpAndSettle();

    final chip = find.byKey(const Key('ai-coach-action-openPlan-open-plan'));
    await Scrollable.ensureVisible(tester.element(chip), alignment: .5);
    await tester.tap(chip);
    await tester.pump();

    expect(
      find.text(AiCoachChatCopy.resolve('en', AiCoachChatCopy.opening)),
      findsOneWidget,
    );
    firstAttempt.completeError(StateError('synthetic route failure'));
    await tester.pump();

    expect(
      find.text(
        AiCoachChatCopy.resolve('en', AiCoachChatCopy.navigationFailed),
      ),
      findsOneWidget,
    );
    final retry = find.byKey(
      const Key('ai-coach-action-retry-openPlan-open-plan'),
    );
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    await tester.pump();

    expect(attempts, 2);
    expect(openedPaths, <String>['/plan?origin=dashboard']);
    expect(retry, findsNothing);
    expect(
      find.text(
        AiCoachChatCopy.resolve('en', AiCoachChatCopy.navigationFailed),
      ),
      findsNothing,
    );
    await _disposeCoachAndFlushDrift(tester);
  });

  testWidgets('open it reuses the latest trusted read-only action', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final action = IntelligenceMessageAction.fromAction(
      const IntelligenceAction(
        id: 'open-plan-follow-up',
        type: IntelligenceActionType.openPlan,
        label: 'Open plan',
        requiresConfirmation: false,
      ),
    )!;
    await PreferencesRepository(database).set(
      'intelligenceConversationV1',
      jsonEncode(<Object?>[
        IntelligenceMessage(
          id: 'coach-plan-follow-up',
          role: IntelligenceMessageRole.bil,
          kind: IntelligenceMessageKind.action,
          text: 'Your draft is ready to review.',
          createdAt: DateTime.utc(2026, 9, 8),
          actionLinks: <IntelligenceMessageAction>[action],
        ).toJson(),
      ]),
    );
    final openedPaths = <String>[];
    await tester.pumpWidget(
      _coachApp(
        database: database,
        navigation: (context, path, push) async {
          openedPaths.add(path);
        },
      ),
    );
    await openCoachConversationFromOverview(tester);
    await tester.pumpAndSettle();

    await _send(tester, 'Open it.');
    for (var attempt = 0; attempt < 40 && openedPaths.isEmpty; attempt += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(openedPaths, <String>['/plan?origin=dashboard']);
    expect(tester.takeException(), isNull);
    await _disposeCoachAndFlushDrift(tester);
  });

  testWidgets('Arabic weight-history request reads verified records in chat', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final openedPaths = <String>[];
    await tester.pumpWidget(
      _coachApp(
        database: database,
        snapshot: CoachContextSnapshot(
          generatedAt: DateTime(2026, 10, 25),
          profile: const {},
          weights: [
            CoachWeightPoint(at: DateTime(2026, 10, 1), kg: 90),
            CoachWeightPoint(at: DateTime(2026, 10, 23), kg: 88),
          ],
          nutritionDays: const [],
          waterHistory: const [],
          computedHealth: const {},
        ),
        navigation: (context, path, push) async {
          openedPaths.add(path);
        },
      ),
    );
    await openCoachConversationFromOverview(tester);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('ai-coach-question-field')),
      'استعرض سجل أوزاني',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    tester.testTextInput.hide();
    await tester.pump();
    await tester.tap(find.byKey(const Key('ai-coach-send-button')));
    final verifiedReply = find.textContaining('راجعت 2 قياسات مؤكدة');
    for (
      var attempt = 0;
      attempt < 80 && verifiedReply.evaluate().isEmpty;
      attempt += 1
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(
      openedPaths,
      isEmpty,
      reason: 'Reading does not launch another page.',
    );
    expect(verifiedReply, findsOneWidget);
    final reply = tester.widget<EditableText>(verifiedReply).controller.text;
    expect(reply, contains('2026-10-01'));
    expect(reply, contains('2026-10-23'));
    expect(reply, contains('90.0'));
    expect(reply, contains('88.0'));
    expect(reply, contains('-2.0'));
    expect(reply, contains('لا تثبت تغيّر الدهون'));
    expect(tester.takeException(), isNull);
    await _disposeCoachAndFlushDrift(tester);
  });
}

Future<void> _disposeCoachAndFlushDrift(WidgetTester tester) async {
  // Dispose Coach providers before the fake clock is torn down; cancelling
  // Drift query streams schedules a zero-delay timer in the same test zone.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(Duration.zero);
}

Widget _coachApp({
  required AppDatabase database,
  required IntelligenceCenterNavigationExecutor navigation,
  IntelligenceCenterDiaryNavigationExecutor? diaryNavigation,
  DiaryRouteDay? initialDiaryDay,
  List<Override> overrides = const [],
  LocalModelGateway? gateway,
  CoachContextSnapshot? snapshot,
}) {
  final router = GoRouter(
    initialLocation: '/intelligence-center',
    routes: <RouteBase>[
      GoRoute(
        path: '/intelligence-center',
        builder: (_, _) =>
            DiaryRouteDay.wrap(initialDiaryDay, const IntelligenceCenterPage()),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(database),
      intelligenceCenterNavigationExecutorProvider.overrideWithValue(
        navigation,
      ),
      intelligenceCenterDiaryNavigationExecutorProvider.overrideWithValue(
        diaryNavigation ??
            ((context, path, push, _) => navigation(context, path, push)),
      ),
      ...overrides,
      if (gateway != null)
        intelligenceCenterModelGatewayProvider.overrideWithValue(gateway),
      coachContextSnapshotProvider.overrideWith(
        (ref) async => snapshot ?? CoachContextSnapshot.empty(),
      ),
      if (snapshot != null)
        intelligenceConversationClockProvider.overrideWithValue(
          () => snapshot.generatedAt,
        ),
      intelligenceHealthContextProvider.overrideWith(
        (ref) async => const IntelligenceHealthContext(
          primaryMessage: '',
          explanation: <String>[],
          confidence: 1,
          evidence: <String>[],
          missingData: <String>[],
        ),
      ),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    ),
  );
}

Future<void> _send(WidgetTester tester, String value) async {
  await tester.enterText(
    find.byKey(const Key('ai-coach-question-field')),
    value,
  );
  FocusManager.instance.primaryFocus?.unfocus();
  tester.testTextInput.hide();
  await tester.pump();
  await tester.tap(find.byKey(const Key('ai-coach-send-button')));
}

Future<void> _pumpUntilCalls(
  WidgetTester tester,
  _RecordingLanguageGateway gateway,
  int count,
) async {
  for (
    var attempt = 0;
    attempt < 80 && gateway.locales.length < count;
    attempt++
  ) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(gateway.locales.length, count);
  await tester.pumpAndSettle();
}

class _RecordingLanguageGateway implements LocalModelGateway {
  final locales = <String>[];
  final detected = <bool>[];

  @override
  Future<LocalModelResult> answer({
    required String question,
    required String locale,
    required CoachContextSnapshot context,
    bool languageDetected = false,
    List<CoachConversationTurn> conversation = const [],
  }) async {
    locales.add(locale);
    detected.add(languageDetected);
    return const LocalModelResult.answer(
      LocalModelAnswer(text: 'Fixture answer.', action: null),
    );
  }
}
