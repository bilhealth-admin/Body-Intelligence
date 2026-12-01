import 'dart:async';

import '../web_diary/web_diary_print_surface.dart';
import 'specialist_share_repository.dart';

typedef SpecialistPrintContent = ({String title, List<String> lines, bool rtl});

/// Keeps the app-owned frame blank until a fresh server report is available.
final class SpecialistPrivateReportPrint {
  SpecialistPrivateReportPrint({
    Duration lifetime = const Duration(seconds: 15),
    DateTime Function()? clock,
  }) : _lifetime = lifetime,
       _now = clock ?? DateTime.now;

  final Duration _lifetime;
  final DateTime Function() _now;
  PrivateWebPrintSurface? _surface;
  Timer? _cleanup;

  void clear() {
    _cleanup?.cancel();
    _cleanup = null;
    final surface = _surface;
    _surface = null;
    surface?.scrub();
  }

  Future<bool> present({
    required PrivateWebPrintSurface surface,
    required Future<SpecialistReport> Function() authorize,
    required bool Function() isCurrent,
    required SpecialistPrintContent Function(SpecialistReport) render,
  }) async {
    clear();
    _surface = surface;
    var deadline = _now().add(_lifetime);
    bool canExpose() =>
        identical(_surface, surface) && isCurrent() && deadline.isAfter(_now());

    void armCleanup() {
      _cleanup?.cancel();
      _cleanup = Timer(deadline.difference(_now()), () {
        if (identical(_surface, surface)) clear();
      });
    }

    var handedToBrowser = false;
    try {
      if (!canExpose()) return false;
      armCleanup();
      final report = await authorize().timeout(_lifetime);
      if (report.accessExpiresAt.isBefore(deadline)) {
        deadline = report.accessExpiresAt;
      }
      if (!canExpose()) return false;
      final content = render(report);
      if (!canExpose()) return false;
      armCleanup();
      handedToBrowser = surface.present(
        content.title,
        content.lines,
        rtl: content.rtl,
      );
      return handedToBrowser;
    } finally {
      if (!handedToBrowser && identical(_surface, surface)) clear();
    }
  }
}
