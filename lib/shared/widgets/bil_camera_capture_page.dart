import 'bil_pearl_feature_welcome.dart';
import 'bil_navigation_feedback.dart';
import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../app/localization/app_localizations.dart';
part 'bil_camera_capture_meal_layout.dart';

class BilMealPhotoCaptureOptions {
  const BilMealPhotoCaptureOptions({
    required this.framingHint,
    required this.reviewHint,
    required this.galleryLabel,
    required this.analyzeLabel,
    required this.retakeLabel,
    required this.galleryError,
    required this.flashLabel,
    required this.flashLabels,
    required this.flashUnavailable,
    required this.chooseFromLibrary,
    required this.isCurrent,
    this.initialPhoto,
  });

  final String framingHint;
  final String reviewHint;
  final String galleryLabel;
  final String analyzeLabel;
  final String retakeLabel;
  final String galleryError;
  final String flashLabel;
  final Map<FlashMode, String> flashLabels;
  final String flashUnavailable;
  final Future<XFile?> Function() chooseFromLibrary;
  final bool Function() isCurrent;
  final XFile? initialPhoto;
}

/// A small, in-app camera surface used by capture journeys that must not
/// launch the operating-system camera application.  The page returns the
/// captured [XFile] and keeps the caller's route mounted underneath it.
class BilCameraCapturePage extends StatefulWidget {
  const BilCameraCapturePage({
    super.key,
    required this.title,
    this.captureLabel = 'Capture',
    this.meal,
    this.onPhotoSelected,
  });

  final String title;
  final String captureLabel;
  final BilMealPhotoCaptureOptions? meal;
  final ValueChanged<XFile>? onPhotoSelected;

  @override
  State<BilCameraCapturePage> createState() => _BilCameraCapturePageState();
}

