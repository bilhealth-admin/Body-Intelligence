part of 'food_barcode_scanner_page.dart';

class _WindowsScannerLauncher extends StatelessWidget {
  const _WindowsScannerLauncher({
    required this.starting,
    required this.error,
    required this.onScan,
  });

  final bool starting;
  final Object? error;
  final Future<void> Function() onScan;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              error == null
                  ? Icons.qr_code_scanner
                  : Icons.no_photography_outlined,
              size: 72,
            ),
            const SizedBox(height: 20),
            Text(
              error == null
                  ? nutritionText(
                      context,
                      'Hold the product barcode in front of the laptop camera.',
                      'وجّه باركود المنتج إلى كاميرا اللابتوب.',
                    )
                  : nutritionText(
                      context,
                      'Camera failed. Check Windows camera permission and WebView2, then retry.',
                      'تعذر فتح الكاميرا. تحقق من إذن كاميرا Windows وتثبيت WebView2 ثم أعد المحاولة.',
                    ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: starting ? null : onScan,
              icon: starting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: BilFeatureWelcomeStatus(),
                    )
                  : const Icon(Icons.camera_alt_outlined),
              label: Text(
                nutritionText(
                  context,
                  'Open laptop camera',
                  'فتح كاميرا اللابتوب',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnsupportedScanner extends StatelessWidget {
  const _UnsupportedScanner();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.no_photography_outlined, size: 42),
          const SizedBox(height: 12),
          Text(
            nutritionText(
              context,
              'Camera scanning is unavailable. You can still enter the barcode below.',
              'المسح بالكاميرا غير متاح. يمكنك إدخال الباركود أدناه.',
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _ScannerError extends StatelessWidget {
  const _ScannerError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.no_photography_outlined, size: 48),
              const SizedBox(height: 16),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const BilNavigationFeedback(child: Icon(Icons.refresh)),
                label: Text(context.strings.text('Try again')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
