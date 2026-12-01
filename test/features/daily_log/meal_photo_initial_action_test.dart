import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/meal_image_guide_launcher.dart';
import 'package:body_intelligence_log/features/nutrition/providers/meal_vision_usage_provider.dart';
import 'package:body_intelligence_log/features/nutrition/services/meal_vision_usage_contract.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../visual_closure/closure_surface_capture.dart';
import '../../visual_closure/visual_evidence_font.dart';

String _librarySource(String path) {
  final library = File(path);
  final entrypoint = library.readAsStringSync();
  final parts = RegExp(r"part '([^']+)';")
      .allMatches(entrypoint)
      .map((match) => File('${library.parent.path}/${match.group(1)!}'));
  return <String>[
    entrypoint,
    for (final part in parts) part.readAsStringSync(),
  ].join('\n');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadVisualEvidenceFont);

  for (final (language, scale, size, hasCredit) in [
    ('en', 1.0, const Size(390, 844), false),
    ('ar', 1.0, const Size(390, 844), true),
    ('ar', 2.0, const Size(320, 568), false),
    ('en', 2.0, const Size(320, 568), false),
  ]) {
    final arabic = language == 'ar';
    testWidgets(
      'meal guide verifies final capture $language ${scale}x credits=$hasCredit',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        bool? result;
        const capture = Key('meal-guide-frame');
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              mealVisionUsageProvider.overrideWithValue(
                AsyncData(
                  hasCredit
                      ? const MealVisionUsageSnapshot.available(
                          MealVisionUsage(
                            limit: 20,
                            used: 8,
                            reserved: 0,
                            remaining: 12,
                          ),
                        )
                      : const MealVisionUsageSnapshot.unavailable(),
                ),
              ),
            ],
            child: MaterialApp(
              locale: Locale(language),
              debugShowCheckedModeBanner: false,
              theme: visualEvidenceTheme(
                BilFlagshipTheme.light(isArabic: arabic),
                fontFamily: arabic ? 'NotoArabicEvidence' : 'RobotoEvidence',
              ),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: RepaintBoundary(key: capture, child: child!),
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async =>
                        result = await openMealImageGuide(context),
                    child: const Text('Meal photo action'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        await tester.tap(find.text('Meal photo action'));
        await tester.pumpAndSettle();
        final title = find.text(arabic ? 'مسح الوجبة' : 'Meal Scan');
        Finder stepLabel(int step) => find.text(
          arabic ? 'الخطوة ${'٠١٢٣٤'[step]} من ٤' : 'STEP $step OF 4',
        );
        expect(title, findsOneWidget);
        expect(stepLabel(1), findsOneWidget);
        expect(find.byKey(const Key('meal-vision-usage')), findsOneWidget);
        final next = find.byKey(const Key('meal-image-guide-next'));

        Future<void> checkCompactStep(int step, String imageEvidence) async {
          final preview = find.byKey(
            ValueKey('meal-image-guide-preview-$step'),
          );
          final description = find.byKey(
            ValueKey('meal-image-guide-description-$step'),
          );
          final content = find.byKey(
            ValueKey('meal-image-guide-content-$step'),
          );
          final scrollbar = find.byKey(
            ValueKey('meal-image-guide-scrollbar-$step'),
          );
          final controller = tester
              .widget<SingleChildScrollView>(content)
              .controller!;
          expect(
            tester.widget<RawScrollbar>(scrollbar).thumbVisibility,
            isTrue,
          );
          expect(controller.offset, 0);
          final clip = tester.getRect(content);
          final previewBounds = tester.getRect(preview);
          expect(previewBounds.height, greaterThan(100));
          expect(clip.intersect(previewBounds).size, previewBounds.size);
          expect(next.hitTestable(), findsOneWidget);
          final nextBounds = tester.getRect(next);

          final body = tester.widget<Text>(description);
          expect(body.maxLines, isNull);
          final expectedText = switch ((arabic, step)) {
            (true, 1) =>
              'أبقِ الطبق كاملًا داخل الإطار واستخدم إضاءة واضحة ومتوازنة.',
            (true, _) =>
              'تحقق من الحصص ومصادر المعلومات الغذائية قبل حفظ أي شيء.',
            (false, 1) =>
              'Keep the full plate in frame and use clear, even light.',
            (false, _) =>
              'Check portions and nutrition sources before anything is saved.',
          };
          expect(body.data, expectedText);
          await tester.drag(content, const Offset(0, -220));
          await tester.pumpAndSettle();
          expect(controller.offset, greaterThan(0));
          final descriptionBounds = tester.getRect(description);
          expect(
            clip.intersect(descriptionBounds).size,
            descriptionBounds.size,
          );
          expect(tester.getRect(next), nextBounds);
          await captureClosureSurface(
            tester,
            find.byKey(capture),
            imageEvidence,
          );

          if (step == 4) {
            controller.jumpTo(controller.position.maxScrollExtent);
            await tester.pumpAndSettle();
            final reason = find.text(
              arabic
                  ? 'تعذر التحقق من رصيد التحليل الآن.'
                  : 'Analysis allowance is unavailable right now.',
            );
            final bounds = tester.getRect(reason);
            expect(clip.intersect(bounds).size, bounds.size);
            expect(tester.getRect(next), nextBounds);
            expect(tester.widget<FilledButton>(next).onPressed, isNull);
            await captureClosureSurface(
              tester,
              find.byKey(capture),
              'meal-guide-review-status-$language-$scale',
            );
          }

          controller.jumpTo(0);
          await tester.pumpAndSettle();
        }

        await settleVisualAssetImages(tester);
        if (scale == 2) {
          await checkCompactStep(1, 'meal-guide-start-scroll-$language-$scale');
        }
        await captureClosureSurface(
          tester,
          find.byKey(capture),
          'meal-guide-start-$language-$scale',
        );
        for (var step = 2; step <= 4; step++) {
          expect(tester.widget<FilledButton>(next).onPressed, isNotNull);
          await tester.tap(next);
          await tester.pumpAndSettle();
          expect(stepLabel(step), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        expect(
          find.text(arabic ? 'اختر صورة للوجبة' : 'Choose a meal photo'),
          findsOneWidget,
        );
        expect(
          tester.widget<FilledButton>(next).onPressed,
          hasCredit ? isNotNull : isNull,
        );
        expect(result, isNull);
        if (scale == 2) {
          await checkCompactStep(
            4,
            'meal-guide-review-scroll-$language-$scale',
          );
        }
        await captureClosureSurface(
          tester,
          find.byKey(capture),
          'meal-guide-review-$language-$scale',
        );

        await tester.tap(
          hasCredit ? next : find.text(arabic ? 'ليس الآن' : 'Not now'),
        );
        await tester.pumpAndSettle();
        expect(result, hasCredit);
        expect(title, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test(
    'Daily Log photo action verifies shared AI tokens then offers camera or gallery',
    () {
      final page = _librarySource('lib/features/daily_log/daily_log_page.dart');
      final captureActions = File(
        'lib/features/daily_log/daily_log_capture_actions.dart',
      ).readAsStringSync();
      final accessOffer = File(
        'lib/features/commerce/presentation/optional_access_offer.dart',
      ).readAsStringSync();
      expect(page, contains("case 'photo':"));
      expect(
        page,
        contains(
          'await _analyzeMealImage(directCamera: widget.directPhotoCapture);',
        ),
      );
      expect(captureActions, contains('aiBoostVisionAccessProvider.future'));
      expect(captureActions, contains('hasVisionTokens'));
      expect(
        captureActions,
        contains('await explainVisionAccess(context, ref);'),
      );
      expect(accessOffer, contains("focus: 'boost'"));
      expect(
        accessOffer,
        contains("push('/plans?focus=\${Uri.encodeQueryComponent(focus)}')"),
      );
      expect(captureActions, contains('showBilModalBottomSheet<ImageSource>'));
      expect(captureActions, contains('ImageSource.camera'));
      expect(captureActions, contains('ImageSource.gallery'));
      expect(captureActions, contains('source: imageSource'));
      expect(captureActions, isNot(contains('openMealImageGuide(context)')));
      expect(captureActions, isNot(contains("context.push('/ai-coach')")));
    },
  );
}