class _BilCameraCapturePageState extends State<BilCameraCapturePage>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _capturing = false;
  bool _choosingPhoto = false;
  bool _settingFlash = false;
  bool _mealFlashUnavailable = false;
  XFile? _capturedForReview;
  int _draftRevision = 0;
  bool _reviewReady = false;
  bool _reviewFailed = false;
  late final bool _isMeal;
  bool _cameraShouldRun = true;
  bool _disposed = false;
  Future<void>? _cameraOperation;
  String? _error;

  bool get _cameraAllowed => widget.meal?.initialPhoto == null;
  bool get _isCurrent => widget.meal?.isCurrent() ?? true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _isMeal = widget.meal != null;
    _capturedForReview = widget.meal?.initialPhoto;
    if (_cameraAllowed) unawaited(_initialize());
  }

  Future<void> _serializeCameraOperation(Future<void> Function() operation) {
    final previous = _cameraOperation;
    late final Future<void> queued;
    queued = () async {
      if (previous != null) {
        try {
          await previous;
        } on Object {
          // The next lifecycle operation must still run after a failed one.
        }
      }
      await operation();
    }();
    _cameraOperation = queued;
    return queued.whenComplete(() {
      if (identical(_cameraOperation, queued)) _cameraOperation = null;
    });
  }

  Future<void> _initialize() =>
      _serializeCameraOperation(_initializeCameraSerially);

  Future<void> _initializeCameraSerially() async {
    if (!mounted ||
        _disposed ||
        !_cameraShouldRun ||
        !_cameraAllowed ||
        _choosingPhoto ||
        !_isCurrent) {
      return;
    }
    if (_controller?.value.isInitialized ?? false) return;
    setState(() => _error = null);
    CameraController? next;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('no_camera', 'No camera found');
      }
      final camera = cameras.firstWhere(
        (item) => item.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      next = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: false,
      );
      await next.initialize();
      final mealFlashAvailable = !_isMeal || await _prepareMealFlash(next);
      if (!mounted ||
          _disposed ||
          !_cameraShouldRun ||
          _choosingPhoto ||
          !_isCurrent) {
        await next.dispose();
        return;
      }
      final previous = _controller;
      _controller = next;
      _mealFlashUnavailable = !mealFlashAvailable;
      next = null;
      await previous?.dispose();
      if (mounted) setState(() {});
    } on CameraException catch (error) {
      await next?.dispose();
      if (mounted) {
        setState(() => _error = error.description ?? error.code);
      }
    } on Object catch (error) {
      await next?.dispose();
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _pauseCamera() =>
      _serializeCameraOperation(_disposeCameraSerially);

  Future<void> _disposeCameraSerially() async {
    final active = _controller;
    _controller = null;
    if (_isMeal &&
        active != null &&
        active.value.isInitialized &&
        active.value.flashMode != FlashMode.off) {
      try {
        await active.setFlashMode(FlashMode.off);
      } on Object {
        // Some camera implementations reject flash even when turning it off.
        // Releasing the camera remains mandatory.
      }
    }
    await active?.dispose();
    if (mounted && !_disposed) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!mounted || _disposed) return;
      _cameraShouldRun = true;
      if (_capturedForReview == null) unawaited(_initialize());
      return;
    }
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _cameraShouldRun = false;
      unawaited(_pauseCamera());
    }
  }

  Future<void> _capture() async {
    final active = _controller;
    if (_capturing ||
        _choosingPhoto ||
        _settingFlash ||
        !_cameraShouldRun ||
        !_isCurrent ||
        active == null ||
        !active.value.isInitialized) {
      return;
    }
    setState(() => _capturing = true);
    try {
      XFile? image;
      if (_isMeal) {
        await _serializeCameraOperation(() async {
          if (!mounted ||
              _disposed ||
              !_cameraShouldRun ||
              !_isCurrent ||
              !identical(_controller, active)) {
            return;
          }
          image = await active.takePicture();
        });
      } else {
        image = await active.takePicture();
      }
      if (!mounted) return;
      final accept =
          image != null &&
          _isCurrent &&
          (!_isMeal || (_cameraShouldRun && identical(_controller, active)));
      setState(() {
        _capturing = false;
        if (accept) {
          _capturedForReview = image;
          _draftRevision++;
          _reviewReady = false;
          _reviewFailed = false;
        }
      });
      if (accept) widget.onPhotoSelected?.call(image!);
      if (accept && _isMeal) unawaited(_pauseCamera());
    } on CameraException catch (error) {
      if (mounted) {
        setState(() {
          _capturing = false;
          _error = error.description ?? error.code;
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _capturing = false;
          _error = error.toString();
        });
      }
    }
  }

  void _retake() {
    if (_capturedForReview == null ||
        _capturing ||
        _choosingPhoto ||
        !_isCurrent) {
      return;
    }
    setState(() {
      _capturedForReview = null;
      _draftRevision++;
      _reviewReady = false;
      _reviewFailed = false;
    });
    if (_cameraShouldRun) unawaited(_initialize());
  }

  void _useCapturedPhoto() {
    final photo = _capturedForReview;
    if (photo == null ||
        !mounted ||
        !_reviewReady ||
        _reviewFailed ||
        _choosingPhoto ||
        !_isCurrent) {
      return;
    }
    Navigator.of(context).pop(photo);
  }

  Future<void> _chooseMealPhoto() async {
    final options = widget.meal;
    if (options == null ||
        _choosingPhoto ||
        _capturing ||
        _settingFlash ||
        !_isCurrent) {
      return;
    }
    setState(() => _choosingPhoto = true);
    try {
      await _pauseCamera();
      if (!mounted || !_isCurrent) return;
      final selection = await options.chooseFromLibrary();
      if (!mounted || !_isCurrent || selection == null) return;
      setState(() {
        _capturedForReview = selection;
        _draftRevision++;
        _reviewReady = false;
        _reviewFailed = false;
      });
      widget.onPhotoSelected?.call(selection);
    } on Object {
      if (mounted && _isCurrent) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(options.galleryError)));
      }
    } finally {
      if (mounted) {
        setState(() => _choosingPhoto = false);
        if (_capturedForReview == null && _cameraAllowed) {
          unawaited(_initialize());
        }
      }
    }
  }

  Future<void> _toggleFlash() async {
    final active = _controller;
    if (active == null || !active.value.isInitialized) return;
    final next = active.value.flashMode == FlashMode.off
        ? FlashMode.auto
        : FlashMode.off;
    try {
      await active.setFlashMode(next);
      if (mounted) setState(() {});
    } on Object {
      // Flash is optional. The capture remains usable without it.
    }
  }

  // The Dart camera API does not expose a has-flash capability. Setting Off
  // doesn't emit light and AVFoundation can explicitly report no hardware.
  static bool _confirmedNoFlash(Object error) {
    if (error is UnsupportedError || error is UnimplementedError) return true;
    if (error is! CameraException) return false;
    final message = error.description?.toLowerCase() ?? '';
    return message.contains('does not have flash capabilities') ||
        message.contains('does not have a flash');
  }

  Future<bool> _prepareMealFlash(CameraController camera) async {
    try {
      await camera.setFlashMode(FlashMode.off);
      return true;
    } on Object catch (error) {
      return !_confirmedNoFlash(error);
    }
  }

  Future<void> _setMealFlash(FlashMode mode) async {
    final active = _controller;
    final options = widget.meal;
    if (options == null ||
        !options.flashLabels.containsKey(mode) ||
        active == null ||
        !active.value.isInitialized ||
        !_isCurrent ||
        _capturedForReview != null ||
        _choosingPhoto ||
        _capturing ||
        _settingFlash) {
      return;
    }
    setState(() => _settingFlash = true);
    try {
      await _serializeCameraOperation(() async {
        if (!mounted ||
            _disposed ||
            !_isCurrent ||
            !_cameraShouldRun ||
            !identical(_controller, active)) {
          return;
        }
        await active.setFlashMode(mode);
      });
    } on Object catch (error) {
      if (mounted && _isCurrent) {
        _mealFlashUnavailable = _confirmedNoFlash(error);
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(options.flashUnavailable)));
      }
    } finally {
      if (mounted) setState(() => _settingFlash = false);
    }
  }

  static IconData _mealFlashIcon(FlashMode mode) => switch (mode) {
    FlashMode.always => Icons.flash_on_rounded,
    FlashMode.auto => Icons.flash_auto_rounded,
    _ => Icons.flash_off_rounded,
  };

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    _cameraShouldRun = false;
    unawaited(_pauseCamera());
    super.dispose();
  }

  Widget _draftPreview(XFile draft) {
    final revision = _draftRevision;
    return Image.file(
      File(draft.path),
      key: const Key('bil-camera-review-photo'),
      fit: BoxFit.contain,
      frameBuilder: (context, child, frame, synchronous) {
        if ((synchronous || frame != null) && !_reviewReady) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _draftRevision == revision && !_reviewReady) {
              setState(() => _reviewReady = true);
            }
          });
        }
        if (!synchronous && frame == null) {
          return const Center(
            child: BilFeatureWelcomeStatus(color: Colors.white),
          );
        }
        return child;
      },
      errorBuilder: (_, _, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _draftRevision == revision && !_reviewFailed) {
            setState(() => _reviewFailed = true);
          }
        });
        return const Icon(
          Icons.broken_image_outlined,
          color: Colors.white,
          size: 48,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = _controller;
    final ready = active != null && active.value.isInitialized;
    final captureLabel = widget.captureLabel == 'Capture'
        ? context.strings.text('Capture')
        : widget.captureLabel;
    final options = widget.meal;
    if (options != null) {
      return _buildMealCapture(context, options, captureLabel);
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title, style: const TextStyle(color: Colors.white)),
        actions: [
          if (ready && _capturedForReview == null)
            IconButton(
              tooltip: context.strings.text('Toggle flash'),
              onPressed: _toggleFlash,
              icon: Icon(
                active.value.flashMode == FlashMode.off
                    ? Icons.flash_off_rounded
                    : Icons.flash_auto_rounded,
              ),
            ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_capturedForReview case final draft?)
            Center(child: _draftPreview(draft))
          else if (ready)
            Center(child: CameraPreview(active))
          else if (_error != null)
            _CameraErrorPanel(
              onRetry: () {
                unawaited(_initialize());
                setState(() {});
              },
            )
          else
            const Center(
              child: BilFeatureWelcomeStatus(color: Color(0xFF697178)),
            ),
          if (_capturedForReview != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 14,
              child: SafeArea(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
                  decoration: BoxDecoration(
                    color: const Color(0xEF101F29),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: const Color(0x66FFFFFF)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        Localizations.localeOf(context).languageCode == 'ar'
                            ? 'راجع الصورة قبل المتابعة'
                            : 'Review your photo before continuing',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key('bil-camera-retake'),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 52),
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white60),
                              ),
                              onPressed: _retake,
                              icon: const BilNavigationFeedback(
                                child: Icon(Icons.refresh_rounded),
                              ),
                              label: Text(
                                Localizations.localeOf(context).languageCode ==
                                        'ar'
                                    ? 'إعادة التصوير'
                                    : 'Retake',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              key: const Key('bil-camera-use-photo'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 52),
                                backgroundColor: const Color(0xFF45E7A3),
                                foregroundColor: const Color(0xFF06261E),
                              ),
                              onPressed: _reviewReady && !_reviewFailed
                                  ? _useCapturedPhoto
                                  : null,
                              icon: const Icon(Icons.check_rounded),
                              label: Text(
                                Localizations.localeOf(context).languageCode ==
                                        'ar'
                                    ? 'استخدام الصورة'
                                    : 'Use photo',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (ready)
            Positioned(
              left: 0,
              right: 0,
              bottom: 28,
              child: SafeArea(
                child: Column(
                  children: [
                    Text(
                      captureLabel,
                      style: const TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      button: true,
                      label: captureLabel,
                      child: IconButton(
                        key: const Key('bil-camera-shutter'),
                        onPressed: _capturing ? null : _capture,
                        iconSize: 76,
                        color: Colors.white,
                        icon: _capturing
                            ? const BilFeatureWelcomeStatus(
                                color: Color(0xFF697178),
                              )
                            : Container(
                                width: 72,
                                height: 72,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 4,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: const SizedBox(
                                  width: 56,
                                  height: 56,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CameraErrorPanel extends StatelessWidget {
  const _CameraErrorPanel({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.no_photography_outlined,
            color: Colors.white,
            size: 56,
          ),
          const SizedBox(height: 12),
          Text(
            context.strings.text('Camera unavailable'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const BilNavigationFeedback(
              child: Icon(Icons.refresh_rounded),
            ),
            label: Text(context.strings.text('Retry')),
          ),
        ],
      ),
    ),
  );
}
