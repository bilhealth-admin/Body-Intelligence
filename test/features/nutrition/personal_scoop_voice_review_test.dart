import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/data/database/database_scope.dart';
import 'package:body_intelligence_log/data/repositories/food_repository.dart';
import 'package:body_intelligence_log/data/repositories/meal_repository.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/foods/providers/food_provider.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/food_v2/coach_food_v2.dart';
import 'package:body_intelligence_log/features/intelligence_center/food_flow/coach_food_host.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/food_translation_attribution.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/nutrition_food_picker.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/voice_meal_review.dart';
import 'package:body_intelligence_log/features/nutrition/services/food_runtime_search_authority.dart';
import 'package:body_intelligence_log/features/nutrition/services/meal_voice_candidate.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const testWeight = 37.25; // Explicitly approved by the isolated test actor.
final day = DateTime(2026, 11, 28);

class LocalFixtureSearch extends FoodRuntimeSearchAuthority {
  LocalFixtureSearch(super.repository, this.rows)
    : super(catalogResolver: () async => null);

  final List<Food> rows;

  @override
  Stream<FoodRuntimeSearchResult> searchResultsProgressively(
    String query, {
    int limit = 50,
    Duration remoteDebounce = const Duration(milliseconds: 180),
  }) async* {
    yield FoodRuntimeSearchResult(
      foods: rows
          .where((row) => (row.arabicName ?? row.name).contains(query))
          .take(limit)
          .toList(),
      source: FoodRuntimeSearchSource.localOnly,
    );
  }
}

class Fixture {
  Fixture(String owner, {bool closeStreamsSynchronously = false})
    : database = AppDatabase.forTesting(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: closeStreamsSynchronously,
        ),
        localOwnerId: owner,
      );

  final AppDatabase database;
  late final foods = FoodRepository(database);
  late final meals = MealRepository(database);

  Future<Food> add(String name, String arabic, String unit, String uuid) async {
    final id = await foods.addFood(
      name: name,
      arabicName: arabic,
      category: 'test',
      calories: 100,
      protein: 20,
      carbs: 4,
      fats: 1,
      servingSize: unit == 'g' ? 100 : 1,
      servingUnit: unit,
      uuid: uuid,
    );
    return (await foods.getFoods()).singleWhere((food) => food.id == id);
  }

  Future<CoachFoodHostResult> approve(
    String input, {
    bool Function()? current,
  }) {
    final owner = LocalDatabaseScope.keyForOwner(database.localOwnerId);
    final scope = CoachFoodOwnerScope(
      captured: CoachFoodOwnerStamp(ownerKey: owner, epoch: 0),
      readCurrent: () => CoachFoodOwnerStamp(
        ownerKey: owner,
        epoch: current?.call() == false ? 1 : 0,
      ),
    );
    return CoachFoodHost(
      foods: foods,
      meals: meals,
      preferences: PreferencesRepository(database),
    ).prepare(
      input: input,
      referenceLocal: day,
      localeTag: 'en',
      ownerScope: scope,
    );
  }
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> pick(WidgetTester tester, int index, String name) async {
  await tap(tester, find.byKey(ValueKey('voice-meal-pick-$index')));
  await tap(
    tester,
    find.descendant(
      of: find.byType(NutritionFoodPicker),
      matching: find.byWidgetPredicate(
        (widget) => widget is GoogleFoodNameText && widget.name == name,
      ),
    ),
  );
}

