import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/food_basis_evidence.dart';
import 'package:body_intelligence_log/data/database/nutrient_evidence.dart';
import 'package:body_intelligence_log/data/database/stored_printed_label_nutrition.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/nutrition/domain/printed_nutrition_label_draft.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:body_intelligence_log/features/nutrition/domain/unified_food.dart'
    show FoodNutrient;
import 'package:body_intelligence_log/features/nutrition/presentation/custom_food_dialog.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/printed_carbohydrate_review_copy.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _Harness {
  final database = AppDatabase.forTesting(
    NativeDatabase.memory(),
    localOwnerId: 'synthetic-label-review',
  );
  bool current = true;

  Future<void> mount(
    WidgetTester tester, {
    PrintedNutritionLabelDraft? draft,
  }) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(database.close);
    await tester.runAsync(() => database.select(database.foods).get());
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const Key('open-printed-label-review'),
                onPressed: () async {
                  await showCreateCustomFoodDialog(
                    context,
                    repository: FoodRepository(database),
                    isCurrent: () => current,
                    reviewProductLabel: true,
                    initialLabelDraft: draft,
                  );
                },
                child: const Text('Open review'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const Key('open-printed-label-review')));
  }

  Future<List<Food>> rows(WidgetTester tester) async =>
      (await tester.runAsync(() => database.select(database.foods).get()))!;

  Future<void> edit(WidgetTester tester, Food food) async {
    final context = tester.element(
      find.byKey(const Key('open-printed-label-review')),
    );
    unawaited(
      showEditCustomFoodDialog(
        context,
        repository: FoodRepository(database),
        food: food,
        isCurrent: () => current,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<List<Food>> save(WidgetTester tester) async {
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.ensureVisible(save);
    await tester.runAsync(() async {
      await tester.tap(save);
      await database.select(database.foods).get();
    });
    await tester.pumpAndSettle();
    return rows(tester);
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.pumpAndSettle();
  expect(finder, findsOneWidget);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, Finder finder, String value) async {
  await tester.ensureVisible(finder);
  await tester.enterText(finder, value);
  await tester.pumpAndSettle();
}

PrintedLabelReading _read(
  PrintedLabelField field,
  String text, {
  String? unit,
  String? column,
  int image = 0,
}) => PrintedLabelReading(
  field: field,
  rawText: text,
  rawUnit: unit,
  column: column,
  imageIndex: image,
);

PrintedNutritionLabelDraft _extraction(List<PrintedLabelReading> readings) =>
    PrintedNutritionLabelDraft.fromReadings(
      readings: [
        _read(PrintedLabelField.productName, 'Printed drink'),
        _read(PrintedLabelField.basis, 'per 100 ml'),
        ...readings,
      ],
      rawTextByImage: const ['Synthetic label text'],
    );

void main() {
  testWidgets(
    'net-only plus fiber stays unknown total and confirmed state survives reopen',
    (tester) async {
      final harness = _Harness();
      await harness.mount(
        tester,
        draft: _extraction([
          _read(PrintedLabelField.netCarbohydrates, '7', unit: 'g'),
          _read(PrintedLabelField.fiber, '3', unit: 'g'),
          _read(PrintedLabelField.preparationState, 'as prepared'),
        ]),
      );
      final carbs = find.byKey(const ValueKey('printed-label-value-7'));
      expect(tester.widget<TextFormField>(carbs).controller!.text, isEmpty);
      expect(find.text('Carbohydrates (g)'), findsOneWidget);
      final netField = find.byKey(const Key('printed-label-net-carbohydrates'));
      // The old extractor conflates net and available. Its suggestion is
      // reference-only until the reviewer supplies the explicitly printed net.
      expect(tester.widget<TextFormField>(netField).controller!.text, isEmpty);
      await _type(tester, netField, '7');
      final preparation = find.byKey(
        const Key('printed-label-preparation-state'),
      );
      expect(
        tester.widget<TextFormField>(preparation).controller!.text,
        'as prepared',
      );
      await _type(tester, preparation, 'cooked');
      await _tap(
        tester,
        find.byKey(const Key('printed-label-review-confirmation')),
      );
      final food = (await harness.save(tester)).single;
      expect(food.name, 'Printed drink (cooked)');
      expect(food.fiber, 3);
      expect(
        StoredPrintedLabelNutrition.readFood(food)!.netCarbohydratesGrams,
        7,
      );
      expect(
        StoredPrintedLabelNutrition.readFood(food)!.preparationState,
        'cooked',
      );
      expect(
        NutrientEvidenceMask.contains(
          food.nutrientEvidenceMask,
          TrackedNutrient.carbohydrates,
        ),
        isFalse,
      );
      final reopened = await tester.runAsync(
        () => FoodRepository(harness.database).findActiveFoodById(food.id),
      );
      expect(reopened!.name, 'Printed drink (cooked)');
      expect(
        FoodBasisEvidence.read(reopened).value(FoodNutrient.carbohydrates),
        isNull,
      );
      await harness.edit(tester, reopened);
      expect(tester.widget<TextFormField>(netField).controller!.text, '7.0');
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('printed-label-preparation-state')),
            )
            .controller!
            .text,
        'cooked',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('printed-label-value-0')),
            )
            .controller!
            .text,
        'Printed drink',
      );
      await _type(tester, netField, '٠');
      final zero = (await harness.save(tester)).single;
      expect(
        StoredPrintedLabelNutrition.readFood(zero)!.netCarbohydratesGrams,
        0,
      );
      expect(zero.name, 'Printed drink (cooked)');
      await harness.edit(tester, zero);
      await _type(tester, netField, '');
      await _type(
        tester,
        find.byKey(const Key('printed-label-preparation-state')),
        '',
      );
      final cleared = (await harness.save(tester)).single;
      expect(StoredPrintedLabelNutrition.readFood(cleared), isNull);
      expect(cleared.name, 'Printed drink');
      expect(
        FoodBasisEvidence.read(cleared).value(FoodNutrient.carbohydrates),
        isNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'reviewed available carbohydrate retains its market and polyols',
    (tester) async {
      final harness = _Harness();
      await harness.mount(
        tester,
        draft: _extraction([
          _read(PrintedLabelField.carbohydrates, '20', unit: 'g'),
          _read(PrintedLabelField.fiber, '3', unit: 'g'),
        ]),
      );
      final carbs = find.byKey(const ValueKey('printed-label-value-7'));
      final fiber = find.byKey(const ValueKey('printed-label-value-9'));
      final polyols = find.byKey(const Key('printed-label-polyols'));
      final market = find.byKey(const Key('printed-label-market-declaration'));
      final basis = find.byKey(const Key('printed-label-carbohydrate-basis'));
      expect(tester.widget<TextFormField>(carbs).controller!.text, isEmpty);
      expect(
        tester
            .widget<DropdownButtonFormField<PrintedCarbohydrateBasis>>(basis)
            .initialValue,
        isNull,
      );
      await _type(tester, carbs, '20');
      await _tap(tester, basis);
      await _tap(tester, find.text('Excludes fiber').last);
      await _type(tester, polyols, '4');
      await _type(tester, market, 'Market printed on panel');
      await _tap(
        tester,
        find.byKey(const Key('printed-label-review-confirmation')),
      );
      final food = (await harness.save(tester)).single;
      final label = StoredPrintedLabelNutrition.readFood(food)!;
      expect(food.carbs, 23);
      expect(label.carbohydrateBasis, PrintedCarbohydrateBasis.excludesFiber);
      expect(label.declaredCarbohydratesGrams, 20);
      expect(label.polyolsGrams, 4);
      expect(label.marketDeclaration, 'Market printed on panel');
      expect(label.netCarbohydratesGrams, isNull);

      await harness.edit(tester, food);
      expect(tester.widget<TextFormField>(carbs).controller!.text, '20.0');
      expect(tester.widget<TextFormField>(polyols).controller!.text, '4.0');
      expect(
        tester.widget<TextFormField>(market).controller!.text,
        'Market printed on panel',
      );
      await _type(tester, fiber, '');
      final updated = (await harness.save(tester)).single;
      expect(
        FoodBasisEvidence.read(updated).value(FoodNutrient.carbohydrates),
        isNull,
      );
      expect(
        StoredPrintedLabelNutrition.readFood(
          updated,
        )?.declaredCarbohydratesGrams,
        20,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('chooses one printed column before opening review', (
    tester,
  ) async {
    final harness = _Harness();
    const raw = 'Raw / 100 g';
    const cooked = 'Cooked / 100 g';
    await harness.mount(
      tester,
      draft: PrintedNutritionLabelDraft.fromReadings(
        readings: [
          _read(PrintedLabelField.productName, 'Printed food'),
          _read(PrintedLabelField.basis, '100 g', column: raw),
          _read(PrintedLabelField.protein, '5', unit: 'g', column: raw),
          _read(PrintedLabelField.basis, '100 g', column: cooked, image: 1),
          _read(
            PrintedLabelField.fat,
            '2',
            unit: 'g',
            column: cooked,
            image: 1,
          ),
        ],
      ),
    );
    expect(find.byKey(const Key('custom-product-label-basis')), findsNothing);
    await _tap(tester, find.text(cooked));

    final basis = find.byKey(const Key('custom-product-label-basis'));
    expect(
      tester
          .widget<DropdownButtonFormField<ProductLabelBasis>>(basis)
          .onChanged,
      isNull,
    );
    String value(int index) => tester
        .widget<TextFormField>(
          find.byKey(ValueKey('printed-label-value-$index')),
        )
        .controller!
        .text;
    expect(value(6), isEmpty);
    expect(value(8), '2.0');
    final confirmation = find.byKey(
      const Key('printed-label-review-confirmation'),
    );
    expect(tester.widget<CheckboxListTile>(confirmation).value, isFalse);
    expect(await harness.rows(tester), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'a different printed column needs newly reviewed carbohydrate values',
    (tester) async {
      final harness = _Harness();
      await harness.mount(
        tester,
        draft: _extraction([
          _read(PrintedLabelField.totalCarbohydrates, '23', unit: 'g'),
          _read(PrintedLabelField.fiber, '3', unit: 'g'),
        ]),
      );
      final carbs = find.byKey(const ValueKey('printed-label-value-7'));
      final fiber = find.byKey(const ValueKey('printed-label-value-9'));
      final net = find.byKey(const Key('printed-label-net-carbohydrates'));
      final polyols = find.byKey(const Key('printed-label-polyols'));
      final basis = find.byKey(const Key('printed-label-carbohydrate-basis'));
      await _type(tester, net, '16');
      await _type(tester, polyols, '4');
      await _tap(
        tester,
        find.byKey(const Key('printed-label-review-confirmation')),
      );
      final initial = (await harness.save(tester)).single;
      final originalLabel = StoredPrintedLabelNutrition.readFood(initial)!;
      expect(originalLabel.basisUnit, 'ml');
      expect(originalLabel.declaredCarbohydratesGrams, 23);
      expect(originalLabel.netCarbohydratesGrams, 16);
      expect(originalLabel.polyolsGrams, 4);

      await harness.edit(tester, initial);
      await _tap(tester, find.byKey(const Key('custom-product-label-basis')));
      await _tap(tester, find.text('Per 100 g').last);
      for (final field in [carbs, fiber, net, polyols]) {
        expect(tester.widget<TextFormField>(field).controller!.text, isEmpty);
      }
      expect(
        tester
            .widget<DropdownButtonFormField<PrintedCarbohydrateBasis>>(basis)
            .initialValue,
        isNull,
      );
      await _type(tester, carbs, '10');
      await _tap(tester, basis);
      await _tap(tester, find.text('Includes fiber').last);
      final corrected = (await harness.save(tester)).single;
      final replacement = StoredPrintedLabelNutrition.readFood(corrected)!;
      expect(replacement.basisUnit, 'g');
      expect(replacement.declaredCarbohydratesGrams, 10);
      expect(replacement.netCarbohydratesGrams, isNull);
      expect(replacement.polyolsGrams, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('carbohydrate review supplies its copy for all 25 app locales', () {
    final copy = AppLocalizations.supportedLocales
        .map(PrintedCarbohydrateReviewCopy.forLocale)
        .toList();
    expect(copy, hasLength(25));
    expect(copy.map((locale) => locale.basis).toSet().length, greaterThan(20));
    expect(
      copy
          .map((locale) => locale.basis)
          .where(
            (basis) =>
                basis ==
                PrintedCarbohydrateReviewCopy.forLocale(
                  const Locale('en'),
                ).basis,
          ),
      hasLength(1),
    );
  });

  testWidgets(
    'manual label review opens without barcode or extraction confirmation',
    (tester) async {
      final harness = _Harness();
      await harness.mount(tester);
      expect(
        find.byKey(const Key('custom-product-label-basis')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('printed-label-review-confirmation')),
        findsNothing,
      );
      final energyUnit = tester.widget<DropdownButtonFormField>(
        find.byKey(const Key('custom-product-label-energy-unit')),
      );
      expect(energyUnit.initialValue, isNotNull);
      await _tap(tester, find.widgetWithText(TextButton, 'Cancel'));
      expect(await harness.rows(tester), isEmpty);
    },
  );

  testWidgets(
    'printed draft stays editable and only confirmed values reach saved food',
    (tester) async {
      final harness = _Harness();
      await harness.mount(
        tester,
        draft: _extraction([
          _read(PrintedLabelField.energy, '٤١٨٫٤', unit: 'kJ'),
          _read(PrintedLabelField.protein, '5', unit: 'g'),
          _read(PrintedLabelField.protein, '8', unit: 'g', image: 1),
          _read(PrintedLabelField.sodium, '٠٫٤', unit: 'g'),
          _read(PrintedLabelField.salt, '1.5', unit: 'g'),
          _read(PrintedLabelField.packageServings, '4'),
        ]),
      );
      final protein = find.byKey(const ValueKey('printed-label-value-6'));
      expect(tester.widget<TextFormField>(protein).controller!.text, isEmpty);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('printed-label-value-5')),
            )
            .controller!
            .text,
        '418.4',
      );
      await _tap(tester, find.text('Label readings to review'));
      expect(
        find.text('5 g · Image 1 · Confidence unavailable'),
        findsOneWidget,
      );
      expect(
        find.text('8 g · Image 2 · Confidence unavailable'),
        findsOneWidget,
      );
      expect(find.text('Salt (reference only)'), findsOneWidget);
      await _tap(tester, find.text('Label readings to review'));
      expect(await harness.save(tester), isEmpty);
      expect(
        find.text('Review and confirm the printed fields before saving.'),
        findsOneWidget,
      );
      await _type(tester, protein, '٧,٥');
      await _tap(
        tester,
        find.byKey(const Key('printed-label-review-confirmation')),
      );
      final food = (await harness.save(tester)).single;
      expect(food.barcode, isNull);
      expect((food.servingSize, food.servingUnit), (100.0, 'ml'));
      expect(food.calories, closeTo(100, 1e-9));
      expect(food.protein, 7.5);
      expect(food.sodium, 400);
      expect(
        NutrientEvidenceMask.contains(
          food.nutrientEvidenceMask,
          TrackedNutrient.fat,
        ),
        isFalse,
      );
      expect(food.source, 'Product label (entered by user)');
      final reopened = await tester.runAsync(
        () => FoodRepository(harness.database).findActiveFoodById(food.id),
      );
      expect(reopened!.servingUnit, 'ml');
      expect(FoodBasisEvidence.read(reopened).basisGrams, isNull);
      expect(reopened.protein, 7.5);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('missing energy unit cannot inherit manual kcal default', (
    tester,
  ) async {
    final harness = _Harness();
    await harness.mount(
      tester,
      draft: _extraction([
        _read(PrintedLabelField.energy, '200'),
        _read(PrintedLabelField.salt, '1', unit: 'g'),
      ]),
    );
    final energy = find.byKey(const ValueKey('printed-label-value-5'));
    expect(tester.widget<TextFormField>(energy).controller!.text, isEmpty);
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('printed-label-value-10')),
          )
          .controller!
          .text,
      isEmpty,
    );
    await _type(tester, energy, '200');
    await _tap(
      tester,
      find.byKey(const Key('printed-label-review-confirmation')),
    );
    expect(await harness.save(tester), isEmpty);
    expect(find.text('Choose the printed energy unit.'), findsWidgets);
    await _tap(
      tester,
      find.byKey(const Key('custom-product-label-energy-unit')),
    );
    await _tap(tester, find.text('Kilocalories (kcal)').last);
    final food = (await harness.save(tester)).single;
    expect(food.calories, 200);
    expect(
      NutrientEvidenceMask.contains(
        food.nutrientEvidenceMask,
        TrackedNutrient.sodium,
      ),
      isFalse,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('owner change while reviewing prevents extracted food save', (
    tester,
  ) async {
    final harness = _Harness();
    await harness.mount(
      tester,
      draft: _extraction([
        _read(PrintedLabelField.energy, '100', unit: 'kcal'),
      ]),
    );
    await _tap(
      tester,
      find.byKey(const Key('printed-label-review-confirmation')),
    );
    harness.current = false;
    expect(await harness.save(tester), isEmpty);
    expect(
      find.text('Could not save this food. Review the values and try again.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
