import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/services/runtime_permission_policy.dart';
import 'package:body_intelligence_log/shared/widgets/bil_native_settings_icon.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/data/repositories/goal_repository.dart';
import 'package:body_intelligence_log/data/repositories/user_profile_repository.dart';
import 'package:body_intelligence_log/data/repositories/weight_repository.dart';
import 'package:body_intelligence_log/features/nutrition/domain/dietary_preferences.dart';
import 'package:body_intelligence_log/features/nutrition/repositories/dietary_preferences_repository.dart';
import 'package:body_intelligence_log/features/profile/premium_profile_page.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:body_intelligence_log/features/profile/providers/profile_auth_identity_provider.dart';
import 'package:body_intelligence_log/features/profile/services/profile_photo_service.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (heightText, weightText) in [
    ('١٧٥', '٧٢٫٥'),
    ('۱۷۵', '۷۲٫۵'),
    ('175', '72.5'),
  ]) {
    testWidgets(
      'localized profile numbers retain invalid drafts: $heightText',
      (tester) async {
        final owner = 'localized-profile-$heightText';
        final database = await _seedDatabase(localOwnerId: owner);
        addTearDown(database.close);
        await PreferencesRepository(
          database,
        ).setMany({'units': 'metric', 'units.height': 'Centimeters'});
        await _pumpProfile(
          tester,
          database,
          identity: ProfileAuthIdentity(ownerId: owner, email: null),
        );
        final heightRow = find.byKey(const Key('profile-height-row'));
        await tester.scrollUntilVisible(
          heightRow,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(heightRow);
        await tester.pumpAndSettle();
        final heightField = find.byKey(const Key('profile-height-editor'));
        await tester.enterText(heightField, '999');
        await tester.tap(find.byIcon(Icons.check_rounded));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(heightField).controller!.text, '999');
        expect(
          (await UserProfileRepository(database).getProfile())!.height,
          181,
        );
        await tester.enterText(heightField, heightText);
        await tester.tap(find.byIcon(Icons.check_rounded));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expect(
          (await UserProfileRepository(database).getProfile())!.height,
          175,
        );

        final weightField = await _openProfileWeightEditor(
          tester,
          'profile-current-weight-row',
        );
        await tester.enterText(weightField, 'invalid');
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(weightField).controller!.text,
          'invalid',
        );
        expect(
          (await UserProfileRepository(database).getProfile())!.currentWeight,
          93.4,
        );
        await tester.enterText(weightField, weightText);
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(
          (await UserProfileRepository(database).getProfile())!.currentWeight,
          72.5,
        );
        expect((await WeightRepository(database).getAll()).first.weight, 72.5);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }

  for (final language in ['en', 'ar']) {
    for (final unitCase in [0, 1, 2]) {
      final imperialWeight = unitCase != 0;
      testWidgets(
        'independent mixed profile units stay truthful [$language/$unitCase]',
        (tester) async {
          final database = await _seedDatabase();
          addTearDown(database.close);
          final preferences = PreferencesRepository(database);
          await preferences.setMany({
            'units': imperialWeight ? 'imperial' : 'metric',
            'units.weight': imperialWeight ? 'Pounds' : 'Kilograms',
            if (unitCase != 2)
              'units.height': imperialWeight ? 'Centimeters' : 'Feet/Inches',
          });
          await _pumpProfile(tester, database, locale: Locale(language));
          final row = find.byKey(const Key('profile-units-row'));
          await tester.scrollUntilVisible(
            row,
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: row,
              matching: find.text(imperialWeight ? 'lb · cm' : 'kg · ft/in'),
            ),
            findsOneWidget,
            reason: 'Selecting one dimension must not claim the other changed',
          );
          final heightRow = find.byKey(const Key('profile-height-row'));
          await tester.scrollUntilVisible(
            heightRow,
            -200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: heightRow,
              matching: find.text(imperialWeight ? '181 cm' : '5 ft, 11 in'),
            ),
            findsOneWidget,
          );
          await tester.tap(heightRow);
          await tester.pumpAndSettle();
          final segments = tester.widget<SegmentedButton<String>>(
            find.byType(SegmentedButton<String>),
          );
          expect(segments.selected, {imperialWeight ? 'metric' : 'imperial'});
          final field = tester.widget<TextField>(
            find.byKey(const Key('profile-height-editor')),
          );
          expect(field.decoration?.suffixText, imperialWeight ? 'cm' : 'in');
          expect(field.controller?.text, imperialWeight ? '181' : '71.3');
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          // The editor deliberately retires its controller after the sheet's
          // exit frame, then a500ms ownership grace period.
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pumpAndSettle();
          final profile = await UserProfileRepository(database).getProfile();
          expect(profile?.height, 181);
          expect(profile?.currentWeight, 93.4);
          expect(
            await preferences.get('units'),
            imperialWeight ? 'imperial' : 'metric',
          );
          expect(
            await preferences.get('units.height'),
            unitCase == 2
                ? isNull
                : imperialWeight
                ? 'Centimeters'
                : 'Feet/Inches',
          );
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
      );
    }
  }

  test(
    'profile edit recovers the owner-scoped database instead of retrying a stale stream',
    () {
      final page = File(
        'lib/features/profile/premium_profile_page.dart',
      ).readAsStringSync();
      final actions = File(
        'lib/features/profile/premium_profile_actions.dart',
      ).readAsStringSync();

      expect(page, contains('profileStorageFailure()'));
      expect(actions, contains('ref.invalidate(databaseProvider)'));
      expect(actions, contains('repo.localOwnerId != authIdentity.ownerId'));
      expect(
        actions,
        isNot(contains('Profile storage owner does not match auth owner.')),
      );
    },
  );

  testWidgets(
    'profile changes autosave profile goal and preferences together',
    (tester) async {
      final database = await _seedDatabase();
      await _pumpProfile(tester, database);

      await tester.tap(find.byKey(const Key('profile-display-name-row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Ava');
      await tester.tap(find.text('Apply'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byKey(const Key('profile-settings-save')), findsNothing);
      expect(await PreferencesRepository(database).get('displayName'), 'Ava');
      final goal = await (database.select(
        database.goals,
      )..limit(1)).getSingleOrNull();
      expect(goal?.type, 'lose');
      expect(goal?.targetWeight, 85);
      final profile = await UserProfileRepository(database).getProfile();
      expect(profile?.currentWeight, 93.4);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await database.close();
    },
  );

  testWidgets('failed profile transaction rolls back and exposes retry error', (
    tester,
  ) async {
    final database = await _seedDatabase();
    await _pumpProfile(
      tester,
      database,
      preferences: _FailingPreferencesRepository(database),
    );

    await tester.tap(find.byKey(const Key('profile-display-name-row')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Ava');
    await tester.tap(find.text('Apply'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(
      find.text('Your health profile could not be saved. Try again.'),
      findsWidgets,
    );
    expect(
      await (database.select(database.goals)..limit(1)).getSingleOrNull(),
      isNull,
    );
    expect(await PreferencesRepository(database).get('displayName'), isNull);
    expect(find.byKey(const Key('profile-settings-save')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await database.close();
  });

  testWidgets(
    'dietary summary row shows saved choice and opens profile origin',
    (tester) async {
      final database = await _seedDatabase();
      await DietaryPreferencesRepository(PreferencesRepository(database)).save(
        const DietaryPreferences(
          pattern: DietaryPattern.vegan,
          approach: 'high_protein',
        ),
      );
      final router = GoRouter(
        initialLocation: '/profile-settings',
        routes: [
          GoRoute(
            path: '/profile-settings',
            builder: (_, _) => const PremiumProfilePage(),
          ),
          GoRoute(
            path: '/plan',
            builder: (_, state) => Scaffold(
              body: Text(
                'plan-origin:${state.uri.queryParameters['origin']}',
                key: const Key('plan-origin-probe'),
              ),
            ),
          ),
        ],
      );
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(database)],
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

      final row = find.byKey(const Key('profile-dietary-system-row'));
      await tester.ensureVisible(row);
      expect(find.text('Dietary system'), findsOneWidget);
      expect(find.text('Vegan · High protein'), findsOneWidget);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('plan-origin-probe')), findsOneWidget);
      expect(find.text('plan-origin:profile'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      router.dispose();
      await database.close();
      await tester.binding.setSurfaceSize(null);
    },
  );

  testWidgets(
    'profile rows stay single line with full accessible values in phone and RTL large text',
    (tester) async {
      final database = await _seedDatabase(localOwnerId: 'profile-layout-test');
      addTearDown(database.close);

      void expectReadableRow(Key key, String expectedLabel) {
        final row = find.byKey(key);
        final textFinder = find.descendant(
          of: row,
          matching: find.byType(Text),
        );
        final texts = tester.widgetList<Text>(textFinder).toList();
        expect(
          texts.map((text) => text.data),
          contains(expectedLabel),
          reason: 'The row $key must expose its localized label',
        );
        final label = texts.singleWhere(
          (widget) => widget.data == expectedLabel,
        );
        final values = texts.where((widget) => widget.data != expectedLabel);

        expect(label.maxLines, 1);
        expect(label.overflow, TextOverflow.ellipsis);
        expect(label.softWrap, false);
        expect(
          values,
          isNotEmpty,
          reason: 'The row value must remain visible.',
        );
        for (final value in values) {
          expect(value.data?.trim(), isNotEmpty);
          expect(value.maxLines, 1);
          expect(value.overflow, TextOverflow.ellipsis);
          expect(value.softWrap, false);
          expect(value.semanticsLabel, value.data);
          expect(
            find.descendant(
              of: row,
              matching: find.byTooltip('$expectedLabel: ${value.data}'),
            ),
            findsOneWidget,
          );
        }
        expect(
          find.descendant(
            of: row,
            matching: find.byType(BilNativeSettingsIcon),
          ),
          findsOneWidget,
        );
      }

      const longIdentity = ProfileAuthIdentity(
        ownerId: 'profile-layout-test',
        email: 'a.long.profile.email.for.ellipsis@example.invalid',
      );
      await _pumpProfile(tester, database, identity: longIdentity);
      expectReadableRow(const Key('profile-display-name-row'), 'Display name');
      expectReadableRow(const Key('profile-email-row'), 'Email address');
      expect(find.text(longIdentity.email!), findsOneWidget);
      final englishDietary = find.byKey(
        const Key('profile-dietary-system-row'),
      );
      await tester.scrollUntilVisible(
        englishDietary,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expectReadableRow(
        const Key('profile-dietary-system-row'),
        'Dietary system',
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await _pumpProfile(
        tester,
        database,
        locale: const Locale('ar'),
        textScaler: const TextScaler.linear(1.6),
        surfaceSize: const Size(320, 844),
        identity: longIdentity,
      );
      final arabicDisplayName = find.byKey(
        const Key('profile-display-name-row'),
      );
      expect(
        Directionality.of(tester.element(arabicDisplayName)),
        TextDirection.rtl,
      );
      expectReadableRow(const Key('profile-display-name-row'), 'الاسم الظاهر');
      expectReadableRow(const Key('profile-email-row'), 'البريد الإلكتروني');
      final arabicDietary = find.byKey(const Key('profile-dietary-system-row'));
      await tester.scrollUntilVisible(
        arabicDietary,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expectReadableRow(
        const Key('profile-dietary-system-row'),
        'النظام الغذائي',
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'goal timeline reacts live to a changed goal and remains after save',
    (tester) async {
      final database = await _seedDatabase();
      await _pumpProfile(tester, database);

      final timeline = find.byKey(const Key('profile-health-goal-row'));
      await tester.scrollUntilVisible(
        timeline,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      String timelineValue() => tester
          .widgetList<Text>(
            find.descendant(of: timeline, matching: find.byType(Text)),
          )
          .last
          .data!;
      final before = timelineValue();
      await tester.tap(timeline);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('estimated-time-to-goal-field')),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final goalRow = find.byKey(const Key('profile-goal-weight-row'));
      await tester.ensureVisible(goalRow);
      await tester.tap(goalRow);
      await tester.pumpAndSettle();
      final editor = find.byType(TextField).last;
      await tester.enterText(editor, '92');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(timeline);
      final live = timelineValue();
      expect(live, isNot(before));
      expect(
        (await UserProfileRepository(database).getProfile())?.targetWeight,
        92,
      );
      expect(timelineValue(), live);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await database.close();
    },
  );

  for (final language in ['en', 'ar']) {
    for (final width in [320.0, 390.0]) {
      testWidgets(
        'saved birth date includes its year in $language at ${width.toInt()}px with large text',
        (tester) async {
          final owner = 'profile-dob-$language-${width.toInt()}';
          final database = await _seedDatabase(localOwnerId: owner);
          addTearDown(database.close);
          final preferences = PreferencesRepository(database);
          final birthDate = DateTime(1991, 10, 25);
          final storedBirthDate = birthDate.toIso8601String();
          await preferences.set('profileDateOfBirth', storedBirthDate);
          final semantics = tester.ensureSemantics();
          try {
            await _pumpProfile(
              tester,
              database,
              identity: ProfileAuthIdentity(ownerId: owner, email: null),
              locale: Locale(language),
              textScaler: const TextScaler.linear(1.6),
              surfaceSize: Size(width, 844),
            );
            final row = find.byKey(const Key('profile-date-of-birth-row'));
            await tester.scrollUntilVisible(
              row,
              240,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();

            final context = tester.element(row);
            final localizations = MaterialLocalizations.of(context);
            final localizedYear = localizations.formatYear(birthDate);
            final label = language == 'ar' ? 'تاريخ الميلاد' : 'Date of birth';
            final valueFinder = find.descendant(
              of: row,
              matching: find.byWidgetPredicate(
                (widget) => widget is Text && widget.data != label,
              ),
            );
            final value = tester.widget<Text>(valueFinder);
            expect(value.data, contains(localizedYear));
            expect(value.data, localizations.formatShortDate(birthDate));
            if (language == 'en') expect(value.data, 'Oct 25, 1991');
            expect(value.semanticsLabel, value.data);
            expect(
              tester.getSemantics(valueFinder).label,
              contains(localizedYear),
            );
            expect(
              find.descendant(
                of: row,
                matching: find.byTooltip('$label: ${value.data}'),
              ),
              findsOneWidget,
            );
            expect(
              Directionality.of(context),
              language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            );
            expect(tester.takeException(), isNull);
            expect(
              await preferences.get('profileDateOfBirth'),
              storedBirthDate,
            );
          } finally {
            semantics.dispose();
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
          }
        },
      );
    }
  }

  testWidgets('sex chooser is centered, arrow-free, and persists selection', (
    tester,
  ) async {
    final database = await _seedDatabase();
    await _pumpProfile(tester, database);

    final sexRow = find.byKey(const Key('profile-sex-row'));
    await tester.scrollUntilVisible(
      sexRow,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(sexRow);
    await tester.pumpAndSettle();

    final chooser = find.byType(BottomSheet);
    final options = find.descendant(
      of: chooser,
      matching: find.byType(ListTile),
    );
    expect(options, findsNWidgets(2));
    for (final tile in tester.widgetList<ListTile>(options)) {
      expect(tile.trailing, isNull);
      expect((tile.title as Text).textAlign, TextAlign.center);
    }

    await tester.tap(options.at(1));
    await tester.pumpAndSettle();
    expect(find.text('Female'), findsOneWidget);

    expect(
      (await UserProfileRepository(database).getProfile())?.gender,
      'female',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await database.close();
  });

  testWidgets('profile Add photo offers camera and the native photo library', (
    tester,
  ) async {
    final database = await _seedDatabase();
    final photoService = _TrackingProfilePhotoService(
      PreferencesRepository(database),
    );
    await _pumpProfile(tester, database, photoService: photoService);

    final photoRow = find.byKey(const Key('profile-photo-row'));
    await tester.ensureVisible(photoRow);
    expect(find.text('Add photo'), findsOneWidget);
    await tester.tap(photoRow);
    await tester.pumpAndSettle();

    expect(find.text('Take a photo'), findsOneWidget);
    expect(find.text('Choose from device'), findsOneWidget);
    expect(photoService.chooseAttempts, 0);
    await tester.tap(find.byKey(const Key('profile-photo-library-action')));
    await tester.pumpAndSettle();
    expect(photoService.chooseAttempts, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await database.close();
  });

  testWidgets('profile camera choice uses the in-app camera launcher', (
    tester,
  ) async {
    final database = await _seedDatabase();
    var cameraLaunchAttempts = 0;
    final photoService = _TrackingProfilePhotoService(
      PreferencesRepository(database),
    );
    await _pumpProfile(
      tester,
      database,
      photoService: photoService,
      cameraPolicy: const _GrantedProfileCameraPolicy(),
      cameraLauncher: (context, {required title, required captureLabel}) {
        cameraLaunchAttempts += 1;
        return Future.value(null);
      },
    );
    await tester.tap(find.byKey(const Key('profile-photo-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-photo-camera-action')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(cameraLaunchAttempts, 1);
    expect(photoService.chooseAttempts, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await database.close();
  });

  testWidgets('profile camera requests permission directly before capture', (
    tester,
  ) async {
    final database = await _seedDatabase();
    final cameraPolicy = _RequestingProfileCameraPolicy();
    var cameraLaunchAttempts = 0;
    await _pumpProfile(
      tester,
      database,
      cameraPolicy: cameraPolicy,
      cameraLauncher: (context, {required title, required captureLabel}) {
        cameraLaunchAttempts += 1;
        return Future.value(null);
      },
    );

    await tester.tap(find.byKey(const Key('profile-photo-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-photo-camera-action')));
    await tester.pumpAndSettle();

    // Apple review requires the system permission request to be the first
    // prompt at the point of use; the app must not insert a dismissible
    // pre-permission dialog.
    expect(find.text('Allow camera for this action?'), findsNothing);
    await tester.pumpAndSettle();
    expect(cameraPolicy.requestAttempts, 1);
    expect(cameraLaunchAttempts, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await database.close();
  });

  for (final language in ['en', 'ar']) {
    testWidgets('imperial health-goal weights display pounds in $language', (
      tester,
    ) async {
      final owner = 'profile-pounds-display-$language';
      final database = await _seedDatabase(
        localOwnerId: owner,
        currentWeight: 70,
        targetWeight: 70,
      );
      addTearDown(database.close);
      await PreferencesRepository(database).set('units', 'imperial');
      await _pumpProfile(
        tester,
        database,
        identity: ProfileAuthIdentity(ownerId: owner, email: null),
        locale: Locale(language),
      );
      for (final key in [
        'profile-current-weight-row',
        'profile-goal-weight-row',
      ]) {
        final row = find.byKey(Key(key));
        await tester.scrollUntilVisible(
          row,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.descendant(of: row, matching: find.text('154.3 lb')),
          findsOneWidget,
        );
      }
      expect(
        (await UserProfileRepository(database).getProfile())?.currentWeight,
        70,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('imperial health-goal edits persist kilograms in $language', (
      tester,
    ) async {
      final owner = 'profile-pounds-edit-$language';
      final database = await _seedDatabase(localOwnerId: owner);
      addTearDown(database.close);
      final profiles = UserProfileRepository(database);
      final profile = (await profiles.getProfile())!;
      await GoalRepository(
        database,
      ).save(profileUuid: profile.uuid, type: 'lose', targetWeight: 85);
      await PreferencesRepository(database).set('units', 'imperial');
      await _pumpProfile(
        tester,
        database,
        identity: ProfileAuthIdentity(ownerId: owner, email: null),
        locale: Locale(language),
      );
      var editor = await _openProfileWeightEditor(
        tester,
        'profile-current-weight-row',
      );
      expect(tester.widget<TextField>(editor).controller!.text, '205.9');
      expect(
        tester.widget<TextField>(editor).decoration!.labelText,
        contains('lb'),
      );
      await tester.enterText(
        editor,
        language == 'ar' ? '١٧٦٫٣٦٩٨٠٩٧٤٤' : '176.369809744',
      );
      await tester.tap(find.text(language == 'ar' ? 'اعتماد' : 'Apply'));
      await tester.pumpAndSettle();
      expect((await profiles.getProfile())!.currentWeight, closeTo(80, 1e-8));
      expect(
        (await WeightRepository(database).getAll()).first.weight,
        closeTo(80, 1e-8),
      );
      expect((await GoalRepository(database).getActive())!.type, 'lose');

      editor = await _openProfileWeightEditor(
        tester,
        'profile-goal-weight-row',
      );
      expect(tester.widget<TextField>(editor).controller!.text, '187.4');
      expect(
        tester.widget<TextField>(editor).decoration!.labelText,
        contains('lb'),
      );
      await tester.enterText(
        editor,
        language == 'ar' ? '١٦٥٫٣٤٦٦٩٦٦٣٥' : '165.346696635',
      );
      await tester.tap(find.text(language == 'ar' ? 'اعتماد' : 'Apply'));
      await tester.pumpAndSettle();
      expect((await profiles.getProfile())!.targetWeight, closeTo(75, 1e-8));
      final goal = (await GoalRepository(database).getActive())!;
      expect(goal.targetWeight, closeTo(75, 1e-8));
      expect(goal.type, 'lose');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets(
      'imperial health-goal unchanged cancel and bounds preserve kilograms in $language',
      (tester) async {
        final owner = 'profile-pounds-preserve-$language';
        final database = await _seedDatabase(
          localOwnerId: owner,
          currentWeight: 70.0123456,
          targetWeight: 68.7654321,
        );
        addTearDown(database.close);
        final profiles = UserProfileRepository(database);
        final before = (await profiles.getProfile())!.toJson();
        await PreferencesRepository(database).set('units', 'imperial');
        await _pumpProfile(
          tester,
          database,
          identity: ProfileAuthIdentity(ownerId: owner, email: null),
          locale: Locale(language),
        );
        for (final key in [
          'profile-current-weight-row',
          'profile-goal-weight-row',
        ]) {
          final editor = await _openProfileWeightEditor(tester, key);
          // The rounded display value is a no-op even after locale normalization.
          final original = tester.widget<TextField>(editor).controller!.text;
          await tester.enterText(editor, original.replaceAll('.', ','));
          await tester.tap(find.text(language == 'ar' ? 'اعتماد' : 'Apply'));
          await tester.pumpAndSettle();
          final cancelled = await _openProfileWeightEditor(tester, key);
          await tester.enterText(cancelled, '200');
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          for (final invalid in ['10', '1200', 'NaN', 'Infinity']) {
            final input = await _openProfileWeightEditor(tester, key);
            await tester.enterText(input, invalid);
            await tester.tap(find.text(language == 'ar' ? 'اعتماد' : 'Apply'));
            await tester.pumpAndSettle();
            expect(input, findsOneWidget);
            expect(tester.widget<TextField>(input).controller!.text, invalid);
            expect((await profiles.getProfile())!.toJson(), before);
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
          }
        }
        expect((await profiles.getProfile())!.toJson(), before);
        expect(await WeightRepository(database).getAll(), isEmpty);
        expect(await database.select(database.goals).get(), isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets(
    'health-goal metric editors retain canonical 20 to 500 kg bounds',
    (tester) async {
      final database = await _seedDatabase();
      addTearDown(database.close);
      final profiles = UserProfileRepository(database);
      await _pumpProfile(tester, database);
      for (final key in [
        'profile-current-weight-row',
        'profile-goal-weight-row',
      ]) {
        final before = (await profiles.getProfile())!.toJson();
        for (final invalid in ['19.9', '500.1', 'NaN', 'Infinity']) {
          final editor = await _openProfileWeightEditor(tester, key);
          expect(
            tester.widget<TextField>(editor).decoration!.labelText,
            contains('kg'),
          );
          await tester.enterText(editor, invalid);
          await tester.tap(find.text('Apply'));
          await tester.pumpAndSettle();
          expect(editor, findsOneWidget);
          expect(tester.widget<TextField>(editor).controller!.text, invalid);
          expect((await profiles.getProfile())!.toJson(), before);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        for (final valid in [20, 500]) {
          final editor = await _openProfileWeightEditor(tester, key);
          await tester.enterText(editor, '$valid');
          await tester.tap(find.text('Apply'));
          await tester.pumpAndSettle();
          final saved = (await profiles.getProfile())!;
          expect(
            key == 'profile-current-weight-row'
                ? saved.currentWeight
                : saved.targetWeight,
            valid,
          );
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'health-goal weight editor rejects an account switch before Apply',
    (tester) async {
      final database = await _seedDatabase(localOwnerId: 'profile-owner-a');
      addTearDown(database.close);
      final identities = StreamController<ProfileAuthIdentity>(sync: true);
      identities.add(
        const ProfileAuthIdentity(ownerId: 'profile-owner-a', email: null),
      );
      final before = (await UserProfileRepository(
        database,
      ).getProfile())!.toJson();
      await _pumpProfile(tester, database, identityStream: identities.stream);
      final editor = await _openProfileWeightEditor(
        tester,
        'profile-current-weight-row',
      );
      await tester.enterText(editor, '80');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PremiumProfilePage)),
      );
      // Keep the identity observed while Profile is covered by the modal.
      final identitySubscription = container.listen(
        profileAuthIdentityProvider,
        (_, _) {},
      );
      identities.add(
        const ProfileAuthIdentity(ownerId: 'profile-owner-b', email: null),
      );
      await tester.pump();
      await tester.pump();
      expect(
        container.read(profileAuthIdentityProvider).value?.ownerId,
        'profile-owner-b',
      );
      await tester.tap(find.text('Apply'));
      // Owner B intentionally has no database in this owner-A fixture, so its
      // loading indicator need not settle. Retire only the outgoing editor.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(BottomSheet), findsNothing);
      expect(
        (await UserProfileRepository(database).getProfile())!.toJson(),
        before,
      );
      expect(await WeightRepository(database).getAll(), isEmpty);
      expect(await database.select(database.goals).get(), isEmpty);
      expect(tester.takeException(), isNull);
      // Dispose the paused owner stream with its ProviderScope; awaiting its
      // done event here would block Flutter's fake async test zone.
      unawaited(identities.close());
      identitySubscription.close();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(identities.isClosed, isTrue);
    },
  );

  testWidgets(
    'health-goal weight edit writes the authoritative measurement and preserves direction',
    (tester) async {
      final database = await _seedDatabase();
      addTearDown(database.close);
      final profiles = UserProfileRepository(database);
      final profile = (await profiles.getProfile())!;
      await WeightRepository(
        database,
      ).addWeight(93.4, date: DateTime(2026, 8, 20));
      await GoalRepository(
        database,
      ).save(profileUuid: profile.uuid, type: 'lose', targetWeight: 85);
      await _pumpProfile(tester, database);

      final currentWeightRow = find.byKey(
        const Key('profile-current-weight-row'),
      );
      await tester.scrollUntilVisible(
        currentWeightRow,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(currentWeightRow);
      await tester.pumpAndSettle();
      final currentWeightAction = find.descendant(
        of: currentWeightRow,
        matching: find.byType(InkWell),
      );
      expect(currentWeightAction.hitTestable(), findsOneWidget);
      await tester.tap(currentWeightAction);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '84');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect((await profiles.getProfile())?.currentWeight, 84);
      expect((await WeightRepository(database).getAll()).first.weight, 84);
      expect(
        (await (database.select(database.goals)..limit(1)).getSingle()).type,
        'lose',
      );
      expect(find.text('Already at goal'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}

Future<Finder> _openProfileWeightEditor(WidgetTester tester, String key) async {
  final row = find.byKey(Key(key));
  await tester.scrollUntilVisible(
    row,
    240,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(row);
  await tester.tap(find.descendant(of: row, matching: find.byType(InkWell)));
  await tester.pumpAndSettle();
  return find.byType(TextField).last;
}

Future<AppDatabase> _seedDatabase({
  String? localOwnerId,
  double currentWeight = 93.4,
  double targetWeight = 85,
}) async {
  final database = AppDatabase.forTesting(
    NativeDatabase.memory(),
    localOwnerId: localOwnerId,
  );
  await UserProfileRepository(database).save(
    gender: 'male',
    age: 35,
    height: 181,
    currentWeight: currentWeight,
    targetWeight: targetWeight,
    activityLevel: 'light',
    exercises: true,
  );
  return database;
}

Future<void> _pumpProfile(
  WidgetTester tester,
  AppDatabase database, {
  PreferencesRepository? preferences,
  ProfilePhotoService? photoService,
  BilRuntimePermissionPolicy? cameraPolicy,
  ProfileCameraLauncher? cameraLauncher,
  ProfileAuthIdentity? identity,
  Stream<ProfileAuthIdentity>? identityStream,
  Locale locale = const Locale('en'),
  TextScaler textScaler = TextScaler.noScaling,
  Size surfaceSize = const Size(390, 844),
}) async {
  await tester.binding.setSurfaceSize(surfaceSize);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        if (identityStream != null)
          profileAuthIdentityProvider.overrideWith((ref) => identityStream)
        else if (identity != null)
          profileAuthIdentityProvider.overrideWith(
            (ref) => Stream.value(identity),
          ),
        if (preferences != null)
          preferencesRepositoryProvider.overrideWithValue(preferences),
        if (photoService != null)
          profilePhotoServiceProvider.overrideWithValue(photoService),
        if (cameraPolicy != null)
          profileRuntimePermissionPolicyProvider.overrideWithValue(
            cameraPolicy,
          ),
        if (cameraLauncher != null)
          profileCameraLauncherProvider.overrideWithValue(cameraLauncher),
      ],
      child: MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        home: const PremiumProfilePage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final class _GrantedProfileCameraPolicy extends BilRuntimePermissionPolicy {
  const _GrantedProfileCameraPolicy();

  @override
  Future<BilRuntimePermissionState> status(
    BilRuntimeCapability capability,
  ) async => BilRuntimePermissionState.granted;
}

final class _RequestingProfileCameraPolicy extends BilRuntimePermissionPolicy {
  int requestAttempts = 0;

  @override
  Future<BilRuntimePermissionState> status(
    BilRuntimeCapability capability,
  ) async => BilRuntimePermissionState.denied;

  @override
  Future<BilRuntimePermissionState> request(
    BilRuntimeCapability capability,
  ) async {
    requestAttempts += 1;
    return BilRuntimePermissionState.granted;
  }
}

final class _TrackingProfilePhotoService extends ProfilePhotoService {
  _TrackingProfilePhotoService(super.preferences);

  int chooseAttempts = 0;

  @override
  Future<ProfilePhotoSaveResult?> chooseAndSave({
    bool recoveredOnly = false,
    Future<bool> Function(Uint8List bytes)? confirmSelection,
  }) async {
    chooseAttempts += 1;
    return null;
  }
}

final class _FailingPreferencesRepository extends PreferencesRepository {
  _FailingPreferencesRepository(super.database);

  @override
  Future<void> setManyInCurrentTransaction(Map<String, String> values) {
    throw StateError('Injected preference failure');
  }
}
