/// A short-lived document the app owns until the browser takes over printing.
abstract interface class PrivateWebPrintSurface {
  bool present(String title, List<String> lines, {required bool rtl});

  void scrub();
}
