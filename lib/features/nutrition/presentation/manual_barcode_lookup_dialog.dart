part of '../food_page.dart';

class _ManualBarcodeDialog extends StatefulWidget {
  const _ManualBarcodeDialog({
    required this.t,
    required this.onCancel,
    required this.onSubmit,
  });

  final String Function(String) t;
  final VoidCallback onCancel;
  final ValueChanged<String> onSubmit;

  @override
  State<_ManualBarcodeDialog> createState() => _ManualBarcodeDialogState();
}

class _ManualBarcodeDialogState extends State<_ManualBarcodeDialog> {
  String _value = '';
  String? _validationMessage;
  bool _submitting = false;

  @override
  Widget build(BuildContext context) => BilPearlMaterialAlertDialog(
    scrollable: true,
    title: Text(widget.t('Manual barcode lookup')),
    content: TextField(
      autofocus: true,
      keyboardType: TextInputType.number,
      maxLength: 14,
      decoration: InputDecoration(
        labelText: widget.t('Barcode digits'),
        errorText: _validationMessage,
        helperText: widget.t(
          'Enter an 8, 12, 13, or 14 digit GTIN. You can also use the camera scanner from the quick actions above.',
        ),
      ),
      onChanged: (value) {
        _value = value;
        if (_validationMessage != null) {
          setState(() => _validationMessage = null);
        }
      },
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(onPressed: widget.onCancel, child: Text(widget.t('Cancel'))),
      FilledButton(
        onPressed: _submitting ? null : _submit,
        child: Text(widget.t('Search')),
      ),
    ],
  );

  Future<void> _submit() async {
    final value = _value.trim();
    if (value.isEmpty) {
      setState(() => _validationMessage = widget.t('Enter a barcode first'));
      return;
    }
    setState(() => _submitting = true);
    FocusManager.instance.primaryFocus?.unfocus();
    // Keep the dialog alive while Android detaches the numeric IME from
    // TextField's internal controller. Closing both in the same frame races
    // Flutter's transition listeners and can trigger `_dependents.isEmpty`.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    widget.onSubmit(value);
  }
}
