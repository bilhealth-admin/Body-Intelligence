part of 'bil_camera_capture_page.dart';

extension _MealCameraLayout on _BilCameraCapturePageState {
  Widget _buildMealCapture(
    BuildContext context,
    BilMealPhotoCaptureOptions options,
    String captureLabel,
  ) {
    const background = Color(0xFF0D1823);
    const frame = Color(0xFF08111A);
    const accent = Color(0xFF8BD7FF);
    final active = _controller;
    final ready = active != null && active.value.isInitialized;
    final draft = _capturedForReview;
    final working = _capturing || _choosingPhoto || _settingFlash;
    final preview = switch ((draft, ready, _error)) {
      (final image?, _, _) => _draftPreview(image),
      (null, true, _) => CameraPreview(active!),
      (null, false, final String _) when !_choosingPhoto =>
        SingleChildScrollView(
          child: _CameraErrorPanel(onRetry: () => unawaited(_initialize())),
        ),
      _ => const BilFeatureWelcomeStatus(color: accent),
    };
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        foregroundColor: Colors.white,
        automaticallyImplyLeading: false,
        leading: const CloseButton(key: Key('meal-photo-close')),
        title: Text(widget.title),
        actions: [
          if (ready && draft == null && !_mealFlashUnavailable)
            PopupMenuButton<FlashMode>(
              key: const Key('meal-photo-flash'),
              tooltip: options.flashLabel,
              enabled: !working,
              initialValue: active.value.flashMode,
              icon: Icon(
                _BilCameraCapturePageState._mealFlashIcon(
                  active.value.flashMode,
                ),
              ),
              onSelected: _setMealFlash,
              itemBuilder: (_) => [
                for (final option in options.flashLabels.entries)
                  PopupMenuItem(value: option.key, child: Text(option.value)),
              ],
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, bounds) {
            final previewHeight = (bounds.maxHeight * .63)
                .clamp(136.0, 550.0)
                .toDouble();
            return SingleChildScrollView(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 20, 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        draft == null
                            ? options.framingHint
                            : options.reviewHint,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: const Color(0xFFCCDDEB),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        key: const Key('meal-photo-preview'),
                        height: previewHeight,
                        padding: const EdgeInsets.all(1),
                        decoration: BoxDecoration(
                          color: const Color(0xFF37536A),
                          borderRadius: BorderRadius.circular(25),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: ColoredBox(
                            color: frame,
                            child: Center(child: preview),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        key: Key(
                          draft == null
                              ? 'bil-camera-shutter'
                              : 'bil-camera-use-photo',
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 54),
                          backgroundColor: accent,
                          foregroundColor: frame,
                          disabledBackgroundColor: const Color(0xFF294052),
                          disabledForegroundColor: const Color(0xFFCEDDE8),
                        ),
                        onPressed: draft == null
                            ? ready && !working
                                  ? _capture
                                  : null
                            : _reviewReady && !_reviewFailed && !working
                            ? _useCapturedPhoto
                            : null,
                        icon: Icon(
                          draft == null
                              ? Icons.photo_camera_outlined
                              : Icons.center_focus_strong_rounded,
                        ),
                        label: Text(
                          draft == null ? captureLabel : options.analyzeLabel,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      if (draft != null && _cameraAllowed)
                        TextButton.icon(
                          key: const Key('bil-camera-retake'),
                          onPressed: working ? null : _retake,
                          style: TextButton.styleFrom(foregroundColor: accent),
                          icon: const Icon(Icons.refresh_rounded),
                          label: Text(options.retakeLabel),
                        ),
                      TextButton.icon(
                        key: const Key('meal-photo-gallery'),
                        onPressed: working ? null : _chooseMealPhoto,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          foregroundColor: accent,
                        ),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: Text(
                          options.galleryLabel,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
