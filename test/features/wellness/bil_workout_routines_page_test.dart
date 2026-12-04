import 'package:url_launcher_platform_interface/link.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'dart:async';
import 'dart:convert';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_accessibility_wellness.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_release_polish.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/daily_log_repository.dart';
import 'package:body_intelligence_log/data/repositories/diary_day_evidence_store.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/presentation/premium_label_badge.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/providers/daily_log_provider.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_day_policy_provider.dart';
import 'package:body_intelligence_log/features/wellness/domain/wellness_content_pack.dart';
import 'package:body_intelligence_log/features/wellness/domain/gym_six_month_plan.dart';
import 'package:body_intelligence_log/features/wellness/presentation/bil_workout_routines_page.dart';
import 'package:body_intelligence_log/features/wellness/services/wellness_media_cache.dart';
import 'package:body_intelligence_log/features/wellness/repositories/workout_discovery_catalog_repository.dart';
import 'package:body_intelligence_log/features/wellness/repositories/workout_release_catalog_repository.dart';
import 'package:body_intelligence_log/features/wellness/repositories/workout_discovery_localizer.dart';
import 'package:body_intelligence_log/features/wellness/presentation/workout_video_group_copy.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter_timezone'),
          (_) async => {'identifier': 'Asia/Amman'},
        );
  });

  testWidgets('retry reloads a failed gym plan as well as the video library', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      _TestApp(
        child: BilWorkoutRoutinesPage(
          loader: (_) async => [_verifiedWorkout],
          gymPlanLoader: () async {
            if (++attempts == 1) {
              throw StateError('synthetic catalog load failure');
            }
            return const GymSixMonthPlan(
              sourcePath: 'test',
              sourceContractId: 'test',
              sourceSha256: '',
              releaseManifestPath: 'test',
              releaseManifestSha256: '',
              months: [],
              sessions: [],
              warmups: GymPlanWarmups(exerciseIds: [], groups: []),
              libraryPages: [],
              exerciseIds: [],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('The installed workout library could not be opened.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Foundation strength'), findsOneWidget);
    expect(
      find.text('The installed workout library could not be opened.'),
      findsNothing,
    );
  });

  testWidgets('phone header renders the complete workout title readably', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _TestApp(child: BilWorkoutRoutinesPage(loader: (_) async => const [])),
    );
    await tester.pumpAndSettle();

    final titleFinder = find.byKey(
      const ValueKey('workout-videos-routines-title'),
    );
    final title = tester.widget<Text>(titleFinder);
    expect(title.data, 'Workouts');
    expect(title.overflow, TextOverflow.visible);
    expect(title.style?.fontSize, greaterThanOrEqualTo(16));
    final canonicalStyle = Theme.of(
      tester.element(find.byType(BilWorkoutRoutinesPage)),
    ).textTheme.titleLarge;
    expect(title.style?.fontSize, canonicalStyle?.fontSize);
    expect(title.style?.fontFamily, canonicalStyle?.fontFamily);
    expect(title.style?.fontWeight, FontWeight.w800);

    final richTitle = find.descendant(
      of: titleFinder,
      matching: find.byType(RichText),
    );
    expect(richTitle, findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(richTitle);
    const fullTitle = 'Workouts';
    expect(paragraph.text.toPlainText(), fullTitle);
    expect(paragraph.didExceedMaxLines, isFalse);
    final titleBounds = tester.getRect(richTitle);
    final appBarBounds = tester.getRect(find.byType(AppBar));
    final viewport = Offset.zero & const Size(320, 720);
    void expectInside(Rect bounds, Rect outer) {
      expect(bounds.left, greaterThanOrEqualTo(outer.left));
      expect(bounds.top, greaterThanOrEqualTo(outer.top));
      expect(bounds.right, lessThanOrEqualTo(outer.right));
      expect(bounds.bottom, lessThanOrEqualTo(outer.bottom));
    }

    for (final outer in [appBarBounds, viewport]) {
      expectInside(titleBounds, outer);
    }
    final lines = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: fullTitle.length),
    );
    expect(lines, isNotEmpty);
    Rect globalBox(TextBox box) => Rect.fromPoints(
      paragraph.localToGlobal(box.toRect().topLeft),
      paragraph.localToGlobal(box.toRect().bottomRight),
    );
    for (final line in lines) {
      for (final outer in [appBarBounds, viewport]) {
        expectInside(globalBox(line), outer);
      }
    }
    final actionBounds = [
      for (final key in ['workout-library-options'])
        tester.getRect(find.byKey(ValueKey(key))),
    ];
    // Keep the title clear of the menu hit target on compact screens.
    for (var offset = 0; offset < fullTitle.length; offset++) {
      if (fullTitle[offset].trim().isEmpty) continue;
      final glyphs = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: offset, extentOffset: offset + 1),
      );
      expect(glyphs, isNotEmpty);
      for (final glyph in glyphs) {
        final bounds = globalBox(glyph);
        for (final outer in [appBarBounds, viewport]) {
          expectInside(bounds, outer);
        }
        for (final action in actionBounds) {
          expect(bounds.overlaps(action), isFalse);
        }
      }
    }
    expect(titleFinder.hitTestable(), findsOneWidget);
    for (final key in ['workout-library-options']) {
      final action = find.byKey(ValueKey(key));
      expect(action.hitTestable(), findsOneWidget);
      final bounds = tester.getRect(action);
      expect(bounds.width, greaterThanOrEqualTo(48));
      expect(bounds.height, greaterThanOrEqualTo(48));
      expectInside(bounds, viewport);
      expect(titleBounds.overlaps(bounds), isFalse);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'discovery metadata explains why licensed videos are absent and offers packs',
    (tester) async {
      await tester.pumpWidget(
        _TestApp(
          child: BilWorkoutRoutinesPage(
            loader: (_) async => [_discoveryWorkoutWithoutMedia],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('workout-video-pack-not-installed')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('workout-verified-packs-action')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
      final action = tester.widget<FilledButton>(
        find.byKey(const ValueKey('workout-verified-packs-action')),
      );
      expect(action.onPressed, isNotNull);
    },
  );

  testWidgets(
    'verified routine supports details, truthful video state, logging, and saving',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 1050));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final logged = <String>[];

      await tester.pumpWidget(
        _TestApp(
          child: BilWorkoutRoutinesPage(
            loader: (_) async => [_verifiedWorkout],
            onLogWorkout: (item) async => logged.add(item.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Explore'), findsOneWidget);
      expect(find.text('Gym'), findsNothing);
      expect(find.text('Home'), findsNothing);
      expect(find.text('Wellness programs'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('workout-library-options')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('workout-programs-action')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('workout-packs-action')),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('My plans'), findsOneWidget);
      expect(find.text('Foundation strength'), findsOneWidget);
      expect(find.text('25 min'), findsOneWidget);
      expect(find.text('Dumbbells • Mat'), findsOneWidget);
      expect(find.text('Licensed video'), findsNothing);
      expect(find.text('Verified'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('workout-card-strength-01')));
      await tester.pumpAndSettle();

      expect(find.text('No licensed video in this pack'), findsOneWidget);
      expect(find.text('Workout steps'), findsOneWidget);
      expect(find.text('Brace your core.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('details-save-routine')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('log-workout-cta')));
      await tester.pumpAndSettle();
      expect(logged, ['strength-01']);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('My plans'));
      await tester.pumpAndSettle();

      expect(find.text('Foundation strength'), findsOneWidget);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getStringList('bil.saved_workout_routine_ids.v1'), [
        'strength-01',
      ]);
    },
  );

  for (final tag in ['en', 'ar']) {
    testWidgets('actual bench details show required equipment in $tag', (
      tester,
    ) async {
      // Asset decoding uses real engine/file IO; keep it outside FakeAsync.
      final discovery = (await tester.runAsync(() async {
        return const WorkoutDiscoveryCatalogRepository().parse(
          await rootBundle.loadString(
            WorkoutDiscoveryCatalogRepository.assetPath,
          ),
          await const WorkoutReleaseCatalogRepository().load(),
        );
      }))!;
      final source = discovery.singleWhere(
        (item) =>
            item.stableId ==
            'gym-six-month:resistance-upper-body-bench-push-up-technique',
      );
      final item = WorkoutDiscoveryLocalizer.fromDiscovery(
        discovery,
      ).localize(source, tag);
      final cache = _RecordingMediaCache();
      await tester.pumpWidget(
        _TestApp(
          locale: Locale(tag),
          entitlementLoader: () async =>
              _verifiedPaidState(CommercePlan.premium),
          child: BilWorkoutRoutineDetailsPage(
            item: item,
            initiallySaved: false,
            onToggleSaved: () async {},
            mediaCache: cache,
            offline: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final label = tag == 'en' ? 'stable bench' : 'عدد عناصر المعدات: 1';
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Chip, label), findsOneWidget);
      expect(find.text('none'), findsNothing);
      expect(find.text('دون معدات'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('routine builder translates internal group labels in $tag', (
      tester,
    ) async {
      // Asset decoding uses real engine/file IO; keep it outside FakeAsync.
      final discovery = (await tester.runAsync(() async {
        return const WorkoutDiscoveryCatalogRepository().parse(
          await rootBundle.loadString(
            WorkoutDiscoveryCatalogRepository.assetPath,
          ),
          await const WorkoutReleaseCatalogRepository().load(),
        );
      }))!;
      final source = discovery.singleWhere(
        (item) =>
            item.stableId ==
            'gym-six-month:resistance-upper-body-bench-push-up-technique',
      );
      final item = WorkoutDiscoveryLocalizer.fromDiscovery(
        discovery,
      ).localize(source, tag);
      await tester.pumpWidget(
        _TestApp(
          locale: Locale(tag),
          entitlementLoader: () async =>
              _verifiedPaidState(CommercePlan.premium),
          child: BilWorkoutRoutinesPage(loader: (_) async => [item]),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Tab).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('build-custom-routine')));
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(CheckboxListTile, item.title);
      expect(tile, findsOneWidget);
      expect(
        find.descendant(
          of: tile,
          matching: find.text(
            workoutVideoGroupTitleForTag(tag, item.category!),
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(item.category!), findsNothing);
      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getStringList('bil.custom_workout_routines.v1'),
        isNull,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('custom routine saves two movements and survives rebuild', (
    tester,
  ) async {
    Future<void> pumpPage() => tester.pumpWidget(
      _TestApp(
        child: BilWorkoutRoutinesPage(
          loader: (_) async => [_verifiedWorkout, _secondVerifiedWorkout],
        ),
      ),
    );

    await pumpPage();
    await tester.pumpAndSettle();
    await tester.tap(find.text('My plans'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('build-custom-routine')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Routine name'),
      'Balanced foundations',
    );
    await tester.tap(
      find.widgetWithText(CheckboxListTile, 'Foundation strength'),
    );
    await tester.tap(
      find.widgetWithText(CheckboxListTile, 'Foundation mobility'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Save').last);
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    final stored = preferences.getStringList('bil.custom_workout_routines.v1');
    expect(stored, hasLength(1));
    final record = jsonDecode(stored!.single) as Map<String, dynamic>;
    expect(record['name'], 'Balanced foundations');
    expect(record['itemIds'], ['strength-01', 'mobility-01']);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpPage();
    await tester.pumpAndSettle();
    await tester.tap(find.text('My plans'));
    await tester.pumpAndSettle();
    expect(find.text('Balanced foundations'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('43 min'), findsOneWidget);
  });

  for (final includeTimedMovement in [false, true]) {
    testWidgets(
      'preview seconds do not estimate workout duration (mixed: $includeTimedMovement)',
      (tester) async {
        final clip = _workoutForCategory(
          'clip-10s',
          'Strength',
          releaseBundleId: 'home-training',
          syntheticPreview: true,
          durationMinutes: null,
          durationSeconds: 10,
        );
        SharedPreferences.setMockInitialValues({
          'bil.custom_workout_routines.v1': <String>[
            jsonEncode({
              'id': 'custom-preview-time',
              'name': 'My routine',
              'description': '',
              'itemIds': [
                if (includeTimedMovement) _verifiedWorkout.id,
                clip.id,
              ],
            }),
          ],
        });
        await tester.pumpWidget(
          _TestApp(
            child: BilWorkoutRoutinesPage(
              loader: (_) async => [
                if (includeTimedMovement) _verifiedWorkout,
                clip,
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('My plans'));
        await tester.pumpAndSettle();
        final metric = tester
            .element(find.text('Est. duration'))
            .findAncestorWidgetOfExactType<Column>()!;
        expect(metric.children.whereType<Text>().first.data, '—');
      },
    );
  }

  testWidgets('failed custom routine write keeps builder input for retry', (
    tester,
  ) async {
    var writes = 0;
    await tester.pumpWidget(
      _TestApp(
        child: BilWorkoutRoutinesPage(
          loader: (_) async => [_verifiedWorkout],
          customRoutineWriter: (_) async {
            writes++;
            return false;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('My plans'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('build-custom-routine')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Routine name'),
      'Keep this draft',
    );
    await tester.tap(
      find.widgetWithText(CheckboxListTile, 'Foundation strength'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Save').last);
    await tester.pumpAndSettle();

    expect(writes, 1);
    expect(find.text('Keep this draft'), findsOneWidget);
    expect(find.text('Build routine'), findsWidgets);
    expect(
      find.text('The routine could not be saved. Try again.'),
      findsWidgets,
    );
  });

  testWidgets('malformed and duplicate stored custom routines fail closed', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'bil.custom_workout_routines.v1': <String>[
        jsonEncode({
          'id': 'custom-valid',
          'name': 'Valid routine',
          'description': '',
          'itemIds': ['strength-01'],
        }),
        jsonEncode({
          'id': 'custom-valid',
          'name': 'Duplicate id',
          'description': '',
          'itemIds': ['strength-01'],
        }),
        jsonEncode({
          'id': '',
          'name': 'Blank id',
          'description': '',
          'itemIds': ['strength-01'],
        }),
        jsonEncode({
          'id': 'custom-duplicate-movement',
          'name': 'Duplicate movements',
          'description': '',
          'itemIds': ['strength-01', 'strength-01'],
        }),
      ],
    });
    await tester.pumpWidget(
      _TestApp(
        child: BilWorkoutRoutinesPage(loader: (_) async => [_verifiedWorkout]),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('My plans'));
    await tester.pumpAndSettle();
    expect(find.text('Valid routine'), findsOneWidget);
    expect(find.text('Duplicate id'), findsNothing);
    expect(find.text('Blank id'), findsNothing);
    expect(find.text('Duplicate movements'), findsNothing);
  });

  testWidgets('empty library offers honest non-playable metadata covers', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _TestApp(
        locale: const Locale('ar'),
        themeMode: ThemeMode.dark,
        child: BilWorkoutRoutinesPage(
          offline: true,
          loader: (_) async => const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('لا توجد تمارين مثبتة للاستخدام دون اتصال'),
      findsOneWidget,
    );
    expect(
      find.text(
        'معاينات أصلية من BIL. سجّل نشاطًا الآن، أو ثبّت حزمة مراجعة للروتينات الموجّهة. لا يتوفر فيديو من المعاينة.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('workout-metadata-preview-cardio')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('workout-metadata-preview-strength')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    expect(find.text('إدارة الحزم المراجعة'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('workout-verified-packs-action')).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('workout-preview-manage-packs')),
      findsNothing,
    );
    expect(
      Directionality.of(
        tester.element(
          find.byKey(const ValueKey('workout-metadata-preview-cardio')),
        ),
      ),
      TextDirection.rtl,
    );
  });

  testWidgets('default logger preserves today and records trusted provenance', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(database.close);
    final repository = DailyLogRepository(database);
    final today = DateTime.now();
    await repository.save(
      date: today,
      notes: 'keep this note',
      exerciseNotes: '{"kind":"manual","title":"Walk"}',
    );

    await tester.pumpWidget(
      _TestApp(
        database: database,
        child: BilWorkoutRoutinesPage(loader: (_) async => [_verifiedWorkout]),
      ),
    );
    await tester.pumpAndSettle();
    final workoutCard = find.byKey(const ValueKey('workout-card-strength-01'));
    await tester.ensureVisible(workoutCard);
    await tester.pumpAndSettle();
    await tester.tap(workoutCard);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('log-workout-cta')));
    await tester.pumpAndSettle();

    final saved = await repository.getForDay(today);
    expect(saved?.notes, 'keep this note');
    final lines = saved!.exerciseNotes!.split('\n');
    expect(lines, hasLength(2));
    final routine = jsonDecode(lines.last) as Map<String, dynamic>;
    expect(routine['kind'], 'trusted_workout_routine');
    expect(routine['id'], 'strength-01');
    expect(routine['title'], 'Foundation strength');
    expect(routine['durationMinutes'], 25);
    expect(routine['source'], 'https://bilhealth.com/workouts/strength-01');
    expect(routine['recordedAt'], isA<String>());
    expect(routine, isNot(contains('calories')));
  });

  testWidgets('trusted routine keeps the diary day separate from the instant', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(database.close);
    final repository = DailyLogRepository(database);
    final selectedDay = DateTime(2026, 8, 13);
    final occurredAt = DateTime(2026, 8, 14, 0, 1);
    await repository.save(date: selectedDay, notes: 'selected day note');
    await repository.save(date: occurredAt, notes: 'current day note');

    await tester.pumpWidget(
      _TestApp(
        database: database,
        diaryClock: () => occurredAt,
        child: BilWorkoutRoutinesPage(
          diaryEntry: (date: selectedDay, isCurrent: () => true),
          loader: (_) async => [_verifiedWorkout],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final workoutCard = find.byKey(const ValueKey('workout-card-strength-01'));
    await tester.ensureVisible(workoutCard);
    await tester.pumpAndSettle();
    await tester.tap(workoutCard);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('log-workout-cta')));
    await tester.pumpAndSettle();

    final selected = await repository.getForDay(selectedDay);
    final routine =
        jsonDecode(selected!.exerciseNotes!) as Map<String, dynamic>;
    expect(selected.notes, 'selected day note');
    expect(routine['kind'], 'trusted_workout_routine');
    expect(routine['recordedAt'], occurredAt.toUtc().toIso8601String());
    final evidence = await DiaryDayEvidenceStore(
      database,
    ).read(DiaryDayEvidenceKind.exercise, routine['eventUuid'] as String);
    expect(evidence?.dayKey, '2026-08-13');
    expect(evidence?.eventInstant, occurredAt.toUtc());
    expect(evidence?.source, DiaryDaySource.explicitSelection);
    final today = await repository.getForDay(occurredAt);
    expect(today?.notes, 'current day note');
    expect(today?.exerciseNotes, isNull);
  });

  testWidgets('direct guided workout follows the configured diary boundary', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(database.close);
    final policy = DiaryDayPolicy.custom(
      zoneId: 'UTC',
      cutoffMinutes: 4 * 60,
      locationForId: (_) => tz.UTC,
    );
    final instant = DateTime.utc(2026, 8, 14, 1, 15);
    await tester.pumpWidget(
      _TestApp(
        database: database,
        diaryClock: () => instant,
        diaryPolicy: policy,
        child: BilWorkoutRoutinesPage(loader: (_) async => [_verifiedWorkout]),
      ),
    );
    await tester.pumpAndSettle();
    final workoutCard = find.byKey(const ValueKey('workout-card-strength-01'));
    await tester.ensureVisible(workoutCard);
    await tester.tap(workoutCard);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('log-workout-cta')));
    await tester.pumpAndSettle();

    final logs = DailyLogRepository(database);
    final previousDay = await logs.getForDay(DateTime(2026, 8, 13));
    final entry =
        jsonDecode(previousDay!.exerciseNotes!) as Map<String, dynamic>;
    final evidence = await DiaryDayEvidenceStore(
      database,
    ).read(DiaryDayEvidenceKind.exercise, entry['eventUuid'] as String);
    expect(evidence?.eventInstant, instant);
    expect(evidence?.source, DiaryDaySource.customCutoff);
    expect(evidence?.policyCutoffMinutes, 240);
    expect(await logs.getForDay(DateTime(2026, 8, 14)), isNull);
  });

  testWidgets(
    'workout gold badge needs verified denial and explicit preview confirmation',
    (tester) async {
      final lookup = Completer<SubscriptionState>();
      final mediaCache = _RecordingMediaCache();
      addTearDown(mediaCache.dispose);
      var plansVisits = 0;
      final router = GoRouter(
        initialLocation: '/routine',
        routes: [
          GoRoute(
            path: '/routine',
            builder: (_, _) => BilWorkoutRoutineDetailsPage(
              item: _paidWorkout,
              initiallySaved: false,
              onToggleSaved: () async {},
              mediaCache: mediaCache,
              offline: true,
            ),
          ),
          GoRoute(
            path: '/plans',
            builder: (_, _) {
              plansVisits++;
              return const Scaffold(body: Text('Explicit Plans destination'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            verifiedEntitlementOwnerSeedProvider.overrideWithValue(
              'workout-detail-qa',
            ),
            verifiedEntitlementOwnerProvider.overrideWith(
              (_) => Stream.value('workout-detail-qa'),
            ),
            verifiedSubscriptionStateProvider.overrideWith(
              (_) => lookup.future,
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            supportedLocales: const [Locale('en')],
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.widget<PremiumLabelBadge>(find.byType(PremiumLabelBadge)).onTap,
        isNull,
      );
      expect(plansVisits, 0);
      expect(find.text('PRIVATE INSTRUCTION MUST STAY HIDDEN'), findsNothing);
      lookup.complete(
        SubscriptionState(
          plan: CommercePlan.free,
          entitlements: FreePlan.entitlements,
          authority: EntitlementAuthority.verifiedServer,
          isPurchasable: true,
          canRestorePurchases: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<PremiumLabelBadge>(find.byType(PremiumLabelBadge)).onTap,
        isNotNull,
      );
      await tester.tap(find.byType(PremiumLabelBadge));
      await tester.pumpAndSettle();
      expect(plansVisits, 0);
      expect(
        find.byKey(const ValueKey('premium-feature-upgrade-preview-film')),
        findsOneWidget,
      );
      final viewPlans = find.byKey(const ValueKey('premium-route-upgrade-cta'));
      await tester.ensureVisible(viewPlans);
      await tester.tap(viewPlans);
      await tester.pumpAndSettle();
      expect(plansVisits, 1);
      expect(find.text('Explicit Plans destination'), findsOneWidget);
      expect(mediaCache.videoResolutions, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'paid routine stays locked and never reveals instructions without verified access',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final mediaCache = _RecordingMediaCache();
      addTearDown(mediaCache.dispose);

      await tester.pumpWidget(
        _TestApp(
          child: BilWorkoutRoutinesPage(
            loader: (_) async => [_paidWorkout],
            mediaCache: mediaCache,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PremiumLabelBadge), findsOneWidget);
      expect(
        find.byKey(const ValueKey('premium-collection-upgrade')),
        findsOneWidget,
      );
      expect(
        find.textContaining(RegExp(r'\bPremium\b', caseSensitive: false)),
        findsOneWidget,
      );
      expect(find.text('PRIVATE INSTRUCTION MUST STAY HIDDEN'), findsNothing);
      expect(mediaCache.posterResolutions, 1);
      expect(
        mediaCache.videoResolutions,
        0,
        reason: 'The glass wall may show the approved poster, never paid MP4.',
      );
    },
  );

  testWidgets(
    'open paid details relock immediately when verified access is revoked',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var entitlement = _verifiedPaidState(CommercePlan.pro);
      late BuildContext providerContext;
      final mediaCache = _RecordingMediaCache();
      addTearDown(mediaCache.dispose);

      await tester.pumpWidget(
        _TestApp(
          entitlementLoader: () async => entitlement,
          child: Builder(
            builder: (context) {
              providerContext = context;
              return BilWorkoutRoutinesPage(
                loader: (_) async => [_paidWorkout],
                mediaCache: mediaCache,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('locked-workout-badge')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('workout-card-pro-01')));
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE INSTRUCTION MUST STAY HIDDEN'), findsOneWidget);
      expect(find.byKey(const ValueKey('log-workout-cta')), findsOneWidget);

      entitlement = FreePlan.createState();
      ProviderScope.containerOf(
        providerContext,
      ).invalidate(verifiedSubscriptionStateProvider);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('unlock-workout-cta')), findsOneWidget);
      expect(find.byKey(const ValueKey('log-workout-cta')), findsNothing);
      expect(find.text('PRIVATE INSTRUCTION MUST STAY HIDDEN'), findsNothing);
    },
  );

  testWidgets(
    'localized categories use distinct promotional covers with safe semantics',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final semantics = tester.ensureSemantics();
      final cases =
          <
            ({Locale locale, String category, String asset, String safetyLabel})
          >[
            (
              locale: const Locale('en'),
              category: 'Strength',
              asset: 'workout_strength_cover_v1.png',
              safetyLabel: 'not an exercise instruction',
            ),
            (
              locale: const Locale('es'),
              category: 'Cardio',
              asset: 'workout_cardio_cover_v1.png',
              safetyLabel: 'no es una instrucción de movimiento',
            ),
            (
              locale: const Locale('fr'),
              category: 'Mobilité',
              asset: 'workout_mobility_cover_v1.png',
              safetyLabel: 'ce n’est pas une instruction de mouvement',
            ),
            (
              locale: const Locale('tr'),
              category: 'Yüksek yoğunluk aralıklı',
              asset: 'workout_hiit_cover_v1.png',
              safetyLabel: 'hareket talimatı değildir',
            ),
            (
              locale: const Locale('ar'),
              category: 'كيتل بيل',
              asset: 'workout_kettlebell_cover_v1.png',
              safetyLabel: 'وليست تعليمات لأداء الحركة',
            ),
            (
              locale: const Locale('en'),
              category: 'Recovery',
              asset: 'workout_recovery_cover_v1.png',
              safetyLabel: 'not an exercise instruction',
            ),
            (
              locale: const Locale('en'),
              category: 'home-core-stability',
              asset: 'workout_strength_cover_v1.png',
              safetyLabel: 'not an exercise instruction',
            ),
            (
              locale: const Locale('en'),
              category: 'home-balance-coordination',
              asset: 'workout_mobility_cover_v1.png',
              safetyLabel: 'not an exercise instruction',
            ),
            (
              locale: const Locale('en'),
              category: 'gym-push',
              asset: 'workout_strength_cover_v1.png',
              safetyLabel: 'not an exercise instruction',
            ),
          ];

      for (var index = 0; index < cases.length; index++) {
        final entry = cases[index];
        final item = _workoutForCategory('visual-$index', entry.category);
        await tester.pumpWidget(
          _TestApp(
            locale: entry.locale,
            child: BilWorkoutRoutinesPage(
              key: ValueKey('visual-cover-$index'),
              loader: (_) async => [item],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final card = find.byKey(ValueKey('workout-card-${item.stableId}'));
        // Materialize the actual lazy card through its page-body viewport.
        final bodyScrollable = find
            .descendant(
              of: find.byKey(const ValueKey('workout-library-tab-0')),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              ),
            )
            .first;
        await tester.scrollUntilVisible(
          card,
          200,
          scrollable: bodyScrollable,
          maxScrolls: 20,
        );
        await tester.pumpAndSettle();
        expect(card.hitTestable(), findsOneWidget);

        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Image &&
                widget.image is AssetImage &&
                (widget.image as AssetImage).assetName.endsWith(entry.asset),
          ),
          findsOneWidget,
          reason: 'Missing local fallback for ${entry.category}',
        );
        expect(
          find.bySemanticsLabel(RegExp(RegExp.escape(entry.safetyLabel))),
          findsOneWidget,
          reason: 'Unsafe or missing semantics for ${entry.category}',
        );
      }
      semantics.dispose();
    },
  );

  testWidgets('one premium hub keeps Gym and Home in bounded plan sections', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 1050));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final gym = List.generate(
      6,
      (index) => _workoutForCategory(
        'gym-push-$index',
        'Strength',
        title: 'Push movement $index',
        releaseBundleId: 'gym-six-month',
        primaryPlanGroupId: 'gym-push',
        planGroupIds: const ['gym-push'],
      ),
    );
    final home = _workoutForCategory(
      'home-core-0',
      'Core',
      releaseBundleId: 'home-training',
      primaryPlanGroupId: 'home-core-stability',
      planGroupIds: const ['home-core-stability'],
    );
    await tester.pumpWidget(
      _TestApp(
        child: BilWorkoutRoutinesPage(loader: (_) async => [...gym, home]),
      ),
    );
    await tester.pumpAndSettle();

    await _openWorkoutFilters(tester);
    await tester.tap(find.byKey(const ValueKey('workout-scope-gym')));
    await tester.pumpAndSettle();
    expect(find.text('Push'), findsOneWidget);
    var row = tester.widget<ListView>(
      find.byKey(const ValueKey('workout-category-Push')),
    );
    expect(row.childrenDelegate.estimatedChildCount, 9);
    await tester.tap(find.text('See all'));
    await tester.pumpAndSettle();
    row = tester.widget<ListView>(
      find.byKey(const ValueKey('workout-category-Push')),
    );
    expect(row.childrenDelegate.estimatedChildCount, 11);

    await _openWorkoutFilters(tester);
    await tester.tap(find.byKey(const ValueKey('workout-scope-home')));
    await tester.pumpAndSettle();
    expect(find.text('Core stability'), findsOneWidget);
    expect(find.text('Push'), findsNothing);
  });

  testWidgets(
    'presenter filter uses explicit metadata without claiming training eligibility',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 1050));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final male = _workoutForCategory(
        'male-preview',
        'Strength',
        title: 'Men presenter preview',
        audience: WellnessWorkoutAudience.men,
        presenter: WellnessWorkoutPresenter.adultMale,
        syntheticPreview: true,
      );
      final female = _workoutForCategory(
        'female-preview',
        'Strength',
        title: 'Women presenter preview',
        audience: WellnessWorkoutAudience.women,
        presenter: WellnessWorkoutPresenter.adultFemale,
        syntheticPreview: true,
      );

      await tester.pumpWidget(
        _TestApp(
          child: BilWorkoutRoutinesPage(loader: (_) async => [male, female]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Workout audience'), findsNothing);
      await _openWorkoutFilters(tester);
      expect(find.text('Workout audience'), findsOneWidget);
      expect(
        find.textContaining('does not determine training'),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('workout-presenter-filter-men')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Men presenter preview'), findsOneWidget);
      expect(find.text('Women presenter preview'), findsNothing);
      expect(find.text('Adult male presenter'), findsNothing);
      expect(find.text('Generated preview'), findsOneWidget);

      await _openWorkoutFilters(tester);
      await tester.tap(
        find.byKey(const ValueKey('workout-presenter-filter-women')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Women presenter preview'), findsOneWidget);
      expect(find.text('Men presenter preview'), findsNothing);
      expect(find.text('Adult female presenter'), findsNothing);
      final card = find.byKey(const ValueKey('workout-card-female-preview'));
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Adult female presenter'), findsOneWidget);
    },
  );

  testWidgets('presenter disclaimer uses training suitability in five locales', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 1050));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final workout = _workoutForCategory(
      'localized-presenter-preview',
      'Strength',
      presenter: WellnessWorkoutPresenter.adultMale,
      syntheticPreview: true,
    );
    final cases = <(Locale, String)>[
      (
        const Locale('en'),
        'Visual preference only; it does not determine training suitability.',
      ),
      (const Locale('ar'), 'تفضيل بصري فقط؛ ولا يحدد مدى ملاءمة التمرين.'),
      (
        const Locale('fr'),
        'Préférence visuelle uniquement ; elle ne détermine pas l’aptitude à l’entraînement.',
      ),
      (
        const Locale('es'),
        'Solo es una preferencia visual; no determina la aptitud para entrenar.',
      ),
      (
        const Locale('tr'),
        'Yalnızca görsel bir tercihtir; antrenman uygunluğunu belirlemez.',
      ),
    ];

    for (var index = 0; index < cases.length; index++) {
      final entry = cases[index];
      final localeTag = BilLocalePolicy.canonicalTag(entry.$1);
      final expected = ReleasePolishRuntimeCopy.textForLocale(
        ReleasePolishRuntimeCopy.presenterSuitability,
        entry.$1,
      );
      await tester.pumpWidget(
        _TestApp(
          locale: entry.$1,
          child: BilWorkoutRoutinesPage(
            key: ValueKey('localized-presenter-disclaimer-$index'),
            loader: (_) async => [workout],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(expected.trim(), isNotEmpty, reason: localeTag);
      expect(find.text(expected), findsNothing);
      expect(
        find.text(
          AccessibilityWellnessRuntimeCopy.verifiedWorkoutVideoCount(
            1,
            localeTag,
          ),
        ),
        findsNothing,
      );
      await _openWorkoutFilters(tester);
      expect(find.text(expected), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
  });
  testWidgets('Arabic filters keep the last choice above the iPhone inset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      _TestApp(
        locale: const Locale('ar'),
        child: BilWorkoutRoutinesPage(loader: (_) async => [_verifiedWorkout]),
      ),
    );
    await tester.pumpAndSettle();
    await _openWorkoutFilters(tester);
    final lastChoice = find.byKey(
      const ValueKey('workout-presenter-filter-women'),
    );
    await tester.ensureVisible(lastChoice);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(lastChoice).dy, lessThanOrEqualTo(844 - 34));
    expect(lastChoice.hitTestable(), findsOneWidget);
    await tester.tap(lastChoice);
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final outcome in ['opened', 'unavailable', 'exception']) {
    testWidgets(
      'actual source button opens public HTML without playback or diary mutation: $outcome',
      (tester) async {
        final previousLauncher = UrlLauncherPlatform.instance;
        final launcher = _SourceLauncher(outcome);
        UrlLauncherPlatform.instance = launcher;
        addTearDown(() => UrlLauncherPlatform.instance = previousLauncher);
        var logs = 0;
        final source = Uri.parse(
          'https://workouts.bilhealth.com/v2/objects/workouts/v1/home/movements/balance-coordination-airplane-balance-supported.mp4',
        );
        final item = _workoutForCategory(
          'source-link-qa',
          'Strength',
          sourceUrl: source,
        );
        await tester.pumpWidget(
          _TestApp(
            child: BilWorkoutRoutinesPage(
              loader: (_) async => [item],
              onLogWorkout: (_) async {
                logs++;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        final card = find.byKey(const ValueKey('workout-card-source-link-qa'));
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        await tester.tap(card);
        await tester.pumpAndSettle();
        final button = find.byKey(const Key('workout-original-source-link'));
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(launcher.urls, [
          'https://workouts.bilhealth.com/v2/source/workouts/v1/home/movements/balance-coordination-airplane-balance-supported.mp4',
        ]);
        expect(launcher.modes, [PreferredLaunchMode.externalApplication]);
        expect(
          item.sourceUrl,
          source,
          reason: 'The signed catalog playback/source pin remains unchanged.',
        );
        expect(logs, 0);
        expect(button, findsOneWidget);
        if (outcome != 'opened') {
          expect(
            find.textContaining('cannot be opened safely'),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}

class _TestApp extends StatelessWidget {
  const _TestApp({
    required this.child,
    this.locale = const Locale('en'),
    this.themeMode = ThemeMode.light,
    this.database,
    this.entitlementLoader,
    this.diaryClock,
    this.diaryPolicy,
  });

  final Widget child;
  final Locale locale;
  final ThemeMode themeMode;
  final AppDatabase? database;
  final Future<SubscriptionState> Function()? entitlementLoader;
  final DateTime Function()? diaryClock;
  final DiaryDayPolicy? diaryPolicy;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      verifiedSubscriptionStateProvider.overrideWith(
        (ref) async => entitlementLoader == null
            ? FreePlan.createState()
            : await entitlementLoader!(),
      ),
      if (database != null) databaseProvider.overrideWithValue(database!),
      if (diaryClock != null)
        dailyLogCalendarClockProvider.overrideWithValue(diaryClock!),
      if (diaryPolicy != null)
        diaryDayPolicyProvider.overrideWithValue(AsyncData(diaryPolicy!)),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF087AC1)),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4DB7F5),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      themeMode: themeMode,
      home: child,
    ),
  );
}

final _verifiedWorkout = WellnessContentItem(
  id: 'strength-01',
  type: WellnessContentType.workouts,
  locale: 'en',
  title: 'Foundation strength',
  description: 'A measured full-body routine for controlled repetitions.',
  publisher: 'BIL Health',
  sourceUrl: Uri.parse('https://bilhealth.com/workouts/strength-01'),
  licenseName: 'BIL licensed original',
  verified: true,
  durationMinutes: 25,
  difficulty: 'Beginner',
  category: 'Strength',
  equipment: const ['Dumbbells', 'Mat'],
  steps: const [
    'Brace your core.',
    'Move through a comfortable range.',
    'Stop if your form breaks down.',
  ],
  author: 'BIL exercise review team',
  attribution: 'Reviewed original routine',
  reviewedAt: DateTime.utc(2026, 8, 1),
  safetyReviewed: true,
);

final _discoveryWorkoutWithoutMedia = WellnessContentItem(
  id: 'strength-discovery-01',
  type: WellnessContentType.workouts,
  locale: 'en',
  title: 'Foundation strength preview',
  description: 'A catalog preview without installed routine media.',
  publisher: 'BIL Health',
  sourceUrl: Uri.parse('https://bilhealth.com/workouts/strength-discovery-01'),
  licenseName: 'BIL reviewed discovery metadata',
  verified: true,
  durationMinutes: 25,
  difficulty: 'Beginner',
  category: 'Strength',
  minimumAccess: WellnessContentAccess.pro,
  releaseBundleId: 'home-training',
  releaseKey: 'home-training:strength-discovery-01',
);

final _secondVerifiedWorkout = WellnessContentItem(
  id: 'mobility-01',
  type: WellnessContentType.workouts,
  locale: 'en',
  title: 'Foundation mobility',
  description: 'A controlled mobility routine for a comfortable range.',
  publisher: 'BIL Health',
  sourceUrl: Uri.parse('https://bilhealth.com/workouts/mobility-01'),
  licenseName: 'BIL licensed original',
  verified: true,
  durationMinutes: 18,
  difficulty: 'Beginner',
  category: 'Recovery',
  equipment: const ['Mat'],
  steps: const ['Move through a comfortable range.'],
  author: 'BIL exercise review team',
  attribution: 'Reviewed original routine',
  reviewedAt: DateTime.utc(2026, 8, 1),
  safetyReviewed: true,
);

final _paidWorkout = WellnessContentItem(
  id: 'pro-01',
  type: WellnessContentType.workouts,
  locale: 'en',
  title: 'Advanced verified strength',
  description: 'A paid routine with server-controlled instructions.',
  publisher: 'BIL Health',
  sourceUrl: Uri.parse('https://bilhealth.com/workouts/pro-01'),
  licenseName: 'BIL licensed original',
  verified: true,
  durationMinutes: 30,
  difficulty: 'Advanced',
  category: 'Strength',
  equipment: const ['Dumbbells'],
  steps: const ['PRIVATE INSTRUCTION MUST STAY HIDDEN'],
  author: 'BIL exercise review team',
  attribution: 'Reviewed original routine',
  reviewedAt: DateTime.utc(2026, 8, 1),
  safetyReviewed: true,
  minimumAccess: WellnessContentAccess.pro,
  imageMedia: WellnessMediaAsset(
    url: Uri.parse('https://cdn.bilhealth.com/workouts/pro-01.webp'),
    mimeType: 'image/webp',
    sha256: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    sizeBytes: 2048,
  ),
  videoMedia: WellnessMediaAsset(
    url: Uri.parse('https://cdn.bilhealth.com/workouts/pro-01.mp4'),
    mimeType: 'video/mp4',
    sha256: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    sizeBytes: 4096,
  ),
);

SubscriptionState _verifiedPaidState(CommercePlan plan) => SubscriptionState(
  plan: plan,
  entitlements: const {},
  authority: EntitlementAuthority.verifiedServer,
  currentPeriodEndsAt: DateTime.utc(2099),
  isPurchasable: false,
  canRestorePurchases: true,
);

class _RecordingMediaCache extends WellnessMediaCache {
  int posterResolutions = 0;
  int videoResolutions = 0;

  @override
  Future<WellnessMediaCacheResult> resolve(
    WellnessMediaAsset asset, {
    required bool online,
  }) async {
    if (asset.mimeType.startsWith('image/')) posterResolutions += 1;
    if (asset.mimeType.startsWith('video/')) videoResolutions += 1;
    return const WellnessMediaCacheResult.unavailableOffline();
  }
}

WellnessContentItem _workoutForCategory(
  String id,
  String category, {
  String? title,
  Uri? sourceUrl,
  WellnessWorkoutAudience audience = WellnessWorkoutAudience.all,
  WellnessWorkoutPresenter presenter = WellnessWorkoutPresenter.neutral,
  bool syntheticPreview = false,
  int? durationMinutes = 20,
  int? durationSeconds,
  String? releaseBundleId,
  String? primaryPlanGroupId,
  List<String> planGroupIds = const [],
}) => WellnessContentItem(
  id: id,
  type: WellnessContentType.workouts,
  locale: 'en',
  title: title ?? '$category routine',
  description: 'A verified routine with a promotional category cover.',
  publisher: 'BIL Health',
  sourceUrl: sourceUrl ?? Uri.parse('https://bilhealth.com/workouts/$id'),
  licenseName: 'BIL licensed original',
  verified: true,
  durationMinutes: durationMinutes,
  durationSeconds: durationSeconds,
  difficulty: 'Beginner',
  audience: audience,
  presenter: presenter,
  syntheticPerformer: syntheticPreview,
  releaseBundleId: releaseBundleId,
  releaseKey: releaseBundleId == null ? null : '$releaseBundleId:$id',
  primaryPlanGroupId: primaryPlanGroupId,
  planGroupIds: planGroupIds,
  videoMedia: syntheticPreview
      ? WellnessMediaAsset(
          url: Uri.parse('https://cdn.bilhealth.com/workouts/$id.mp4'),
          mimeType: 'video/mp4',
          sha256:
              'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
          sizeBytes: 4096,
          mediaRole: WellnessMediaRole.preview,
        )
      : null,
  category: category,
  equipment: const [],
  steps: const ['Follow the verified movement instructions.'],
  author: 'BIL exercise review team',
  attribution: 'Reviewed original routine',
  reviewedAt: DateTime.utc(2026, 8, 1),
  safetyReviewed: true,
);

class _SourceLauncher extends UrlLauncherPlatform {
  _SourceLauncher(this.outcome);
  final String outcome;
  @override
  LinkDelegate? get linkDelegate => null;
  final urls = <String>[];
  final modes = <PreferredLaunchMode>[];
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    modes.add(options.mode);
    if (outcome == 'exception') {
      throw PlatformException(code: 'synthetic-browser-failure');
    }
    return outcome == 'opened';
  }
}

Future<void> _openWorkoutFilters(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('workout-library-filter')));
  await tester.pumpAndSettle();
}
