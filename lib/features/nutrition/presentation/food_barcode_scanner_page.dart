import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import 'package:body_intelligence_log/shared/widgets/bil_crystal_arrow.dart';
import '../../../shared/widgets/bil_navigation_feedback.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:simple_barcode_scanner/simple_barcode_scanner.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../app/localization/runtime_copy_food_actions.dart';
import '../../../shared/widgets/bil_pearl_alert_dialog.dart';
import '../../../app/localization/bil_locale_policy.dart';
import '../../../app/services/recoverable_image_picker.dart';
import '../domain/barcode_identity.dart';
import 'barcode_runtime_copy.dart';
import 'barcode_scanner_helpers.dart';
import 'nutrition_copy.dart';
import '../../visual_2026/bil_calm_visual_scope.dart';

export 'barcode_scanner_helpers.dart';

part 'food_barcode_scanner_painter.dart';
part 'food_barcode_scanner_fallbacks.dart';

class FoodBarcodeScannerPage extends StatefulWidget {
  const FoodBarcodeScannerPage({super.key, this.scannerEnabled = true});

  /// Allows honest unavailable-state rendering without initializing a camera.
  /// Production routes keep this enabled; deterministic visual evidence can
  /// disable it without mocking a successful scan.
  final bool scannerEnabled;

  @override
  State<FoodBarcodeScannerPage> createState() => _FoodBarcodeScannerPageState();
}

