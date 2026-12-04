import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/features/commerce/domain/store_offer_metadata.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_store_plans_page.dart';
import 'package:body_intelligence_log/features/commerce/presentation/store_hero_backdrop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../visual_closure/visual_evidence_font.dart';
import '../../visual_closure/closure_surface_capture.dart';

void main() {
  setUpAll(loadVisualEvidenceFont);

  testWidgets('purchase button feedback stays with its own arrow', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: visualEvidenceTheme(ThemeData(), fontFamily: 'RobotoEvidence'),
        home: BilStorePlansPage(
          catalog: _PlansVisualCatalog(),
          productIds: const {'premium.monthly', 'premium.annual'},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cta = find.byKey(const ValueKey('store-purchase-cta'));
    final localBubble = find.byKey(const Key('bil-glass-press-bubble'));
    final sdkBubble = find.byKey(const Key('bil-sdk-arrow-glass-bubble'));
    final buttonGesture = await tester.startGesture(tester.getCenter(cta));
    await tester.pump();
    expect(localBubble, findsNothing);
    expect(sdkBubble, findsNothing);
    await buttonGesture.cancel();
    await tester.pumpAndSettle();

    final ctaArrow = find.descendant(of: cta, matching: find.byType(Icon));
    expect(ctaArrow, findsOneWidget);
    final arrowGesture = await tester.startGesture(tester.getCenter(ctaArrow));
    await tester.pump();
    expect(localBubble, findsOneWidget);
    expect(tester.getCenter(localBubble), tester.getCenter(ctaArrow));
    expect(sdkBubble, findsNothing);
    await arrowGesture.cancel();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets(
      'Plans light reference ${locale.languageCode} 390x844 at 160%',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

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
            theme: visualEvidenceTheme(
              ThemeData(),
              fontFamily: locale.languageCode == 'ar'
                  ? 'NotoArabicEvidence'
                  : 'RobotoEvidence',
            ),
            builder: (context, child) => visualEvidenceTextSurface(
              MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.6)),
                child: child!,
              ),
              fontFamily: locale.languageCode == 'ar'
                  ? 'NotoArabicEvidence'
                  : 'RobotoEvidence',
            ),
            home: BilStorePlansPage(
              catalog: _PlansVisualCatalog(),
              productIds: const {'premium.monthly', 'premium.annual'},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('store-purchase-cta')),
          findsOneWidget,
        );
        expect(find.textContaining('EGP'), findsWidgets);
        expect(
          find.text(locale.languageCode == 'ar' ? 'وفّر 36%' : 'Save 36%'),
          findsOneWidget,
        );
        await settleVisualAssetImages(tester);
        await expectLater(
          find.byType(BilStorePlansPage),
          matchesGoldenFile(
            'goldens/plans_light_${locale.languageCode}_390x844_160.png',
          ),
        );
      },
    );
  }

  for (final (language, narrow) in const [
    ('ar', false),
    ('en', false),
    ('ar', true),
  ]) {
    testWidgets(
      'Plans $language narrow=$narrow keeps the selected offer price in view',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = narrow
            ? const Size(320, 568)
            : const Size(390, 844);
        addTearDown(tester.view.reset);
        const captureKey = Key('plans-current-capture');
        final arabic = language == 'ar';
        final evidenceFont = arabic ? 'NotoArabicEvidence' : 'RobotoEvidence';
        final catalog = _PlansVisualCatalog(widePrice: narrow);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: Locale(language),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: visualEvidenceTheme(ThemeData(), fontFamily: evidenceFont),
            builder: (context, child) => visualEvidenceTextSurface(
              MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(narrow ? 2 : 1),
                ),
                child: RepaintBoundary(key: captureKey, child: child!),
              ),
              fontFamily: evidenceFont,
            ),
            home: BilStorePlansPage(
              catalog: catalog,
              connectToDeviceStore: false,
              productIds: const {'premium.monthly', 'premium.annual'},
            ),
          ),
        );
        await tester.pumpAndSettle();
        final capture = find.byKey(captureKey);
        expect(find.text(arabic ? 'الخطط' : 'Plans'), findsOneWidget);
        final backdrop = find.byType(StoreHeroBackdrop);
        final background = find.byKey(
          const ValueKey('store-offers-background'),
        );
        final premium = find.byKey(
          const ValueKey('store-tier-premiumSubscription'),
        );
        expect(
          find.descendant(of: background, matching: backdrop),
          findsOneWidget,
        );
        expect(find.descendant(of: premium, matching: backdrop), findsNothing);
        if (narrow) {
          final name = find.descendant(
            of: premium,
            matching: find.text('Premium'),
          );
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: name, matching: find.byType(RichText)),
          );
          expect(
            paragraph.getBoxesForSelection(
              const TextSelection(baseOffset: 0, extentOffset: 7),
            ),
            hasLength(1),
            reason: 'The plan name must wrap by word at 200% text size.',
          );
        }
        expect(
          tester.getRect(backdrop).overlaps(tester.getRect(premium)),
          isTrue,
        );
        expect(
          find.image(const AssetImage(StoreHeroBackdrop.posterAsset)),
          findsOneWidget,
        );
        final checkout = find.byKey(const ValueKey('store-purchase-cta'));
        expect(checkout.hitTestable(), findsOneWidget);
        void expectVisiblePrice(String price) {
          final priceText = find.descendant(
            of: checkout,
            matching: find.textContaining(price),
          );
          expect(priceText, findsOneWidget);
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: priceText, matching: find.byType(RichText)),
          );
          expect(paragraph.didExceedMaxLines, isFalse);
          final source = paragraph.text.toPlainText();
          final offset = source.indexOf(price);
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(
              baseOffset: offset,
              extentOffset: offset + price.length,
            ),
          );
          expect(boxes, isNotEmpty);
          final buttonBounds = tester.getRect(checkout).inflate(.5);
          for (final box in boxes) {
            expect(
              buttonBounds.contains(
                paragraph.localToGlobal(box.toRect().topLeft),
              ),
              isTrue,
            );
            expect(
              buttonBounds.contains(
                paragraph.localToGlobal(box.toRect().bottomRight),
              ),
              isTrue,
            );
          }
        }

        expect(tester.takeException(), isNull);
        await settleVisualAssetImages(tester);
        await captureClosureSurface(
          tester,
          capture,
          'plans-$language-${narrow ? '320-200' : '390-100'}-annual',
        );
        expectVisiblePrice(catalog.annualPrice);
        final monthly = find.byKey(
          const ValueKey('store-offer-premium.monthly'),
        );
        await Scrollable.ensureVisible(tester.element(monthly), alignment: .25);
        await tester.pumpAndSettle();
        expect(monthly.hitTestable(), findsOneWidget);
        await tester.tap(monthly);
        await tester.pumpAndSettle();
        expectVisiblePrice(catalog.monthlyPrice);
        if (narrow) {
          final comparison = find.byKey(
            const ValueKey('annual-reference-price-premium.annual'),
          );
          await Scrollable.ensureVisible(
            tester.element(comparison),
            alignment: .35,
          );
          await tester.pumpAndSettle();
          final comparisonBounds = tester.getRect(comparison);
          final appBar = find.byType(AppBar);
          expect(
            comparisonBounds.top,
            greaterThanOrEqualTo(tester.getRect(appBar).bottom),
          );
          expect(
            comparisonBounds.bottom,
            lessThan(tester.getRect(checkout).top),
          );
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: comparison, matching: find.byType(RichText)),
          );
          final comparisonText = paragraph.text.toPlainText();
          final currencyOffset = comparisonText.indexOf('EGP');
          expect(currencyOffset, greaterThanOrEqualTo(0));
          expect(
            paragraph.getBoxesForSelection(
              TextSelection(
                baseOffset: currencyOffset,
                extentOffset: currencyOffset + 3,
              ),
            ),
            hasLength(1),
            reason: 'The derived annual price may wrap after the ISO code.',
          );
        }
        await captureClosureSurface(
          tester,
          capture,
          'plans-$language-${narrow ? '320-200' : '390-100'}-monthly',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}

