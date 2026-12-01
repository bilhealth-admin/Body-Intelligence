import 'dart:async';

import 'package:body_intelligence_log/features/commerce/domain/store_offer_metadata.dart';
import 'package:body_intelligence_log/features/commerce/presentation/bil_dynamic_store_offers.dart';
import 'package:body_intelligence_log/features/commerce/presentation/store_hero_backdrop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart' show VideoPlayer;
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../wellness/support/fake_workout_video_platform.dart';

class _HeroPlatform extends FakeWorkoutVideoPlatform {
  Future<void>? creationGate;
  bool failDisposal = false;
  final loopSettings = <bool>[];
  final volumes = <double>[];

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    await creationGate;
    return super.createWithOptions(options);
  }

  @override
  Future<void> dispose(int playerId) async {
    await super.dispose(playerId);
    if (failDisposal) throw PlatformException(code: 'synthetic_dispose_failure');
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {
    loopSettings.add(looping);
  }

  @override
  Future<void> setVolume(int playerId, double volume) async {
    volumes.add(volume);
  }
}

const _monthly = BilStoreOfferMetadata(
  productId: 'premium.monthly',
  kind: BilStoreProductKind.premiumSubscription,
  localizedTitle: 'Monthly',
  localizedPrice: 'USD 5.00',
  currencyCode: 'USD',
  priceMicros: 5000000,
  billingPeriodIso8601: 'P1M',
);

Widget _offers() => BilDynamicStoreOffers(
  locale: 'en',
  offers: const [_monthly],
  onPurchaseRequested: (_) {},
  onRestore: () {},
  onManage: () {},
);

Future<void> _drainNativeDisposal(WidgetTester tester) async {
  // The plugin waits for stream cancellation outside the widget fake clock.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  await tester.pump();
}

void main() {
  late _HeroPlatform platform;
  late VideoPlayerPlatform previous;
  final poster = find.image(const AssetImage(StoreHeroBackdrop.posterAsset));
  final film = find.byType(VideoPlayer);
  setUp(() {
    previous = VideoPlayerPlatform.instance;
    platform = _HeroPlatform()..initializeAutomatically = false;
    VideoPlayerPlatform.instance = platform;
  });
  tearDown(() => VideoPlayerPlatform.instance = previous);

  testWidgets(
    'real offer uses a silent local loop without moving the CTA; decoder failure restores the still',
    (tester) async {
      await tester.pumpWidget(MaterialApp(home: _offers()));
      expect(poster, findsOneWidget);
      expect(film, findsNothing);
      expect(platform.sources.single.asset, StoreHeroBackdrop.videoAsset);
      final cta = find.byKey(const ValueKey('store-purchase-cta'));
      final ctaRect = tester.getRect(cta);
      final headRect = tester.getRect(find.byType(StoreHeroBackdrop));
      platform.initializePlayer(0);
      await tester.pump();
      expect(platform.plays, [0]);
      expect(platform.volumes.last, 0);
      expect(platform.loopSettings.last, true);
      expect(film, findsNothing);
      platform.positions[0] = const Duration(milliseconds: 300);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(film, findsOneWidget);
      expect(tester.getRect(cta), ctaRect);
      expect(tester.getRect(find.byType(StoreHeroBackdrop)), headRect);
      platform.streams[0]!.addError(
        PlatformException(
          code: 'decode_failed',
          message: 'Synthetic decoder failure',
        ),
      );
      await tester.pump();
      await _drainNativeDisposal(tester);
      expect(film, findsNothing);
      expect(poster, findsOneWidget);
      expect(platform.disposed, [0]);
      expect(tester.getRect(cta), ctaRect);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reduce motion never allocates a player and releases in-flight initialization',
    (tester) async {
      Widget view(bool disabled) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: disabled),
          child: _offers(),
        ),
      );
      await tester.pumpWidget(view(true));
      expect(poster, findsOneWidget);
      expect(platform.sources, isEmpty);
      await tester.pumpWidget(view(false));
      expect(platform.sources, hasLength(1));
      await tester.pumpWidget(view(true));
      await _drainNativeDisposal(tester);
      expect(platform.disposed, [0]);
      expect(platform.plays, isEmpty);
      expect(poster, findsOneWidget);
      expect(film, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'closing the plans route during platform creation releases its late player',
    (tester) async {
      final creation = Completer<void>();
      platform.creationGate = creation.future;
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          home: const SizedBox(),
          routes: {'/plans': (_) => _offers()},
        ),
      );
      nav.currentState!.pushNamed('/plans');
      await tester.pumpAndSettle();
      expect(poster, findsOneWidget);
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      creation.complete();
      await tester.pump();
      await _drainNativeDisposal(tester);
      expect(platform.sources, hasLength(1));
      expect(platform.disposed, [0]);
      expect(platform.plays, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'closing during native Play releases the late playback timer',
    (tester) async {
      final nativePlay = Completer<void>();
      platform.pendingPlay = nativePlay.future;
      await tester.pumpWidget(MaterialApp(home: _offers()));
      platform.initializePlayer(0);
      await tester.pump();
      expect(platform.plays, [0]);

      await tester.pumpWidget(const SizedBox.shrink());
      await _drainNativeDisposal(tester);
      nativePlay.complete();
      await _drainNativeDisposal(tester);

      expect(platform.disposed, [0]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a native disposal error does not escape the plans route', (
    tester,
  ) async {
    platform.failDisposal = true;
    await tester.pumpWidget(MaterialApp(home: _offers()));
    platform.initializePlayer(0);
    await tester.pump();

    await tester.pumpWidget(const SizedBox.shrink());
    await _drainNativeDisposal(tester);

    expect(platform.disposed, [0]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'backgrounding releases motion and resume creates a fresh local player',
    (tester) async {
      await tester.pumpWidget(MaterialApp(home: _offers()));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      await _drainNativeDisposal(tester);
      expect(poster, findsOneWidget);
      expect(platform.disposed, [0]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(platform.sources, hasLength(2));
      expect(platform.plays, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await _drainNativeDisposal(tester);
      expect(platform.disposed, [0, 1]);
    },
  );
}