void main() {
  test(
    'exact scoop evidence stays with its product, account and approval revision',
    () async {
      final owner = Fixture('fixture-first-owner');
      final other = Fixture('fixture-second-owner');
      addTearDown(owner.database.close);
      addTearDown(other.database.close);
      final whey = await owner.add('Whey isolate', 'واي', 'g', 'fixture-whey');
      final counterpart = await other.add(
        'Whey isolate',
        'واي',
        'g',
        'fixture-whey',
      );

      expect(
        await owner.approve('approve Whey isolate 1 item 19 g'),
        isA<CoachFoodPersonalRuleSaved>(),
      );
      expect(
        await owner.meals.approvedVoiceScoop(whey, isCurrent: () => true),
        isNull,
      );
      expect(
        await owner.approve('approve Whey isolate 1 scoop $testWeight g'),
        isA<CoachFoodPersonalRuleSaved>(),
      );
      final basis = (await owner.meals.approvedVoiceScoop(
        whey,
        isCurrent: () => true,
      ))!;
      expect(basis.grams, testWeight);
      expect(basis.quantityInGrams, isTrue);
      expect(
        await other.meals.approvedVoiceScoop(
          counterpart,
          isCurrent: () => true,
        ),
        isNull,
      );
      // The equivalent selection and weight are scoped to the original food UUID.
      expect(
        await owner.approve('approve Whey isolate 1 scoop 41.5 g'),
        isA<CoachFoodPersonalRuleSaved>(),
      );
      final renewed = (await owner.meals.approvedVoiceScoop(
        whey,
        isCurrent: () => true,
      ))!;
      expect(renewed.grams, 41.5);
      expect(renewed.approvalDigest, isNot(basis.approvalDigest));
      await expectLater(
        owner.meals.addReviewedVoiceItemsAtomically(
          date: day,
          mealType: 'breakfast',
          reviewRequestId: 'stale-approval',
          items: [
            (foodId: whey.id, quantity: testWeight, quantityInGrams: true),
          ],
          approvedScoopDigests: {0: basis.approvalDigest},
          isCurrent: () => true,
        ),
        throwsStateError,
      );
      final lookalike = await owner.add(
        'Whey isolate',
        'واي',
        'g',
        'fixture-other-whey',
      );
      expect(
        await owner.meals.approvedVoiceScoop(lookalike, isCurrent: () => true),
        isNull,
      );
      var checks = 0;
      expect(
        await owner.meals.approvedVoiceScoop(
          whey,
          isCurrent: () => ++checks < 4,
        ),
        isNull,
      );
      expect(checks, greaterThanOrEqualTo(4));
      await expectLater(
        owner.meals.addReviewedVoiceItemsAtomically(
          date: day,
          mealType: 'breakfast',
          reviewRequestId: 'wrong-weight',
          items: [(foodId: whey.id, quantity: 19, quantityInGrams: true)],
          approvedScoopDigests: {0: basis.approvalDigest},
          isCurrent: () => true,
        ),
        throwsStateError,
      );
      await expectLater(
        other.meals.addReviewedVoiceItemsAtomically(
          date: day,
          mealType: 'breakfast',
          reviewRequestId: 'different-account',
          items: [
            (
              foodId: counterpart.id,
              quantity: testWeight,
              quantityInGrams: true,
            ),
          ],
          approvedScoopDigests: {0: basis.approvalDigest},
          isCurrent: () => true,
        ),
        throwsStateError,
      );
      expect(
        await owner.database.select(owner.database.mealItems).get(),
        isEmpty,
      );
      expect(
        await other.database.select(other.database.mealItems).get(),
        isEmpty,
      );
    },
  );

  test(
    'legacy approval is usable only for a product already based on scoops',
    () async {
      final owner = Fixture('fixture-old-scoop');
      addTearDown(owner.database.close);
      final whey = await owner.add(
        'Old whey',
        'واي',
        'scoop',
        'fixture-legacy-whey',
      );
      // The old format persisted this as item. The selected Product's actual
      // nutrition basis is already scoop and the approval freezes that same row.
      expect(
        await owner.approve('approve Old whey 1 item $testWeight g'),
        isA<CoachFoodPersonalRuleSaved>(),
      );
      final basis = (await owner.meals.approvedVoiceScoop(
        whey,
        isCurrent: () => true,
      ))!;
      expect(basis.grams, testWeight);
      expect(basis.quantityInGrams, isFalse);
      await owner.meals.addReviewedVoiceItemsAtomically(
        date: day,
        mealType: 'breakfast',
        reviewRequestId: 'one-scoop',
        items: [(foodId: whey.id, quantity: 1, quantityInGrams: false)],
        approvedScoopDigests: {0: basis.approvalDigest},
        isCurrent: () => true,
      );
      final row =
          (await owner.database.select(owner.database.mealItems).get()).single;
      expect(row.quantity, 1);
      expect(row.servingUnitSnapshot, 'scoop');
    },
  );

  testWidgets(
    'spoken scoop and half banana use picker and save only on explicit log',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // The picker cancels its real owner-scoped Drift watches on unmount.
      final fixture = Fixture(
        'fixture-widget-owner',
        closeStreamsSynchronously: true,
      );
      addTearDown(fixture.database.close);
      final whey = await fixture.add(
        'Whey isolate',
        'واي',
        'g',
        'fixture-widget-whey',
      );
      final banana = await fixture.add(
        'Banana',
        'موزة',
        'piece',
        'fixture-widget-banana',
      );
      final candidate = MealVoiceCandidateParser.parse(
        transcript: 'سكوب واي ونص موزة',
        localeId: 'ar-JO',
      );
      expect(
        candidate.reviewItems.map(
          (row) => (row.foodQuery, row.amount, row.unit),
        ),
        [('واي', 1, 'scoop'), ('موزة', .5, 'piece')],
      );
      final authority = LocalFixtureSearch(fixture.foods, [whey, banana]);
      var visitCurrent = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(fixture.database),
            foodRuntimeSearchAuthorityProvider.overrideWithValue(authority),
          ],
          child: MaterialApp(
            localizationsDelegates: const [AppLocalizations.delegate],
            home: Scaffold(
              body: Center(
                child: Builder(
                  builder: (context) {
                    return TextButton(
                      onPressed: () => showVoiceMealReview(
                        context,
                        candidate: candidate,
                        date: day,
                        mealType: 'breakfast',
                        repository: fixture.meals,
                        isCurrent: () => visitCurrent,
                      ),
                      child: const Text('Test review'),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final amount = find.byKey(const ValueKey('voice-meal-quantity-0'));
      String quantity() => tester.widget<TextField>(amount).controller!.text;
      await tap(tester, find.text('Test review'));
      await pick(tester, 0, whey.name);
      expect(quantity(), isEmpty);
      expect(
        await fixture.database.select(fixture.database.mealItems).get(),
        isEmpty,
      );
      await tap(tester, find.byKey(const Key('voice-meal-cancel')));

      expect(
        await fixture.approve('approve Whey isolate 1 scoop $testWeight g'),
        isA<CoachFoodPersonalRuleSaved>(),
      );
      await tap(tester, find.text('Test review'));
      await pick(tester, 0, whey.name);
      expect(quantity(), '$testWeight');
      expect(
        find.text('Your saved scoop for this food is $testWeight g.'),
        findsOneWidget,
      );
      await pick(tester, 1, banana.name);
      expect(
        await fixture.database.select(fixture.database.mealItems).get(),
        isEmpty,
      );
      visitCurrent = false;
      await tap(tester, find.byKey(const Key('voice-meal-save')));
      expect(
        await fixture.database.select(fixture.database.mealItems).get(),
        isEmpty,
      );
      await tap(tester, find.byKey(const Key('voice-meal-cancel')));

      visitCurrent = true;
      await tap(tester, find.text('Test review'));
      await pick(tester, 0, whey.name);
      await pick(tester, 1, banana.name);
      await tap(tester, find.byKey(const Key('voice-meal-save')));
      final diary = await fixture.database
          .select(fixture.database.mealItems)
          .get();
      expect(
        diary.map((row) => (row.foodId, row.quantity, row.servingUnitSnapshot)),
        [(whey.id, testWeight, 'g'), (banana.id, .5, 'piece')],
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
