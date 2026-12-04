import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/app/services/local_data_lifecycle_service.dart';
import 'package:body_intelligence_log/app/services/recoverable_image_picker.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/repositories/weight_repository.dart';
import 'package:body_intelligence_log/features/weight/presentation/progress_photos_page.dart';
import 'package:body_intelligence_log/features/weight/presentation/progress_photos_copy.dart';
import 'package:body_intelligence_log/features/weight/services/progress_photo_store.dart';
import 'package:body_intelligence_log/shared/media/private_image_pixels.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:path/path.dart' as path;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory sandbox;
  late Directory protected;
  late File original;
  late ProgressPhotoStore ownerA;
  late ProgressPhotoStore ownerB;
  final oldDate = DateTime(2008, 2, 12);
  final laterDate = DateTime(2020, 5, 17);

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('bil-progress-photo-test-');
    protected = await Directory(path.join(sandbox.path, 'protected')).create();
    original = File(path.join(sandbox.path, 'user-library-original.jpg'));
    final source = image.Image(width: 8, height: 6);
    source.exif.imageIfd.imageDescription = 'private fixture metadata';
    await original.writeAsBytes(image.encodeJpg(source));
    ownerA = ProgressPhotoStore(
      ownerScope: 'account:owner-A',
      protectedDirectory: () async => protected,
    );
    ownerB = ProgressPhotoStore(
      ownerScope: 'account:owner-B',
      protectedDirectory: () async => protected,
    );
  });
  tearDown(() async => sandbox.delete(recursive: true));
  bool current() => true;

  test(
    'private derivative and missing restored file never expose another owner or original',
    () async {
      final originalBytes = await original.readAsBytes();
      expect(imageBytesAreMetadataFree(originalBytes), isFalse);
      final draft = await ownerA.prepare(
        XFile(original.path),
        isCurrent: current,
      );
      expect(imageBytesAreMetadataFree(draft.bytes), isTrue);
      final saved = await ownerA.add(draft, date: oldDate, isCurrent: current);
      expect(saved.date, oldDate);
      expect(await ownerA.read(saved.id, isCurrent: current), draft.bytes);
      expect(await ownerB.list(isCurrent: current), isEmpty);
      expect(await ownerB.read(saved.id, isCurrent: current), isNull);
      await ownerB.delete(saved.id, isCurrent: current);
      expect(await ownerA.read(saved.id, isCurrent: current), draft.bytes);
      final removable = await ownerA.add(
        draft,
        date: laterDate,
        isCurrent: current,
      );
      final previewInFlight = ownerA.read(removable.id, isCurrent: current);
      final removeAfterPreview = ownerA.delete(
        removable.id,
        isCurrent: current,
      );
      expect(await previewInFlight, draft.bytes);
      await removeAfterPreview;
      expect(await ownerA.read(removable.id, isCurrent: current), isNull);
      expect((await ownerA.list(isCurrent: current)).single.id, saved.id);
      final metadata =
          await protected
                  .list(recursive: true)
                  .firstWhere(
                    (entity) => path.basename(entity.path) == 'entry.json',
                  )
              as File;
      expect(await metadata.readAsString(), '{"date":"2008-02-12"}');
      expect(await original.readAsBytes(), originalBytes);

      final copy = File(path.join(metadata.parent.path, 'photo.jpg'));
      await copy.writeAsBytes(originalBytes);
      expect(await ownerA.read(saved.id, isCurrent: current), isNull);
      await copy.delete();
      final missing = (await ownerA.list(isCurrent: current)).single;
      expect(missing.date, oldDate);
      expect(missing.available, isFalse);
      expect(await ownerA.read(missing.id, isCurrent: current), isNull);
      await ownerA.delete(missing.id, isCurrent: current);
      expect(await ownerA.list(isCurrent: current), isEmpty);
      expect(await metadata.exists(), isFalse);
      expect(await original.exists(), isTrue);
    },
  );

  test(
    'owner changes, path input and damaged selected images fail closed',
    () async {
      final draft = await ownerA.prepare(
        XFile(original.path),
        isCurrent: current,
      );
      await expectLater(
        ownerA.add(draft, date: oldDate, isCurrent: () => false),
        throwsStateError,
      );
      await expectLater(
        ownerA.delete('../user-library-original.jpg', isCurrent: current),
        throwsFormatException,
      );
      await expectLater(
        ownerA.prepare(
          XFile.fromData(Uint8List.fromList([1, 2, 3])),
          isCurrent: current,
        ),
        throwsFormatException,
      );
      expect(await ownerA.list(isCurrent: current), isEmpty);
      expect(await original.exists(), isTrue);
      expect(
        BilImagePickerResumePolicy.locationFor(
          BilImagePickerPurpose.progressPhoto,
          hasMealPhotoEntitlement: true,
        ),
        isNull,
      );
    },
  );

  test(
    'legacy path stays local and absent from default JSON and CSV exports',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final weights = WeightRepository(db);
      await weights.addWeight(
        72,
        date: oldDate,
        progressPhotoPath: original.path,
      );
      final exported = LocalDataLifecycleService(db);
      final data =
          jsonDecode(await exported.exportJson(displayUnits: 'metric')) as Map;
      expect((data['weights'] as List).single['weight'], 72);
      expect(
        (data['weights'] as List).single.containsKey('progressPhotoPath'),
        isFalse,
      );
      expect(
        (await exported.exportCsvFiles())['BIL-progress.csv'],
        isNot(contains(original.path)),
      );
      expect(
        (await weights.getForDay(oldDate))?.progressPhotoPath,
        original.path,
      );
    },
  );

  testWidgets('app locale chooses 25 exact private album titles', (
    tester,
  ) async {
    final variants = <String>{};
    for (final tag in BilLocalePolicy.productionTags) {
      await tester.pumpWidget(
        MaterialApp(
          locale: BilLocalePolicy.localeFromTag(tag),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => Text(
              progressPhotosTitle(context),
              key: const Key('localized-photo-title'),
            ),
          ),
        ),
      );
      await tester.pump();
      final title = tester
          .widget<Text>(find.byKey(const Key('localized-photo-title')))
          .data!;
      expect(title, isNotEmpty, reason: tag);
      expect(title == 'Private progress photos', tag == 'en', reason: tag);
      variants.add(title);
    }
    expect(variants, hasLength(25));
  });

  testWidgets(
    'private compare, cancelled share, deliberate share and deletion preserve weights',
    (tester) async {
      final db = AppDatabase.forTesting(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      final weights = WeightRepository(db);
      final shares = <List<ProgressPhotoShareFile>>[];
      var denyPicker = true;
      final seeded = await _completeWhilePumping(
        tester,
        'seed the album',
        () async {
          await weights.addWeight(
            72,
            date: oldDate,
            progressPhotoPath: original.path,
          );
          await weights.addWeight(73, date: laterDate);
          final today = DateTime.now();
          await weights.addWeight(74, date: today);
          final draft = await ownerA.prepare(
            XFile(original.path),
            isCurrent: current,
          );
          final first = await ownerA.add(
            draft,
            date: oldDate,
            weightEntryUuid: (await weights.getForDay(oldDate))!.uuid,
            isCurrent: current,
          );
          final second = await ownerA.add(
            draft,
            date: laterDate,
            isCurrent: current,
          );
          return (
            first,
            second,
            await weights.getAll(),
            (await weights.getForDay(today))!.uuid,
          );
        },
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await _completeWhilePumping(tester, 'drain the album queues', () async {
          await ownerA.list(isCurrent: current);
          await ownerB.list(isCurrent: current);
          await db.close();
        });
      });
      Future<void> mount(ProgressPhotoStore store) => tester.pumpWidget(
        ProviderScope(
          overrides: [
            progressPhotoStoreProvider.overrideWithValue(store),
            databaseProvider.overrideWithValue(db),
            progressPhotoPickerProvider.overrideWithValue(() async {
              if (denyPicker) {
                throw PlatformException(code: 'photo_access_denied');
              }
              return XFile(original.path);
            }),
            progressPhotoShareProvider.overrideWithValue((files, origin) async {
              shares.add(files);
            }),
          ],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProgressPhotosPage(),
          ),
        ),
      );

      await mount(ownerA);
      final first = find.byKey(
        ValueKey('progress-photo-select-${seeded.$1.id}'),
      );
      final second = find.byKey(
        ValueKey('progress-photo-select-${seeded.$2.id}'),
      );
      await _waitFor(tester, first);
      await tester.tap(find.byKey(const Key('progress-photo-add')));
      await _waitFor(
        tester,
        find.text('The photo could not be opened or saved. Try again.'),
      );
      expect(find.byKey(const Key('progress-photo-draft')), findsNothing);
      await tester.tap(first);
      await tester.tap(second);
      await tester.pump();
      await tester.tap(find.byKey(const Key('progress-photo-compare')));
      await _waitFor(
        tester,
        find.byKey(const Key('progress-photo-comparison')),
      );
      expect(find.text('Earlier photo'), findsOneWidget);
      expect(find.text('Later photo'), findsOneWidget);
      expect(find.text('72.0 kg'), findsOneWidget);

      final share = find.byKey(const Key('progress-photo-share-comparison'));
      expect(share.hitTestable(), findsOneWidget);
      final confirmShare = find.byKey(
        const ValueKey('progress-photo-confirm-Share'),
      );
      await tester.tap(share);
      await _waitFor(tester, confirmShare);
      await tester.pump(const Duration(milliseconds: 400));
      expect(shares, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(shares, isEmpty);
      await tester.tap(share);
      await _waitFor(tester, confirmShare);
      await tester.pump(const Duration(milliseconds: 400));
      final exportDate = find.byKey(const Key('progress-photo-export-date'));
      final exportWeight = find.byKey(
        const Key('progress-photo-export-weight'),
      );
      expect(tester.widget<CheckboxListTile>(exportDate).value, isFalse);
      expect(tester.widget<CheckboxListTile>(exportWeight).value, isFalse);
      await tester.tap(exportDate);
      await tester.pump();
      expect(tester.widget<CheckboxListTile>(exportDate).value, isTrue);
      await tester.tap(confirmShare);
      await _waitUntil(
        tester,
        () => shares.isNotEmpty,
        reason: 'share one sanitized comparison card',
      );
      expect(shares.single.map((file) => file.filename), [
        'BIL-progress-comparison.png',
      ]);
      for (final file in shares.single) {
        expect(
          imageBytesAreMetadataFree(await file.copy.readAsBytes()),
          isTrue,
        );
      }
      await tester.tap(
        find.byKey(const Key('progress-photo-close-comparison')),
      );
      await _waitFor(tester, first);
      final remove = find.byKey(
        ValueKey('progress-photo-delete-${seeded.$1.id}'),
      );
      await tester.ensureVisible(remove);
      final confirmDelete = find.byKey(
        const ValueKey('progress-photo-confirm-Delete'),
      );
      await tester.tap(remove);
      await _waitFor(tester, confirmDelete);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        await _completeWhilePumping(
          tester,
          'check the original before deletion',
          original.exists,
        ),
        isTrue,
      );
      expect(confirmDelete.hitTestable(), findsOneWidget);
      await tester.tap(confirmDelete);
      final deleteDialog = find.text('Delete the private copy?');
      final error = find.text(
        'The photo could not be opened or saved. Try again.',
      );
      await _waitUntil(
        tester,
        () =>
            (first.evaluate().isEmpty && deleteDialog.evaluate().isEmpty) ||
            error.evaluate().isNotEmpty,
        reason:
            'same-owner managed deletion should complete while the album is open',
      );
      expect(error, findsNothing);
      expect(first, findsNothing);
      expect(
        await _completeWhilePumping(
          tester,
          'read the deleted copy',
          () => ownerA.read(seeded.$1.id, isCurrent: current),
        ),
        isNull,
      );
      expect(
        await _completeWhilePumping(
          tester,
          'verify the weights after deletion',
          weights.getAll,
        ),
        seeded.$3,
      );
      expect(
        await _completeWhilePumping(
          tester,
          'check the surviving original',
          original.exists,
        ),
        isTrue,
      );

      denyPicker = false;
      await tester.tap(find.byKey(const Key('progress-photo-add')));
      await _waitFor(tester, find.byKey(const Key('progress-photo-draft')));
      final link = find.byKey(const Key('progress-photo-link-weight'));
      expect(tester.widget<CheckboxListTile>(link).value, isFalse);
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pump();
      final save = find.byKey(const Key('progress-photo-save-draft'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await _waitUntil(
        tester,
        () => find.byKey(const Key('progress-photo-draft')).evaluate().isEmpty,
        reason: 'save the new private copy',
      );
      final album = await _completeWhilePumping(
        tester,
        'reload the saved album',
        () => ownerA.list(isCurrent: current),
      );
      expect(album, hasLength(2));
      expect(album.first.weightEntryUuid, seeded.$4);
      expect(
        await _completeWhilePumping(
          tester,
          'verify the weights after adding a photo',
          weights.getAll,
        ),
        seeded.$3,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await mount(ownerB);
      await _waitFor(
        tester,
        find.text('Add a photo to start your private album.'),
      );
      expect(second, findsNothing);
      expect(tester.takeException(), isNull);
    },
    timeout: Timeout(Duration(seconds: 40)),
  );
}

Future<void> _waitFor(WidgetTester tester, Finder finder) => _waitUntil(
  tester,
  () => finder.evaluate().isNotEmpty,
  reason: 'show $finder',
);

Future<T> _completeWhilePumping<T>(
  WidgetTester tester,
  String stage,
  Future<T> Function() operation,
) async {
  // Mounted previews enqueue file work in the widget test's fake-async zone.
  // The frames and real I/O must both advance before a queued result can finish.
  late T result;
  (Object, StackTrace)? failure;
  var complete = false;
  unawaited(
    Future<T>.sync(operation).then<void>(
      (value) {
        result = value;
        complete = true;
      },
      onError: (Object error, StackTrace stackTrace) {
        failure = (error, stackTrace);
        complete = true;
      },
    ),
  );
  await _waitUntil(tester, () => complete, reason: stage);
  if (failure case final error?) Error.throwWithStackTrace(error.$1, error.$2);
  return result;
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() condition, {
  String? reason,
}) async {
  for (var i = 0; i < 250 && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(condition(), isTrue, reason: reason);
}
