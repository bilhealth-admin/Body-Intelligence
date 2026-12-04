import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:body_intelligence_log/features/nutrition/presentation/meal_photo_capture.dart';
import 'package:body_intelligence_log/features/nutrition/presentation/meal_vision_ui_copy.dart';
import 'package:body_intelligence_log/shared/widgets/bil_camera_capture_page.dart';
// Test the existing plugin contract without requiring a device camera.
// ignore: depend_on_referenced_packages
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';

const _analysis = Key('bil-camera-use-photo');
const _gallery = Key('meal-photo-gallery');
const _preview = Key('meal-photo-preview');
const _previewBoundary = Key('meal-photo-example-boundary');

Future<void> _waitForDraft(WidgetTester tester) async {
  for (var i = 0; i < 80; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
    if (tester.widget<FilledButton>(find.byKey(_analysis)).onPressed != null) {
      return;
    }
  }
  fail('The selected photo did not decode in the bounded wait.');
}

Future<void> _press(WidgetTester tester, Key key) async {
  final item = find.byKey(key);
  await tester.ensureVisible(item);
  await tester.pump();
  await tester.tap(item.hitTestable());
  await tester.pump();
}

Widget _app({
  required WidgetBuilder content,
  Locale locale = const Locale('en'),
  double scale = 1,
}) => MaterialApp(
  locale: locale,
  supportedLocales: const [Locale('en'), Locale('ar')],
  localizationsDelegates: const [
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(body: Builder(builder: content)),
);

XFile _fixturePhoto(Directory directory, String name, image.ColorRgb8 color) {
  final original = image.Image(width: 20, height: 16)..clear(color);
  final file = File('${directory.path}/$name.png')
    ..writeAsBytesSync(image.encodePng(original));
  return XFile(file.path);
}

Future<XFile?> _openFixtureDraft(
  BuildContext context, {
  required XFile? initial,
  required Future<XFile?> Function() gallery,
  required bool Function() isCurrent,
}) {
  final copy = MealVisionUiCopy.ofLocale(Localizations.localeOf(context));
  return Navigator.of(context).push<XFile>(
    MaterialPageRoute(
      builder: (context) => RepaintBoundary(
        key: _previewBoundary,
        child: BilCameraCapturePage(
          title: copy.text('capture_title'),
          captureLabel: copy.text('take'),
          meal: BilMealPhotoCaptureOptions(
            initialPhoto: initial,
            framingHint: copy.text('capture_hint'),
            reviewHint: copy.text('capture_review_hint'),
            galleryLabel: copy.text('choose'),
            analyzeLabel: copy.text('capture_analyze'),
            retakeLabel: copy.text('capture_retake'),
            galleryError: copy.text('camera_failed'),
            flashLabel: copy.text('capture_flash'),
            flashLabels: {
              FlashMode.off: copy.text('capture_flash_off'),
              FlashMode.auto: copy.text('capture_flash_auto'),
              FlashMode.always: copy.text('capture_flash_on'),
            },
            flashUnavailable: copy.text('capture_flash_unavailable'),
            chooseFromLibrary: gallery,
            isCurrent: isCurrent,
          ),
        ),
      ),
    ),
  );
}

class _MealCameraPlatform extends CameraPlatform {
  _MealCameraPlatform(this.fixture, {this.hasFlash = true, this.pending});

  final XFile fixture;
  final bool hasFlash;
  final Completer<XFile>? pending;
  final flashSettings = <FlashMode>[];
  final capturedWith = <FlashMode>[];
  final _errors = <int, StreamController<CameraErrorEvent>>{};
  var created = 0;
  var disposed = 0;

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'fixture camera',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 0,
    ),
  ];

  @override
  Future<int> createCameraWithSettings(
    CameraDescription camera,
    MediaSettings settings,
  ) async => ++created;

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int id) => Stream.value(
    CameraInitializedEvent(
      id,
      640,
      480,
      ExposureMode.auto,
      false,
      FocusMode.auto,
      false,
    ),
  );

  @override
  Stream<CameraErrorEvent> onCameraError(int id) =>
      (_errors[id] = StreamController<CameraErrorEvent>()).stream;

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();

  @override
  Future<void> initializeCamera(
    int id, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}

  @override
  Widget buildPreview(int id) => const ColoredBox(
    key: Key('test-meal-live-preview'),
    color: Colors.indigo,
  );

  @override
  Future<void> setFlashMode(int id, FlashMode mode) async {
    flashSettings.add(mode);
    if (!hasFlash) {
      throw CameraException(
        'setFlashModeFailed',
        'Device does not have flash capabilities',
      );
    }
  }

  @override
  Future<XFile> takePicture(int id) async {
    capturedWith.add(flashSettings.last);
    final result = pending;
    return result == null ? fixture : await result.future;
  }

  @override
  Future<void> dispose(int id) async {
    disposed++;
    final errors = _errors.remove(id);
    if (errors != null) {
      errors.add(CameraErrorEvent(id, 'Fixture closed'));
      await errors.close();
    }
  }
}