class _FoodBarcodeScannerPageState extends State<FoodBarcodeScannerPage>
    with WidgetsBindingObserver {
  final MobileScannerController controller = MobileScannerController(
    autoStart: false,
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  bool starting = true;
  bool analyzingImage = false;
  bool handled = false;
  bool _manualEntryOpen = false;
  bool _cameraShouldRun = true;
  Future<void>? _mobileOperation;
  int _cameraGeneration = 0;
  Object? startError;

  bool get isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  bool get mobileScannerSupported =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  bool get galleryAnalysisSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool get scannerSupported => isWindows || mobileScannerSupported;
  bool get _hasMobileCamera =>
      widget.scannerEnabled && mobileScannerSupported && !isWindows;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.scannerEnabled) {
      starting = false;
      return;
    }

    if (isWindows) {
      starting = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _startWindows();
      });
    } else if (mobileScannerSupported) {
      // Wait until the platform view is attached before asking AVFoundation
      // or CameraX to open a device. Starting from initState can race the
      // plugin's native view registration on a cold iPhone launch.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _startMobile();
      });
    } else {
      starting = false;
    }
  }

  Future<void> _startWindows() async {
    if (!mounted || handled || starting) return;

    setState(() {
      starting = true;
      startError = null;
    });

    try {
      final result = await SimpleBarcodeScanner.scanBarcode(
        context,
        barcodeAppBar: BarcodeAppBar(
          appBarTitle: context.strings.text('Scan food barcode'),
          centerTitle: true,
          enableBackButton: true,
          // The installed SDK accepts Icon here. Shared SDK arrow feedback
          // decorates the enabled button without changing that contract.
          backButtonIcon: const BilCrystalActionIcon(
            Icons.chevron_left_rounded,
          ),
        ),
        isShowFlashIcon: false,
        delayMillis: 350,
        cameraFace: CameraFace.back,
      );

      if (!mounted) return;

      final value = result?.trim();

      if (value == null ||
          value.isEmpty ||
          value == '-1' ||
          value.toLowerCase() == 'cancelled') {
        return;
      }

      await _lookupBarcodeValue(value);
    } catch (error) {
      if (mounted) {
        setState(() => startError = error);
      }
    } finally {
      if (mounted) {
        setState(() => starting = false);
      }
    }
  }

  Future<void> _runMobileOperation(Future<void> Function() action) async {
    final previous = _mobileOperation;
    final operation = () async {
      if (previous != null) await previous;
      await action();
    }();
    _mobileOperation = operation;
    try {
      await operation;
    } finally {
      if (identical(_mobileOperation, operation)) _mobileOperation = null;
    }
  }

  Future<void> _startMobile() {
    final generation = ++_cameraGeneration;
    return _runMobileOperation(() async {
      if (generation == _cameraGeneration) await _startMobileInternal();
    });
  }

  Future<void> _startMobileInternal() async {
    if (!mounted ||
        !_hasMobileCamera ||
        !_cameraShouldRun ||
        handled ||
        _manualEntryOpen ||
        controller.value.isRunning) {
      return;
    }

    setState(() {
      starting = true;
      startError = null;
    });

    try {
      await controller.start();
    } catch (error) {
      if (mounted) {
        setState(() => startError = error);
      }
    } finally {
      if (mounted) {
        setState(() => starting = false);
      }
    }
  }

  Future<void> _toggleMobileTorch() async {
    if (_mobileOperation != null ||
        !_cameraShouldRun ||
        handled ||
        _manualEntryOpen ||
        !controller.value.isRunning) {
      return;
    }
    final target = controller.value.torchState == TorchState.off
        ? TorchState.on
        : TorchState.off;
    await _runMobileOperation(() => _requestTorch(target));
  }

  Future<void> _requestTorch(TorchState target) async {
    final state = controller.value;
    if (!state.isRunning ||
        state.torchState == TorchState.unavailable ||
        state.torchState == target) {
      return;
    }
    final observed = Completer<void>();
    void verify() {
      final current = controller.value;
      if (!observed.isCompleted &&
          (!current.isRunning || current.torchState == target)) {
        observed.complete();
      }
    }

    controller.addListener(verify);
    try {
      // The native toggle returns before the updated torch state event.
      await (() async {
        await controller.toggleTorch();
        verify();
        await observed.future;
      })().timeout(const Duration(milliseconds: 500));
    } on Object {
      // An unavailable torch must never prevent camera teardown.
    } finally {
      controller.removeListener(verify);
      if (!observed.isCompleted) observed.complete();
    }
  }

  Future<void> _stopCameraController() async {
    if (controller.value.torchState == TorchState.on) {
      await _requestTorch(TorchState.off);
    }
    try {
      await controller.stop().timeout(const Duration(seconds: 2));
    } on Object {
      // The vendor session might already have been released.
    }
  }

  Future<void> _stopMobile() {
    _cameraShouldRun = false;
    _cameraGeneration++;
    return _runMobileOperation(_stopCameraController);
  }

  Future<void> _closeScanner() async {
    final navigator = Navigator.of(context);
    if (handled || !navigator.canPop()) return;
    handled = true;
    if (_hasMobileCamera && controller.value.isRunning) await _stopMobile();
    if (mounted && ModalRoute.of(context)?.isCurrent == true) navigator.pop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_hasMobileCamera) return;
    if (state == AppLifecycleState.resumed && !handled && !_manualEntryOpen) {
      _cameraShouldRun = true;
      unawaited(_startMobile());
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_stopMobile());
    }
  }

  void _onDetect(BarcodeCapture capture) {
    unawaited(_lookupBarcodeValue(barcodeRawValueFromCapture(capture)));
  }

  Future<void> _lookupBarcodeValue(String? rawValue) async {
    if (handled || _manualEntryOpen) return;
    final value = rawValue?.trim();
    if (value == null || value.isEmpty) return;
    handled = true;
    if (_hasMobileCamera) await _stopMobile();
    if (mounted) Navigator.of(context).pop(value);
  }

  Future<void> _analyzeGalleryImage() async {
    if (!galleryAnalysisSupported || analyzingImage || handled) return;
    final pick = await guardBarcodeGalleryPick(
      () => BilRecoverableImagePicker.instance.pickImage(
        purpose: BilImagePickerPurpose.barcodeGallery,
        source: ImageSource.gallery,
      ),
    );
    if (!mounted || handled) return;
    if (pick.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_barcodeImageCopy(context).imageUnreadable)),
      );
      return;
    }
    final image = pick.value;
    if (image == null) return;

    setState(() => analyzingImage = true);
    try {
      final capture = await controller.analyzeImage(
        image.path,
        formats: const <BarcodeFormat>[
          BarcodeFormat.ean8,
          BarcodeFormat.ean13,
          BarcodeFormat.upcA,
          BarcodeFormat.itf14,
        ],
      );
      if (!mounted || handled) return;
      final value = barcodeRawValueFromCapture(capture);
      if (value == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_barcodeImageCopy(context).noBarcodeFound)),
        );
        return;
      }
      await _lookupBarcodeValue(value);
    } on Object {
      if (!mounted || handled) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_barcodeImageCopy(context).imageUnreadable)),
      );
    } finally {
      if (mounted && !handled) setState(() => analyzingImage = false);
    }
  }

  Future<void> _enterBarcodeManually() async {
    if (handled || _manualEntryOpen) return;
    final resumeCamera =
        _hasMobileCamera && (starting || controller.value.isRunning);
    _manualEntryOpen = true;

    String? result;
    var input = '';
    try {
      if (resumeCamera) {
        final stopping = _stopMobile();
        if (controller.value.isRunning) {
          await stopping;
        } else {
          // Startup cannot have turned on the torch. Entry stays available
          // while an outstanding permission decision is being resolved.
          unawaited(stopping);
        }
      }
      if (!mounted || handled) return;
      result = await showDialog<String>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, update) {
            void submit(String raw) {
              if (BarcodeIdentity.parse(raw).digits.isNotEmpty) {
                Navigator.pop(dialogContext, raw);
              }
            }

            return BilPearlAlertDialog(
              title: Text(
                nutritionText(
                  context,
                  'Enter barcode manually',
                  'أدخل الباركود يدويًا',
                ),
              ),
              content: TextField(
                key: const Key('barcode-manual-input'),
                autofocus: true,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.search,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: nutritionText(context, 'Barcode', 'الباركود'),
                ),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹\s-]')),
                ],
                onChanged: (raw) => update(() => input = raw),
                onSubmitted: submit,
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(
                    MaterialLocalizations.of(context).cancelButtonLabel,
                  ),
                ),
                FilledButton(
                  key: const Key('barcode-manual-submit'),
                  onPressed: BarcodeIdentity.parse(input).digits.isEmpty
                      ? null
                      : () => submit(input),
                  child: Text(nutritionText(context, 'Look up', 'بحث')),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      _manualEntryOpen = false;
    }
    if (!mounted || handled) return;
    if (result != null) {
      await _lookupBarcodeValue(result);
    } else if (resumeCamera &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _cameraShouldRun = true;
      unawaited(_startMobile());
    }
  }

  @override
  void dispose() {
    _cameraShouldRun = false;
    WidgetsBinding.instance.removeObserver(this);
    // Keep native teardown ordered after an in-flight start/stop operation.
    // Disposing the controller while AVFoundation is attaching its preview
    // can terminate the process instead of reporting a Dart error.
    final operation = _mobileOperation;
    unawaited(() async {
      if (operation != null) await operation;
      await _stopCameraController();
      try {
        await controller.dispose().timeout(const Duration(seconds: 2));
      } catch (_) {
        // The native session may be unavailable or already gone on exit.
      }
    }());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allowScan = widget.scannerEnabled && scannerSupported;
    return BilCalmVisualScope(
      builder: (context) => Scaffold(
        appBar: AppBar(
          leading: CloseButton(
            key: const Key('barcode-scanner-close'),
            onPressed: _closeScanner,
          ),
          toolbarHeight: MediaQuery.textScalerOf(
            context,
          ).scale(42).clamp(56.0, 100.0),
          title: Text(context.strings.text('Scan food barcode'), maxLines: 2),
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Padding(
                      padding: const EdgeInsets.all(BilCalmTokens.pageInset),
                      child: !allowScan
                          ? const _UnsupportedScanner()
                          : isWindows
                          ? _WindowsScannerLauncher(
                              starting: starting,
                              error: startError,
                              onScan: _startWindows,
                            )
                          : SizedBox(
                              height: (constraints.maxHeight - 32).clamp(
                                168.0,
                                600.0,
                              ),
                              width: double.infinity,
                              child: _mobilePreview(context),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: _scannerActions(context, allowScan: allowScan),
      ),
    );
  }

  Widget _mobilePreview(BuildContext context) {
    return Material(
      color: const Color(0xff14202b),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: controller,
            onDetect: _onDetect,
            useAppLifecycleState: false,
            // The controller state gives denial and startup one recovery surface.
            errorBuilder: (context, error) => const SizedBox.expand(),
          ),
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: controller,
            builder: (context, state, child) {
              if (starting) {
                return const Center(child: BilFeatureWelcomeStatus());
              }
              final error = startError ?? state.error;
              if (error != null) {
                final permissionDenied =
                    !kIsWeb &&
                    error is MobileScannerException &&
                    error.errorCode == MobileScannerErrorCode.permissionDenied;
                return _ScannerError(
                  message: context.strings.text(
                    permissionDenied
                        ? FoodActionRuntimeCopy.enableCamera
                        : FoodActionRuntimeCopy.cameraUnavailableManualBarcode,
                  ),
                  onRetry: _startMobile,
                );
              }
              if (!state.isRunning) return const SizedBox.shrink();
              return const IgnorePointer(
                child: CustomPaint(
                  key: Key('barcode-scan-brackets'),
                  painter: _ScanFramePainter(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _scannerActions(BuildContext context, {required bool allowScan}) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: ValueListenableBuilder<MobileScannerState>(
                valueListenable: controller,
                builder: (context, state, child) {
                  final live =
                      _hasMobileCamera &&
                      !starting &&
                      startError == null &&
                      state.isRunning;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (live) ...[
                        Text(
                          context.strings.text(
                            'Place the product barcode inside the frame. '
                            'Nothing is uploaded.',
                          ),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              key: allowScan
                                  ? const Key('barcode-manual-entry-action')
                                  : const Key('barcode-manual-entry-return'),
                              onPressed: handled ? null : _enterBarcodeManually,
                              icon: const Icon(Icons.keyboard_alt_outlined),
                              label: Text(
                                nutritionText(
                                  context,
                                  'Enter barcode manually',
                                  'أدخل الباركود يدويًا',
                                ),
                              ),
                            ),
                          ),
                          if (allowScan && galleryAnalysisSupported) ...[
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              key: const Key('barcode-gallery-image-action'),
                              tooltip: _barcodeImageCopy(context).chooseImage,
                              onPressed: analyzingImage || handled
                                  ? null
                                  : _analyzeGalleryImage,
                              icon: analyzingImage
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: BilFeatureWelcomeStatus(),
                                    )
                                  : const Icon(Icons.image_search_rounded),
                            ),
                          ],
                          if (live &&
                              state.hasCameraPermission &&
                              state.torchState != TorchState.unavailable) ...[
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              key: const Key('barcode-torch-action'),
                              tooltip: context.strings.text(
                                'Toggle flashlight',
                              ),
                              onPressed: handled ? null : _toggleMobileTorch,
                              isSelected: state.torchState == TorchState.on,
                              icon: const Icon(Icons.flash_off_outlined),
                              selectedIcon: const Icon(Icons.flash_on_rounded),
                            ),
                          ],
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

BarcodeImageRuntimeCopy _barcodeImageCopy(BuildContext context) =>
    BarcodeImageRuntimeCopy.of(
      BilLocalePolicy.canonicalTag(Localizations.localeOf(context)),
    );
