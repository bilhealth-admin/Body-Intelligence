import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

/// Decorative local media. The foreground controls have their own layout.
class StoreHeroBackdrop extends StatefulWidget {
  const StoreHeroBackdrop({super.key});

  static const posterAsset = 'assets/branding/bil_plans_loop_poster.png';
  static const videoAsset = 'assets/branding/bil_plans_loop.mp4';

  @override
  State<StoreHeroBackdrop> createState() => _StoreHeroBackdropState();
}

class _StoreHeroBackdropState extends State<StoreHeroBackdrop>
    with WidgetsBindingObserver {
  AppLifecycleState? lifecycle = WidgetsBinding.instance.lifecycleState;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setState(() => lifecycle = state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final foreground =
        lifecycle == null || lifecycle == AppLifecycleState.resumed;
    final showMotion =
        foreground &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              StoreHeroBackdrop.posterAsset,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const ColoredBox(color: Color(0xFF0D1921)),
            ),
            if (showMotion) const _StoreFilm(),
          ],
        ),
      ),
    );
  }
}

class _StoreFilm extends StatefulWidget {
  const _StoreFilm();

  @override
  State<_StoreFilm> createState() => _StoreFilmState();
}

class _StoreFilmState extends State<_StoreFilm> {
  VideoPlayerController? _player;
  Future<void>? _pendingPlay;
  bool _hasFrame = false;

  @override
  void initState() {
    super.initState();
    final player = VideoPlayerController.asset(
      StoreHeroBackdrop.videoAsset,
      videoPlayerOptions: VideoPlayerOptions(
        mixWithOthers: true,
        preventsDisplaySleepDuringVideoPlayback: false,
        // This widget owns foreground gating and removes the player on pause.
        allowBackgroundPlayback: true,
      ),
    );
    _player = player;
    player.addListener(_onFrame);
    unawaited(_start(player));
  }

  Future<void> _start(VideoPlayerController player) async {
    try {
      await player.initialize();
      if (_player != player) return;
      await player.setVolume(0);
      if (_player != player) return;
      await player.setLooping(true);
      if (_player != player) return;
      final pendingPlay = player.play();
      _pendingPlay = pendingPlay;
      try {
        await pendingPlay;
      } finally {
        _pendingPlay = null;
      }
    } catch (_) {
      if (_player == player) _fallback();
    }
  }

  void _onFrame() {
    final value = _player?.value;
    if (value == null) return;
    if (value.hasError) {
      _fallback();
    } else if (!_hasFrame &&
        value.isInitialized &&
        !value.size.isEmpty &&
        value.position > Duration.zero) {
      // Initialization can precede the first decoded frame on Android.
      setState(() => _hasFrame = true);
    }
  }

  void _release() {
    final player = _player;
    _player = null;
    if (player == null) return;
    player.removeListener(_onFrame);
    unawaited(_finishRelease(player, _pendingPlay));
  }

  static Future<void> _finishRelease(
    VideoPlayerController player,
    Future<void>? pendingPlay,
  ) async {
    if (pendingPlay != null) {
      // A late native Play completion can start the controller's position
      // timer after an earlier pause. Cancel it again before disposal.
      final earlyPause = _settleMediaCommand(player.pause());
      await _settleMediaCommand(pendingPlay);
      await earlyPause;
      await _settleMediaCommand(player.pause());
    }
    await _settleMediaCommand(player.dispose());
  }

  static Future<void> _settleMediaCommand(Future<void> operation) async {
    try {
      await operation;
    } on PlatformException catch (error) {
      debugPrint('Plans video cleanup failed: ${error.code}');
    } on MissingPluginException {
      debugPrint('Plans video cleanup unavailable on this platform.');
    }
  }

  void _fallback() {
    _release();
    if (_hasFrame) setState(() => _hasFrame = false);
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    if (!_hasFrame || player == null) return const SizedBox.shrink();
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: player.value.size.width,
          height: player.value.size.height,
          child: VideoPlayer(player),
        ),
      ),
    );
  }
}
