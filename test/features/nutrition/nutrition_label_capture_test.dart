import 'dart:async';
import 'dart:typed_data';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/meal_vision_premium_review.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/nutrition_label_capture.dart';
import 'package:body_intelligence_log/features/nutrition/services/meal_vision_image_preprocessor.dart';
import 'package:body_intelligence_log/features/nutrition/services/nutrition_label_service.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'nutrition_label_service_test.dart'
    show syntheticLabelImage, labelResponse;

class _LocalPixels implements MealVisionImagePreprocessor {
  @override
  Future<MealVisionPreparedImage> prepare({
    required List<int> bytes,
    required String mimeType,
  }) async => MealVisionPreparedImage(
    bytes: Uint8List.fromList(bytes),
    mimeType: mimeType,
    sha256: sha256.convert(bytes).toString(),
    width: 8,
    height: 8,
    reencoded: true,
    orientationCorrected: false,
  );
}

class _CaptureFixture {
  final database = AppDatabase.forTesting(
    NativeDatabase.memory(),
    localOwnerId: 'synthetic-label-owner',
  );
  final visit = Object(), lifetime = MealVisionReviewLifetime();
  final events = <String>[], requests = <String?>[];
  bool current = true;
  int status = 200, id = 0;
  Completer<bool>? heldConsent;
  late final service = NutritionLabelService(
    preprocessor: _LocalPixels(),
    requestId: () => 'synthetic_capture_request_${++id}',
    recordConsent: () async {
      events.add('consent');
      return heldConsent == null ? true : heldConsent!.future;
    },
    protect: ({required action, required payload}) async {
      events.add('integrity');
      return {
        ...payload,
        '_integrity': {'grant_id': '00000000-0000-4000-8000-000000000001'},
      };
    },
    exchange: ({required capability, body, requestId, isCurrent}) async {
      expect(capability, isFalse);
      events.add('upload');
      requests.add(requestId);
      return (
        status: status,
        data: status == 409
            ? {'error': 'label_request_expired'}
            : labelResponse(requestId!, locale: 'en'),
      );
    },
  );

  Future<void> mount(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(database.close);
    await tester.runAsync(() => database.select(database.foods).get());
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const Key('open-label-capture-fixture'),
                child: const Text('Open label'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => guardMealVisionReview(
                      lifetime: lifetime,
                      child: NutritionLabelCapturePage(
                        service: service,
                        repository: FoodRepository(database),
                        visit: visit,
                        lifetime: lifetime,
                        isCurrent: () => current,
                        initialBarcode: '021130078622',
                        pickImage: (_) async => syntheticLabelImage(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('open-label-capture-fixture')));
  }
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.pumpAndSettle();
  expect(finder, findsOneWidget);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'declining localized label consent keeps selected photo and stays local',
    (tester) async {
      final f = _CaptureFixture();
      await f.mount(tester, locale: const Locale('ar'));
      await tap(tester, find.byKey(const Key('label-choose-photo')));
      await tap(tester, find.byKey(const Key('label-read-photo')));
      expect(find.textContaining('55 يومًا'), findsOneWidget);
      expect(find.textContaining('15 دقيقة'), findsOneWidget);
      await tap(tester, find.byKey(const Key('label-upload-decline')));
      expect(f.events, isEmpty);
      expect(find.byType(Image), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('label-read-photo')))
            .onPressed,
        isNotNull,
      );
      await tap(tester, find.byKey(const Key('label-enter-manually')));
      expect(
        find.byKey(const Key('custom-product-label-basis')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('printed-label-review-confirmation')),
        findsNothing,
      );
      expect(f.events, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'explicit consent precedes protected upload and in-place editable review',
    (tester) async {
      final f = _CaptureFixture();
      await f.mount(tester);
      await tap(tester, find.byKey(const Key('label-choose-photo')));
      await tap(tester, find.byKey(const Key('label-read-photo')));
      expect(find.textContaining('55 days'), findsOneWidget);
      expect(f.events, isEmpty);
      await tap(tester, find.byKey(const Key('label-upload-allow')));
      expect(f.events, ['consent', 'integrity', 'upload']);
      final barcode = tester.widget<TextFormField>(
        find.byKey(const ValueKey('printed-label-value-2')),
      );
      expect(barcode.controller!.text, '021130078622');
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const ValueKey('printed-label-value-2')),
                matching: find.byType(TextField),
              ),
            )
            .readOnly,
        isTrue,
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('printed-label-value-5')),
            )
            .controller!
            .text,
        '418.4',
      );
      expect(
        find.byKey(const Key('printed-label-review-confirmation')),
        findsOneWidget,
      );
      expect(
        (await tester.runAsync(
          () => f.database.select(f.database.foods).get(),
        ))!,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'retired owner during consent commit sends no photo and closes owned routes',
    (tester) async {
      final f = _CaptureFixture()..heldConsent = Completer<bool>();
      await f.mount(tester);
      await tap(tester, find.byKey(const Key('label-choose-photo')));
      await tap(tester, find.byKey(const Key('label-read-photo')));
      await tester.tap(find.byKey(const Key('label-upload-allow')));
      await tester.pump();
      expect(f.events, ['consent']);
      f.current = false;
      f.lifetime.retire();
      f.heldConsent!.complete(true);
      await tester.pumpAndSettle();
      expect(f.events, ['consent']);
      expect(
        find.byKey(const Key('open-label-capture-fixture')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'terminal request offers explicit fresh request and new consent',
    (tester) async {
      final f = _CaptureFixture()..status = 409;
      await f.mount(tester);
      await tap(tester, find.byKey(const Key('label-choose-photo')));
      await tap(tester, find.byKey(const Key('label-read-photo')));
      await tap(tester, find.byKey(const Key('label-upload-allow')));
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('label-read-photo')))
            .onPressed,
        isNull,
      );
      await tap(tester, find.byKey(const Key('label-restart-read')));
      f.status = 200;
      await tap(tester, find.byKey(const Key('label-read-photo')));
      expect(find.byKey(const Key('label-upload-allow')), findsOneWidget);
      await tap(tester, find.byKey(const Key('label-upload-allow')));
      expect(f.requests.length, 2);
      expect(f.requests[0], isNot(f.requests[1]));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
