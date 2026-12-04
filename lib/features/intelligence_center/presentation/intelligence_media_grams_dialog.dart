part of 'intelligence_center_page.dart';

/// The controller lives with the route's widget, including its exit animation.
/// A popped dialog's Future can finish before its TextField is unmounted.
class _CoachMediaGramsDialog extends StatefulWidget {
  const _CoachMediaGramsDialog({
    required this.request,
    required this.issue,
    required this.copy,
  });
  final _CoachMediaPageRequest request;
  final CoachMediaFoodIssue issue;
  final CoachMediaBridgeCopy copy;

  @override
  State<_CoachMediaGramsDialog> createState() => _CoachMediaGramsDialogState();
}

class _CoachMediaGramsDialogState extends State<_CoachMediaGramsDialog> {
  final controller = TextEditingController();
  bool invalid = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void confirm() {
    if (!widget.request.attempt.isCurrent) {
      Navigator.pop(context);
      return;
    }
    final text = controller.text.trim().replaceAll('٫', '.');
    final ascii = String.fromCharCodes(
      text.runes.map(
        (r) => r >= 0x660 && r <= 0x669
            ? r - 0x660 + 48
            : r >= 0x6f0 && r <= 0x6f9
            ? r - 0x6f0 + 48
            : r,
      ),
    );
    final grams = double.tryParse(ascii);
    if (grams == null || !grams.isFinite || grams < .001 || grams > 100000) {
      setState(() => invalid = true);
      return;
    }
    Navigator.pop(context, grams);
  }

  @override
  Widget build(BuildContext context) => BilPearlMaterialAlertDialog(
    scrollable: true,
    title: Text(widget.copy.quantityTitle),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.copy.issue(widget.issue)),
        const SizedBox(height: 12),
        TextField(
          key: const Key('bil02-media-grams'),
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: widget.copy.quantityLabel,
            errorText: invalid
                ? widget.copy.issue(CoachMediaFoodIssue.missingQuantity)
                : null,
          ),
          onSubmitted: (_) => confirm(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(intelligenceText(context, 'Cancel', 'إلغاء')),
      ),
      FilledButton(
        key: const Key('bil02-media-grams-continue'),
        onPressed: confirm,
        child: Text(intelligenceText(context, 'Continue', 'متابعة')),
      ),
    ],
  );
}
