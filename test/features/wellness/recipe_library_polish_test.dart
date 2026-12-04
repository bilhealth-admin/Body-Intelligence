import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/features/wellness/presentation/recipe_library_page.dart';
import 'package:body_intelligence_log/features/wellness/repositories/recipe_release_repository.dart';
import 'package:body_intelligence_log/features/wellness/services/recipe_image_delivery_client.dart';
import 'package:body_intelligence_log/features/wellness/services/wellness_media_cache.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../visual_closure/visual_evidence_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecipeReleaseRepository repository;
  late RecipeCatalogSummary fava;
  late RecipeCatalogSummary koshari;
  late RecipeCatalogSummary remoteRecipe;
  late List<RecipeCatalogSummary> grainPlateVariants;

  setUpAll(() async {
    await loadVisualEvidenceFont();
    repository = RecipeReleaseRepository();
    final index = await repository.loadIndex();
    fava = index.singleWhere((recipe) => recipe.id == 'ful-medames-tahini');
    koshari = index.singleWhere((recipe) => recipe.id == 'egyptian-koshari');
    remoteRecipe = index.singleWhere(
      (recipe) => recipe.id == 'aji-gallina-ligero',
    );
    grainPlateVariants = [
      for (final id in [
        'bil-ar-egypt-chicken-barley-broccoli-231',
        'bil-ar-egypt-chicken-bulgur-spinach-111',
      ])
        index.singleWhere((recipe) => recipe.id == id),
    ];
  });

  testWidgets('promotes a verified remote resolver file into the card', (
    tester,
  ) async {
    final imageResolver = _ReadyImageResolver({
      remoteRecipe.id: File(
        'assets/images/professional/recipes/aji-gallina-ligero.png',
      ),
    });
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    _setPhoneSize(tester, const Size(390, 844));

    await tester.pumpWidget(
      _app(
        database,
        RecipeLibraryPage(
          initialCatalog: [remoteRecipe],
          repository: repository,
          imageClient: imageResolver,
          remoteImageDeliveryEnabled: true,
        ),
      ),
    );
    for (var frame = 0; frame < 80; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find
          .byKey(const ValueKey('recipe-remote-image-aji-gallina-ligero'))
          .evaluate()
          .isNotEmpty) {
        break;
      }
    }

    expect(
      find.byKey(const ValueKey('recipe-remote-image-aji-gallina-ligero')),
      findsOneWidget,
    );
    expect(imageResolver.canonicalIds, [remoteRecipe.id]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await tester.pump();
  });

  for (final (locale, scale) in [
    (const Locale('en'), 1.0),
    (const Locale('ar'), 1.7),
  ]) {
    testWidgets(
      'shows both real recipe photos and readable calories at ${locale.languageCode} $scale',
      (tester) async {
        final facts = (await tester.runAsync(
          () async => {
            fava.id: await repository.loadCardFacts(fava.id),
            koshari.id: await repository.loadCardFacts(koshari.id),
          },
        ))!;
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);
        _setPhoneSize(tester, const Size(390, 844));
        await tester.pumpWidget(
          _app(
            database,
            RecipeLibraryPage(
              initialCatalog: [fava, koshari],
              initialCardFacts: facts,
              repository: repository,
              imageClient: _ReadyImageResolver({
                for (final recipe in [koshari, fava])
                  recipe.id: File(
                    'assets/images/professional/recipes/${recipe.id}.png',
                  ),
              }),
              remoteImageDeliveryEnabled: true,
            ),
            locale: locale,
            textScaler: TextScaler.linear(scale),
          ),
        );
        final visibleCards = [
          for (final recipe in [koshari, fava])
            find.byKey(ValueKey('recipe-premium-gate-${recipe.id}')),
        ];
        for (var frame = 0; frame < 60; frame++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (visibleCards.every((card) => card.evaluate().length == 1)) break;
        }
        for (final card in visibleCards) {
          expect(card, findsOneWidget);
        }
        final visibleImages = [
          for (final recipe in [koshari, fava])
            find.byKey(ValueKey('recipe-remote-image-${recipe.id}')),
        ];
        for (var frame = 0; frame < 60; frame++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (visibleImages.every((image) => image.evaluate().length == 1)) {
            break;
          }
        }
        for (final image in visibleImages) {
          final painted = find.descendant(
            of: image,
            matching: find.byWidgetPredicate(
              (widget) => widget is RawImage && widget.image != null,
            ),
          );
          for (
            var frame = 0;
            frame < 200 && painted.evaluate().isEmpty;
            frame++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump(const Duration(milliseconds: 10));
          }
          expect(
            painted,
            findsOneWidget,
            reason: 'Decode and paint both verified image files',
          );
        }
        final first = tester.getRect(visibleCards[0]);
        final second = tester.getRect(visibleCards[1]);
        expect(first.top, second.top);
        expect(first.width, closeTo(173, .1));
        expect(second.width, closeTo(173, .1));
        expect(first.left, greaterThanOrEqualTo(16));
        expect(second.left, greaterThanOrEqualTo(16));
        expect(first.right, lessThanOrEqualTo(374));
        expect(second.right, lessThanOrEqualTo(374));
        final arabic = locale.languageCode == 'ar';
        expect(
          arabic ? first.left > second.right : first.right < second.left,
          isTrue,
        );
        for (final (i, recipe) in [koshari, fava].indexed) {
          final card = visibleCards[i];
          final image = visibleImages[i];
          expect(image, findsOneWidget);
          final title = find.descendant(
            of: card,
            matching: find.text(recipe.titleFor(locale.languageCode)),
          );
          final titleStyle = tester.widget<Text>(title).style;
          final titleRole = Theme.of(
            tester.element(title),
          ).textTheme.titleSmall;
          expect(titleStyle?.fontFamily, titleRole?.fontFamily);
          expect(titleStyle?.fontSize, titleRole?.fontSize);
          expect(
            tester.getBottomLeft(image).dy,
            lessThan(tester.getTopLeft(title).dy),
          );
          final calories = find.descendant(
            of: card,
            matching: find.byKey(const Key('recipe-card-calories-per-serving')),
          );
          expect(tester.widget<Text>(calories).data, contains('·'));
          expect(
            tester.getTopLeft(calories).dy - tester.getBottomLeft(title).dy,
            inInclusiveRange(0, 6),
          );
          expect(
            tester.getBottomLeft(calories).dy,
            lessThan(tester.getBottomLeft(card).dy),
          );
          final save = find.byKey(ValueKey('recipe-save-${recipe.id}'));
          expect(tester.getSize(save).width, greaterThanOrEqualTo(48));
          expect(tester.getSize(save).height, greaterThanOrEqualTo(48));
          expect(save.hitTestable(), findsOneWidget);
        }
        expect(find.byKey(const Key('recipe-cuisine-heading')), findsNothing);
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile(
            arabic
                ? 'goldens/recipe_library_polish_phone_ar_170.png'
                : 'goldens/recipe_library_polish_phone.png',
          ),
        );
      },
    );
  }

  for (final (locale, width, scale, query, grainNames) in [
    (
      const Locale('en'),
      390.0,
      1.0,
      'Chicken grain plate',
      ['barley', 'bulgur'],
    ),
    (const Locale('ar'), 320.0, 2.0, 'دجاج طبق حبوب', ['شعير', 'برغل']),
  ]) {
    testWidgets(
      'recipe variants remain distinguishable in ${locale.languageCode}',
      (tester) async {
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);
        _setPhoneSize(tester, Size(width, 1000));
        await tester.pumpWidget(
          _app(
            database,
            RecipeLibraryPage(
              initialCatalog: grainPlateVariants,
              remoteImageDeliveryEnabled: false,
            ),
            locale: locale,
            textScaler: TextScaler.linear(scale),
            verifiedFree: true,
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('recipe-search-field')),
          query,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('recipe-results-grid')), findsOneWidget);
        for (final (index, recipe) in grainPlateVariants.indexed) {
          final full = recipe.titleFor(locale.languageCode);
          final [origin, dish] = full.split(' — ');
          final dishTitle = find.text(dish);
          final gate = find.byKey(ValueKey('recipe-premium-gate-${recipe.id}'));
          final originText = find.descendant(
            of: gate,
            matching: find.text(origin),
          );
          await tester.ensureVisible(dishTitle);
          expect(originText, findsOneWidget);
          expect(dishTitle.hitTestable(), findsOneWidget);
          expect(find.byTooltip(full), findsOneWidget);
          final grain = grainNames[index];
          final grainStart = dish.indexOf(grain);
          expect(grainStart, greaterThanOrEqualTo(0));
          final titleParagraph = tester.renderObject<RenderParagraph>(
            dishTitle,
          );
          expect(
            titleParagraph.getBoxesForSelection(
              TextSelection(
                baseOffset: grainStart,
                extentOffset: grainStart + grain.length,
              ),
            ),
            isNotEmpty,
            reason:
                'The differentiating ingredient must survive the two-line limit.',
          );
          expect(
            tester.getRect(dishTitle).bottom,
            lessThan(tester.getRect(originText).top),
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'locked long recipe name stays outside upgrade bounds at 320 2x',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      _setPhoneSize(tester, const Size(320, 1024));
      await tester.pumpWidget(
        _app(
          database,
          RecipeLibraryPage(
            initialCatalog: [for (var i = 0; i < 4; i++) _recipe(i)],
            remoteImageDeliveryEnabled: false,
          ),
          textScaler: const TextScaler.linear(2),
          verifiedFree: true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('recipe-search-field')),
        'Recipe',
      );
      await tester.pumpAndSettle();
      final gate = find.byKey(
        const ValueKey('recipe-premium-gate-polish-recipe-2'),
      );
      await tester.dragUntilVisible(
        gate,
        find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
        const Offset(0, -250),
      );
      await tester.ensureVisible(gate);
      await tester.pumpAndSettle();
      final title = find.descendant(
        of: gate,
        matching: find.text('Recipe card 2 with a readable title'),
      );
      final action = find.descendant(
        of: gate,
        matching: find.byKey(const ValueKey('premium-collection-upgrade')),
      );
      expect(tester.getRect(title).overlaps(tester.getRect(action)), isFalse);
      expect(
        tester.getRect(title).bottom,
        lessThanOrEqualTo(tester.getRect(action).top),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('grid adapts from one to two columns at large text scale', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    _setPhoneSize(tester, const Size(320, 844));

    await tester.pumpWidget(
      _app(
        database,
        RecipeLibraryPage(
          initialCatalog: [
            for (var index = 0; index < 4; index++) _recipe(index),
          ],
        ),
        textScaler: const TextScaler.linear(1.8),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('recipe-search-field')),
      'Recipe',
    );
    await tester.pumpAndSettle();

    SliverGrid grid = tester.widget(
      find.byKey(const Key('recipe-results-grid')),
    );
    var delegate =
        grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.crossAxisCount, 1);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    grid = tester.widget(find.byKey(const Key('recipe-results-grid')));
    delegate = grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;

    expect(delegate.crossAxisCount, 2);
    expect(tester.takeException(), isNull);
  });
}

Widget _app(
  AppDatabase database,
  Widget home, {
  TextScaler textScaler = TextScaler.noScaling,
  Locale locale = const Locale('en'),
  bool verifiedFree = false,
}) {
  final fontFamily = locale.languageCode == 'ar'
      ? 'NotoArabicEvidence'
      : 'RobotoEvidence';
  return ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(database),
      if (verifiedFree)
        verifiedSubscriptionStateProvider.overrideWithValue(
          AsyncData(
            SubscriptionState(
              plan: CommercePlan.free,
              entitlements: FreePlan.entitlements,
              authority: EntitlementAuthority.verifiedServer,
              isPurchasable: true,
              canRestorePurchases: true,
            ),
          ),
        ),
      if (verifiedFree)
        verifiedSubscriptionAccessProvider.overrideWithValue(
          AsyncData(
            SubscriptionState(
              plan: CommercePlan.free,
              entitlements: FreePlan.entitlements,
              authority: EntitlementAuthority.verifiedServer,
              isPurchasable: true,
              canRestorePurchases: true,
            ),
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
      theme: visualEvidenceTheme(
        BilFlagshipTheme.light(isArabic: locale.languageCode == 'ar'),
        fontFamily: fontFamily,
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: visualEvidenceTextSurface(child, fontFamily: fontFamily),
      ),
      home: home,
    ),
  );
}

void _setPhoneSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

RecipeCatalogSummary _recipe(int index) {
  return RecipeCatalogSummary(
    id: 'polish-recipe-$index',
    fingerprint: index.toRadixString(16).padLeft(64, '0'),
    shard: 0,
    ordinal: index,
    primaryLocale: 'en',
    title: 'Recipe card $index with a readable title',
    localizedTitles: {'en': 'Recipe card $index with a readable title'},
    totalMinutes: 18,
    mealTypes: const ['lunch'],
    dietTags: const ['balanced'],
    allergens: const [],
    imageStatus: 'placeholder',
    region: 'egypt',
    cuisine: 'egypt',
  );
}

class _ReadyImageResolver implements RecipeImageResolver {
  _ReadyImageResolver(this.files);

  final Map<String, File> files;
  final List<String> canonicalIds = [];

  @override
  Future<WellnessMediaCacheResult> resolve(
    String canonicalId, {
    required bool online,
  }) async {
    canonicalIds.add(canonicalId);
    return WellnessMediaCacheResult.ready(files[canonicalId]!, fromCache: true);
  }
}