final class _PlansVisualCatalog implements BilStoreCatalogGateway {
  _PlansVisualCatalog({this.widePrice = false});

  final bool widePrice;
  String get monthlyPrice => widePrice ? 'EGP 129,999.99' : 'EGP 129.99';
  String get annualPrice => widePrice ? 'EGP 999,999.99' : 'EGP 999.99';
  @override
  Future<List<BilStoreOfferMetadata>> loadOffers(
    Set<String> productIds,
  ) async => [
    BilStoreOfferMetadata(
      productId: 'premium.monthly',
      kind: BilStoreProductKind.premiumSubscription,
      localizedTitle: 'Monthly',
      localizedPrice: monthlyPrice,
      currencyCode: 'EGP',
      priceMicros: widePrice ? 129999990000 : 129990000,
      storeCountryCode: 'EGY',
      billingPeriodIso8601: 'P1M',
    ),
    BilStoreOfferMetadata(
      productId: 'premium.annual',
      kind: BilStoreProductKind.premiumSubscription,
      localizedTitle: 'Annual',
      localizedPrice: annualPrice,
      currencyCode: 'EGP',
      priceMicros: widePrice ? 999999990000 : 999990000,
      storeCountryCode: 'EGY',
      billingPeriodIso8601: 'P1Y',
      trialPeriodIso8601: 'P1W',
      trialEligible: true,
    ),
  ];

  @override
  Future<void> openManageSubscriptions() async {}

  @override
  Future<void> requestPurchase(BilStoreOfferMetadata offer) async {}

  @override
  Future<void> restorePurchases() async {}
}