Future<void> _writeDraftPreview(WidgetTester tester) async {
  final path = Platform.environment['BIL_MEAL_PHOTO_PREVIEW_PNG'];
  if (path == null || path.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_previewBoundary),
  );
  await tester.runAsync(() async {
    final preview = await boundary.toImage(pixelRatio: 1);
    try {
      final png = await preview.toByteData(format: ui.ImageByteFormat.png);
      File(path).writeAsBytesSync(png!.buffer.asUint8List());
    } finally {
      preview.dispose();
    }
  });
}

void main() {
  testWidgets('live camera offers Off Auto On and suspends flash for review', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('bil-live-meal');
    addTearDown(() => directory.deleteSync(recursive: true));
    final fixture = _fixturePhoto(
      directory,
      'capture',
      image.ColorRgb8(22, 90, 170),
    );
    final camera = _MealCameraPlatform(fixture);
    final original = CameraPlatform.instance;
    CameraPlatform.instance = camera;
    addTearDown(() => CameraPlatform.instance = original);

    await tester.pumpWidget(
      _app(
        content: (context) => TextButton(
          onPressed: () => _openFixtureDraft(
            context,
            initial: null,
            gallery: () async => null,
            isCurrent: () => true,
          ),
          child: const Text('Open live camera'),
        ),
      ),
    );
    await tester.tap(find.text('Open live camera'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('test-meal-live-preview')), findsOneWidget);
    expect(camera.flashSettings, [FlashMode.off]);
    await _press(tester, const Key('meal-photo-flash'));
    await tester.pumpAndSettle();
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Auto'), findsOneWidget);
    expect(find.text('On'), findsOneWidget);
    await tester.tap(find.text('On'));
    await tester.pumpAndSettle();
    expect(camera.flashSettings.last, FlashMode.always);

    await _press(tester, const Key('bil-camera-shutter'));
    await _waitForDraft(tester);
    expect(camera.capturedWith, [FlashMode.always]);
    expect(camera.flashSettings, [
      FlashMode.off,
      FlashMode.always,
      FlashMode.off,
    ]);
    expect(camera.disposed, 1);
    expect(find.byKey(const Key('meal-photo-flash')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'confirmed flash absence keeps capture and serializes suspension',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'bil-live-no-flash',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final fixture = _fixturePhoto(
        directory,
        'pending',
        image.ColorRgb8(24, 143, 90),
      );
      final pending = Completer<XFile>();
      final camera = _MealCameraPlatform(
        fixture,
        hasFlash: false,
        pending: pending,
      );
      final original = CameraPlatform.instance;
      CameraPlatform.instance = camera;
      addTearDown(() => CameraPlatform.instance = original);

      await tester.pumpWidget(
        _app(
          content: (context) => TextButton(
            onPressed: () => _openFixtureDraft(
              context,
              initial: null,
              gallery: () async => null,
              isCurrent: () => true,
            ),
            child: const Text('Open live camera'),
          ),
        ),
      );
      await tester.tap(find.text('Open live camera'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('meal-photo-flash')), findsNothing);
      await _press(tester, const Key('bil-camera-shutter'));
      expect(camera.capturedWith, [FlashMode.off]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      expect(camera.disposed, 0);
      pending.complete(fixture);
      await tester.pump();
      expect(camera.disposed, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(_analysis), findsNothing);
      expect(camera.created, 2);
      expect(find.byKey(const Key('meal-photo-flash')), findsNothing);
      await _press(tester, const Key('meal-photo-close'));
      await tester.pumpAndSettle();
      expect(camera.disposed, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('source chooser prioritizes the camera and can return gallery', (
    tester,
  ) async {
    ImageSource? result;
    await tester.pumpWidget(
      _app(
        content: (context) => TextButton(
          onPressed: () async {
            result = await showModalBottomSheet<ImageSource>(
              context: context,
              builder: (_) => const MealPhotoSourceChoices(),
            );
          },
          child: const Text('Open source choices'),
        ),
      ),
    );
    await tester.tap(find.text('Open source choices'));
    await tester.pumpAndSettle();
    expect(
      tester.widget(find.byKey(const Key('quick-add-meal-photo-camera'))),
      isA<FilledButton>(),
    );
    expect(
      tester.widget(find.byKey(const Key('quick-add-meal-photo-gallery'))),
      isA<OutlinedButton>(),
    );
    await _press(tester, const Key('quick-add-meal-photo-gallery'));
    await tester.pumpAndSettle();
    expect(result, ImageSource.gallery);
  });

  testWidgets(
    'gallery cancel keeps the draft and Analyze returns replacement',
    (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final directory = Directory.systemTemp.createTempSync('bil-meal-draft');
      addTearDown(() => directory.deleteSync(recursive: true));
      final first = _fixturePhoto(
        directory,
        'first',
        image.ColorRgb8(22, 90, 170),
      );
      final next = _fixturePhoto(
        directory,
        'next',
        image.ColorRgb8(24, 143, 90),
      );
      var galleryCalls = 0;
      var completions = 0;
      XFile? result;

      await tester.pumpWidget(
        _app(
          content: (context) => TextButton(
            onPressed: () async {
              result = await _openFixtureDraft(
                context,
                initial: first,
                gallery: () async => ++galleryCalls == 1 ? null : next,
                isCurrent: () => true,
              );
              completions++;
            },
            child: const Text('Open local draft'),
          ),
        ),
      );
      await tester.tap(find.text('Open local draft'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 380));
      await _waitForDraft(tester);
      await _writeDraftPreview(tester);
      final stableFrame = tester.getSize(find.byKey(_preview));
      expect(completions, 0);
      expect(find.byKey(const Key('meal-photo-flash')), findsNothing);
      expect(find.byKey(const Key('bil-camera-shutter')), findsNothing);
      await _press(tester, _gallery);
      expect(galleryCalls, 1);
      expect(completions, 0);
      expect(tester.getSize(find.byKey(_preview)), stableFrame);
      await _press(tester, _gallery);
      await _waitForDraft(tester);
      expect(galleryCalls, 2);
      expect(completions, 0);
      expect(tester.getSize(find.byKey(_preview)), stableFrame);
      await _press(tester, _analysis);
      await tester.pumpAndSettle();
      expect(completions, 1);
      expect(result?.path, next.path);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Arabic 200% draft remains usable and rejects a stale owner', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 550);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final directory = Directory.systemTemp.createTempSync('bil-meal-rtl');
    addTearDown(() => directory.deleteSync(recursive: true));
    final original = _fixturePhoto(
      directory,
      'draft',
      image.ColorRgb8(32, 122, 190),
    );
    var current = true;
    XFile? result;

    await tester.pumpWidget(
      _app(
        locale: const Locale('ar'),
        scale: 2,
        content: (context) => TextButton(
          onPressed: () async {
            result = await _openFixtureDraft(
              context,
              initial: original,
              gallery: () async => null,
              isCurrent: () => current,
            );
          },
          child: const Text('اختبر المعاينة'),
        ),
      ),
    );
    await tester.tap(find.text('اختبر المعاينة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 380));
    await _waitForDraft(tester);
    expect(
      Directionality.of(tester.element(find.byKey(_analysis))),
      TextDirection.rtl,
    );
    expect(find.text('حلّل الصورة'), findsOneWidget);
    await tester.ensureVisible(find.byKey(_gallery));
    await tester.pump();
    expect(find.byKey(_gallery).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    current = false;
    await _press(tester, _analysis);
    expect(find.byKey(_preview), findsOneWidget);
    expect(result, isNull);
    await _press(tester, const Key('meal-photo-close'));
    await tester.pumpAndSettle();
    expect(find.byKey(_preview), findsNothing);
    expect(result, isNull);
  });
}
