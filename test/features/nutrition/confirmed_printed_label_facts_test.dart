import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/stored_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/commerce/presentation/premium_nutrition_glass.dart';
import 'package:body_intelligence_log/features/nutrition/domain/confirmed_printed_label_nutrition.dart';
import 'package:body_intelligence_log/features/nutrition/domain/product_label_basis.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/confirmed_printed_label_facts.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'food_basis_fixtures.dart';

Food _food({
  ProductLabelBasis basis = ProductLabelBasis.per100Grams,
  double? servingGrams,
  double? net = 7,
  String? preparation = 'cooked',
  String name = 'Label food',
}) {
  final label = ConfirmedPrintedLabelNutrition(
    printedBasis: basis,
    printedServingGrams: servingGrams,
    netCarbohydratesGrams: net,
    preparationState: preparation,
  );
  return basisFood(includeEvidence: false).copyWith(
    isCustom: true,
    name: name,
    servingSize: label.basisQuantity,
    servingUnit: label.basisUnit,
    printedLabelNutritionJson: Value(
      StoredPrintedLabelNutrition.encodeFood(
        label,
        quantity: label.basisQuantity,
        unit: label.basisUnit,
        revision: 1,
      ),
    ),
  );
}

Future<void> _mount(
  WidgetTester tester,
  Food food, {
  bool paid = true,
  String? name,
  double? quantity = 50,
  String unit = 'g',
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        premiumNutritionValueVisibilityProvider.overrideWith(
          (_) => (
            valuesVisible: paid,
            checking: false,
            unavailable: false,
            verifiedFreeDenied: !paid,
          ),
        ),
      ],
      child: MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: ConfirmedPrintedLabelFacts(
            food: food,
            quantity: quantity,
            unit: unit,
            displayedName: name,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test(
    'independent printed net scales only on its declared or explicit mass basis',
    () {
      expect(printedLabelNetForQuantity(_food(), quantity: 50, unit: 'g'), 3.5);
      expect(
        printedLabelNetForQuantity(_food(), quantity: .05, unit: 'kg'),
        3.5,
      );
      expect(
        printedLabelNetForQuantity(
          _food(basis: ProductLabelBasis.perServing, servingGrams: 170),
          quantity: 85,
          unit: 'g',
        ),
        3.5,
      );
      expect(
        printedLabelNetForQuantity(
          _food(basis: ProductLabelBasis.per100Milliliters),
          quantity: 50,
          unit: 'ml',
        ),
        3.5,
      );
      expect(
        printedLabelNetForQuantity(
          _food(basis: ProductLabelBasis.per100Milliliters),
          quantity: 50,
          unit: 'g',
        ),
        isNull,
      );
      expect(
        printedLabelNetForQuantity(
          _food(basis: ProductLabelBasis.perServing),
          quantity: 2,
          unit: 'serving',
        ),
        14,
      );
      expect(
        printedLabelNetForQuantity(
          _food(basis: ProductLabelBasis.perServing),
          quantity: 200,
          unit: 'g',
        ),
        isNull,
      );
    },
  );

  test(
    'bad quantities stale revisions and mismatched basis do not expose a net projection',
    () {
      final food = _food();
      for (final quantity in [
        null,
        0.0,
        -1.0,
        double.nan,
        double.infinity,
        100001.0,
      ]) {
        expect(
          printedLabelNetForQuantity(food, quantity: quantity, unit: 'g'),
          isNull,
        );
      }
      expect(
        printedLabelNetForQuantity(
          food.copyWith(revision: 2),
          quantity: 50,
          unit: 'g',
        ),
        isNull,
      );
      expect(
        printedLabelNetForQuantity(
          food.copyWith(servingUnit: 'ml'),
          quantity: 50,
          unit: 'ml',
        ),
        isNull,
      );
    },
  );

  testWidgets(
    'confirmed printed zero is shown distinctly and existing name avoids duplicate prep',
    (tester) async {
      await _mount(
        tester,
        _food(net: 0, name: 'Label food (cooked)'),
        name: 'Label food (cooked)',
      );
      expect(find.text('0 g'), findsOneWidget);
      expect(find.text('Printed net/available carbohydrates'), findsOneWidget);
      expect(
        find.byKey(const Key('printed-label-facts-preparation')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'net retains existing paid mask while preparation remains public',
    (tester) async {
      await _mount(tester, _food(), paid: false);
      expect(
        find.ancestor(
          of: find.byKey(const Key('printed-label-facts-net-value')),
          matching: find.byWidgetPredicate(
            (widget) => widget is Opacity && widget.opacity == 0,
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('Preparation: cooked'), findsOneWidget);
      expect(find.text('Printed net/available carbohydrates'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unknown net does not invent a value or duplicate prep already in displayed name',
    (tester) async {
      await _mount(
        tester,
        _food(net: null, name: 'Cooked rice'),
        name: 'Cooked rice',
      );
      expect(
        find.byKey(const Key('confirmed-printed-label-facts')),
        findsNothing,
      );
      await _mount(
        tester,
        _food(net: null, name: 'Strawberry', preparation: 'raw'),
        name: 'Strawberry',
      );
      expect(find.text('Preparation: raw'), findsOneWidget);
    },
  );

  testWidgets(
    'mismatched quantity keeps the printed source separate without a numeric net',
    (tester) async {
      await _mount(
        tester,
        _food(basis: ProductLabelBasis.per100Milliliters),
        quantity: 50,
        unit: 'g',
      );
      expect(find.text('Not available for this quantity'), findsOneWidget);
      expect(
        find.byKey(const Key('printed-label-facts-net-value')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
