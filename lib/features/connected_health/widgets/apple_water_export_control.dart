import 'package:flutter/material.dart';

import '../../../app/localization/bil_locale_policy.dart';
import '../apple_water_export.dart';
import '../connected_health_copy.dart';
import 'apple_water_export_copy.dart';

class AppleWaterExportControl extends StatefulWidget {
  const AppleWaterExportControl({super.key, required this.gateway});

  final AppleWaterExportGateway gateway;

  @override
  State<AppleWaterExportControl> createState() =>
      _AppleWaterExportControlState();
}

class _AppleWaterExportControlState extends State<AppleWaterExportControl> {
  late Future<bool> _configured = _read(widget.gateway);
  bool _busy = false;

  Future<bool> _read(AppleWaterExportGateway gateway) async {
    try {
      return await gateway.waterExportConfigured();
    } on Object {
      return false;
    }
  }

  @override
  void didUpdateWidget(covariant AppleWaterExportControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.gateway, widget.gateway)) {
      _configured = _read(widget.gateway);
      _busy = false;
    }
  }

  Future<void> _change(bool enabled) async {
    if (_busy) return;
    final gateway = widget.gateway;
    setState(() => _busy = true);
    var acknowledged = false;
    try {
      acknowledged = enabled
          ? await gateway.requestWaterExport()
          : await gateway.stopWaterExport();
    } on Object {
      // The switch keeps showing the persisted permission on native failure.
    }
    if (!mounted || !identical(widget.gateway, gateway)) return;
    setState(() {
      _busy = false;
      _configured = _read(gateway);
    });
    if (!acknowledged) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            connectedHealthText(
              context,
              'Connection needs attention. Try again.',
              'الاتصال يحتاج إلى مراجعة. حاول مجددًا.',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tag = BilLocalePolicy.canonicalTag(Localizations.localeOf(context));
    final (label, detail) =
        appleWaterExportCopy[tag] ?? appleWaterExportCopy['en']!;
    return FutureBuilder<bool>(
      future: _configured,
      builder: (context, snapshot) {
        const rowKey = Key('connected-health-water-export');
        final canChange =
            !_busy && snapshot.connectionState == ConnectionState.done;
        if (snapshot.data == true) {
          return SwitchListTile(
            key: rowKey,
            contentPadding: EdgeInsets.zero,
            title: Text(label),
            subtitle: Text(detail),
            value: true,
            onChanged: canChange ? _change : null,
          );
        }
        return Column(
          key: rowKey,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.titleMedium),
            Text(detail),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const Key('connected-health-water-export-continue'),
              onPressed: canChange ? () => _change(true) : null,
              child: Text(connectedHealthText(context, 'Continue', 'متابعة')),
            ),
          ],
        );
      },
    );
  }
}
