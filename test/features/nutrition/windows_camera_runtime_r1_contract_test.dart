import 'dart:async';
import 'dart:io';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/features/nutrition/domain/barcode_identity.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/food_barcode_scanner_page.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/dart_library_source.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

void main() {
  test('Windows scanner has an executable camera path', () {
    final scanner = readDartLibrarySource(
      'lib/features/nutrition/presentation/food_barcode_scanner_page.dart',
    );

    expect(scanner, contains('SimpleBarcodeScanner.scanBarcode'));
    expect(scanner, contains('Future<void> _startWindows()'));
    expect(scanner, contains('TargetPlatform.windows'));
    expect(scanner, contains('onScan: _startWindows'));
    expect(scanner, contains('mobileScannerSupported && !isWindows'));
    expect(scanner, contains('Open laptop camera'));
  });

  test('live mobile preview uses an unobstructed static corner guide', () {
    final scanner = File(
      'lib/features/nutrition/presentation/'
      'food_barcode_scanner_page.dart',
    ).readAsStringSync();

    expect(scanner, contains("Key('barcode-scan-brackets')"));
    expect(scanner, contains('_manualEntryOpen'));
    final painter = File(
      'lib/features/nutrition/presentation/'
      'food_barcode_scanner_painter.dart',
    ).readAsStringSync();
    expect(scanner, contains("part 'food_barcode_scanner_painter.dart'"));
    expect(painter, contains("part of 'food_barcode_scanner_page.dart'"));
    expect(painter, contains('Colors.white'));
    expect(painter, contains('Color(0xff101820)'));
    expect(painter, isNot(contains('PathFillType.evenOdd')));
    expect(painter, isNot(contains('MaskFilter.blur')));
  });

  testWidgets(
    'barcode torch is acknowledged off before manual entry, resume, and close',
    (tester) async {
      final originalPlatform = MobileScannerPlatform.instance;
      final platform = _TorchScannerPlatform();
      MobileScannerPlatform.instance = platform;
      addTearDown(() => MobileScannerPlatform.instance = originalPlatform);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => const FoodBarcodeScannerPage(),
                  ),
                ),
                child: const Text('Open scanner'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open scanner'));
      await tester.pumpAndSettle();
      final torch = find.byKey(const Key('barcode-torch-action'));
      expect(torch.hitTestable(), findsOneWidget);
      await tester.tap(torch);
      await tester.pumpAndSettle();
      expect(platform.state, TorchState.on);

      await tester.tap(find.byKey(const Key('barcode-manual-entry-action')));
      await tester.pump();
      expect(find.byKey(const Key('barcode-manual-input')), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('barcode-manual-input')), findsOneWidget);
      expect(platform.events, [
        'start:false',
        'torch:on',
        'torch:off',
        'stop:off',
      ]);
      expect(torch, findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(torch.hitTestable(), findsOneWidget);
      expect(platform.state, TorchState.off);
      expect(platform.events.last, 'start:false');

      await tester.tap(torch);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(platform.state, TorchState.off);
      expect(platform.events.sublist(platform.events.length - 4), [
        'torch:on',
        'torch:off',
        'stop:off',
        'start:false',
      ]);

      await tester.tap(torch);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('barcode-scanner-close')));
      await tester.pumpAndSettle();
      expect(find.text('Open scanner'), findsOneWidget);
      expect(platform.events.sublist(platform.events.length - 4), [
        'torch:on',
        'torch:off',
        'stop:off',
        'dispose',
      ]);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets(
      'barcode permission denial has a distinct recovery message in ${locale.languageCode}',
      (tester) async {
        final originalPlatform = MobileScannerPlatform.instance;
        final arabic = locale.languageCode == 'ar';
        final permissionMessage = arabic
            ? 'فعّل الوصول إلى الكاميرا من إعدادات النظام لمسح باركود. يظل إدخال الباركود يدويًا متاحًا.'
            : 'Enable camera access in system settings to scan a barcode. Manual barcode entry remains available.';
        final unavailableMessage = arabic
            ? 'المسح بالكاميرا غير متاح. يمكنك إدخال الباركود أدناه.'
            : 'Camera scanning is unavailable. You can still enter the barcode below.';
        addTearDown(() => MobileScannerPlatform.instance = originalPlatform);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );

        for (final (error, expected, unexpected) in [
          (
            MobileScannerErrorCode.permissionDenied,
            permissionMessage,
            unavailableMessage,
          ),
          (
            MobileScannerErrorCode.unsupported,
            unavailableMessage,
            permissionMessage,
          ),
        ]) {
          MobileScannerPlatform.instance = _TorchScannerPlatform(
            startFailure: error,
          );
          await tester.pumpWidget(
            MaterialApp(
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              home: const FoodBarcodeScannerPage(),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text(expected), findsOneWidget);
          expect(find.text(unexpected), findsNothing);
          expect(
            find.byKey(const Key('barcode-manual-entry-action')).hitTestable(),
            findsOneWidget,
          );
          expect(find.byKey(const Key('barcode-torch-action')), findsNothing);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  for (final raw in ['٠٤٠٠٦٣٨١٣٣٣٩٣١', '۰۴۰۰۶۳۸۱۳۳۳۹۳۱']) {
    testWidgets('Arabic 200% manual scanner accepts $raw with keyboard', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String? scanned;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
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
                  scanned = await Navigator.of(context).push<String>(
                    MaterialPageRoute(
                      builder: (_) =>
                          const FoodBarcodeScannerPage(scannerEnabled: false),
                    ),
                  );
                },
                child: const Text('Open scanner'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open scanner'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('barcode-scanner-close')), findsOneWidget);
      expect(find.byKey(const Key('barcode-torch-action')), findsNothing);
      final manual = find.byKey(const Key('barcode-manual-entry-return'));
      expect(manual.hitTestable(), findsOneWidget);
      await tester.tap(manual);
      await tester.pumpAndSettle();

      tester.view.viewInsets = const FakeViewPadding(bottom: 272);
      await tester.pumpAndSettle();
      final input = find.byKey(const Key('barcode-manual-input'));
      final submit = find.byKey(const Key('barcode-manual-submit'));
      expect(
        tester.widget<TextField>(input).keyboardType,
        TextInputType.number,
      );
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.enterText(input, raw);
      await tester.pumpAndSettle();
      expect(submit.hitTestable(), findsOneWidget);
      expect(tester.getBottomRight(submit).dy, lessThan(296));
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(scanned, raw);
      final identity = BarcodeIdentity.parse(scanned!);
      expect(identity.isValid, isTrue);
      expect(identity.digits, '04006381333931');
      expect(tester.takeException(), isNull);
    });
  }
}

class _TorchScannerPlatform extends MobileScannerPlatform {
  _TorchScannerPlatform({this.startFailure});

  final MobileScannerErrorCode? startFailure;
  final events = <String>[];
  final _torch = StreamController<TorchState>.broadcast();
  TorchState state = TorchState.off;

  @override
  Stream<BarcodeCapture?> get barcodesStream => const Stream.empty();

  @override
  Stream<TorchState> get torchStateStream => _torch.stream;

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Widget buildCameraView() => const SizedBox.expand();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions options) async {
    events.add('start:${options.torchEnabled}');
    if (startFailure case final error?) {
      throw MobileScannerException(errorCode: error);
    }
    state = options.torchEnabled ? TorchState.on : TorchState.off;
    return MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: state,
      size: const Size(320, 400),
      numberOfCameras: 1,
    );
  }

  @override
  Future<void> toggleTorch() async {
    final next = state == TorchState.off ? TorchState.on : TorchState.off;
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 30), () {
        state = next;
        events.add('torch:${next.name}');
        _torch.add(next);
      }),
    );
  }

  @override
  Future<void> stop() async => events.add('stop:${state.name}');

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<void> dispose() async {
    events.add('dispose');
    await _torch.close();
  }
}
