import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/barcode_food_review_dialog.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../visual_closure/visual_evidence_font.dart';
import '../../visual_closure/closure_surface_capture.dart';

void main() {
  setUpAll(loadVisualEvidenceFont);
  for (final locale in ['ar', 'en']) {
    testWidgets(
      'barcode review $locale 320 keyboard 2x preserves explicit selection source and serving',
      (tester) async {
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1;
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        addTearDown(tester.view.reset);
        final first = _food();
        final second = first.copyWith(
          id: 2,
          name: locale == 'ar'
              ? 'طعام اختبار ذو اسم عربي طويل جدًا للمراجعة والاختيار'
              : 'A long TEST product name for explicit review',
          source: 'TEST label source',
          servingSize: 45,
          servingUnit: 'ml',
        );
        Food? accepted;
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(locale),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            theme: ThemeData(
              brightness: Brightness.dark,
              fontFamily: locale == 'ar'
                  ? 'NotoArabicEvidence'
                  : 'RobotoEvidence',
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    accepted = await showBarcodeFoodReviewDialog(
                      context,
                      barcode: '4006381333931',
                      candidates: [first, second],
                      ingredients: 'TEST ingredients only',
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(accepted, isNull);
        final choice = find.descendant(
          of: find.widgetWithText(RadioListTile<int>, second.name),
          matching: find.byType(Radio<int>),
        );
        await tester.ensureVisible(choice);
        await tester.tap(choice);
        await tester.pumpAndSettle();
        final use = find.byKey(const Key('barcode-food-review-confirm'));
        await tester.ensureVisible(use);
        await tester.pumpAndSettle();
        await captureClosureSurface(
          tester,
          find.bySubtype<AlertDialog>(),
          'barcode-review-$locale-320-keyboard-2x',
        );
        await tester.tap(use);
        await tester.pumpAndSettle();
        expect(accepted?.id, 2);
        expect(accepted?.source, 'TEST label source');
        expect(accepted?.servingSize, 45);
        expect(accepted?.servingUnit, 'ml');
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (locale, expected) in const [
    ('en', 'Showing results available on this device.'),
    ('ar', 'تظهر النتائج المتاحة على هذا الجهاز.'),
  ]) {
    testWidgets(
      'QA 79 diary review shows cached result with provider in $locale',
      (tester) async {
        final food = _food().copyWith(
          source: 'Open Food Facts',
          servingSize: 45,
          servingUnit: 'g',
        );
        Food? selected;
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(locale),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  key: const Key('open-cached-barcode-review'),
                  onPressed: () async {
                    selected = await showDiaryBarcodeLookupReview(
                      context,
                      outcome: FoodRuntimeBarcodeResult(
                        status: FoodRuntimeBarcodeStatus.found,
                        foods: [food],
                        source: FoodRuntimeSearchSource.localOnly,
                        normalizedBarcode: food.barcode!,
                      ),
                      isCurrent: () => true,
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('open-cached-barcode-review')));
        await tester.pumpAndSettle();
        expect(find.text(expected), findsOneWidget);
        expect(find.textContaining(food.barcode!), findsOneWidget);
        expect(find.textContaining('Open Food Facts'), findsOneWidget);
        expect(find.textContaining('45 g'), findsOneWidget);
        expect(selected, isNull);
        await tester.tap(find.byKey(const Key('barcode-food-review-confirm')));
        await tester.pumpAndSettle();
        expect(selected, same(food));
      },
    );
  }

  test('barcode review copy covers every production locale exactly', () {
    expect(barcodeReviewTags, BilLocalePolicy.productionTags);
  });

  for (final tag in BilLocalePolicy.productionTags) {
    testWidgets(
      'barcode review renders ingredients and evidenced nutrition in $tag',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(430, 932));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final food = _food();
        Food? selected;
        final locale = BilLocalePolicy.localeFromTag(tag);
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  key: const Key('open-barcode-review'),
                  onPressed: () async {
                    selected = await showBarcodeFoodReviewDialog(
                      context,
                      barcode: '4006381333931',
                      candidates: <Food>[food],
                      ingredients: 'Oats, milk',
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('open-barcode-review')));
        await tester.pumpAndSettle();

        final title = tester.widget<Text>(
          find.byKey(const Key('barcode-food-review-title')),
        );
        expect(title.data, isNotEmpty, reason: tag);
        expect(
          find.byKey(const Key('barcode-food-review-ingredients')),
          findsOneWidget,
          reason: tag,
        );
        for (final amount in const <String>[
          '123 kcal',
          '12 g',
          '34 g',
          '5 g',
          '6 g',
          '7 g',
          '89 mg',
        ]) {
          expect(
            find.textContaining(amount),
            findsOneWidget,
            reason: '$tag $amount',
          );
        }

        await tester.tap(find.byKey(const Key('barcode-food-review-confirm')));
        await tester.pumpAndSettle();
        expect(selected, same(food), reason: tag);
      },
    );
  }
}

Food _food() {
  final now = DateTime(2026, 9, 5);
  return Food(
    id: 1,
    uuid: 'barcode-review-food',
    name: 'Whole grain cereal',
    arabicName: null,
    category: 'Breakfast',
    keywords: 'oats,milk',
    barcode: '4006381333931',
    servingSize: 100,
    servingUnit: 'g',
    calories: 123,
    protein: 12,
    carbs: 34,
    fats: 5,
    fiber: 6,
    sugar: 7,
    potassium: 0,
    sodium: 89,
    calcium: 0,
    iron: 0,
    magnesium: 0,
    phosphorus: 0,
    vitaminC: 0,
    nutrientEvidenceMask: NutrientEvidenceMask.fromValues(
      calories: 123,
      protein: 12,
      carbohydrates: 34,
      fat: 5,
      fiber: 6,
      sugar: 7,
      sodium: 89,
    ),
    verified: true,
    isCustom: false,
    source: 'Open Food Facts',
    createdAt: now,
    updatedAt: now,
    revision: 1,
    syncStatus: 'local',
  );
}
