import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/localization/app_localizations.dart';
import '../../app/services/runtime_permission_policy.dart';

class DevicePermissionStatusSection extends StatefulWidget {
  const DevicePermissionStatusSection({
    super.key,
    this.policy = const BilRuntimePermissionPolicy(),
    required this.onManageHealth,
  });

  final BilRuntimePermissionPolicy policy;
  final VoidCallback onManageHealth;

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  @override
  State<DevicePermissionStatusSection> createState() =>
      _DevicePermissionStatusSectionState();
}

class _DevicePermissionStatusSectionState
    extends State<DevicePermissionStatusSection> {
  late final AppLifecycleListener _lifecycle;
  late Future<Map<BilRuntimeCapability, BilRuntimePermissionState?>> _status;

  List<BilRuntimeCapability> get _capabilities => [
    BilRuntimeCapability.camera,
    BilRuntimeCapability.microphone,
    if (defaultTargetPlatform == TargetPlatform.iOS)
      BilRuntimeCapability.speechRecognition,
    BilRuntimeCapability.notifications,
  ];

  @override
  void initState() {
    super.initState();
    _status = _readStatus();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        final updated = _readStatus();
        setState(() {
          _status = updated;
        });
      },
    );
  }

  @override
  void didUpdateWidget(DevicePermissionStatusSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.policy != oldWidget.policy) _status = _readStatus();
  }

  Future<Map<BilRuntimeCapability, BilRuntimePermissionState?>>
  _readStatus() async {
    final policy = widget.policy;
    final statuses = await Future.wait(
      _capabilities.map((capability) async {
        try {
          return MapEntry(capability, await policy.status(capability));
        } on Exception {
          return MapEntry(capability, null);
        }
      }),
    );
    return Map.fromEntries(statuses);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  String _text(String english, String arabic) =>
      Localizations.localeOf(context).languageCode == 'ar'
      ? arabic
      : context.strings.text(english);

  Future<void> _openSettings() async {
    var opened = false;
    try {
      opened = await widget.policy.openSettings();
    } on Exception {
      // Settings may be restricted or briefly unavailable.
    }
    if (!mounted || opened) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          _text('Could not open system settings.', 'تعذّر فتح إعدادات النظام.'),
        ),
      ),
    );
  }

  String _statusText(BilRuntimePermissionState? state) => switch (state) {
    BilRuntimePermissionState.granted => _text('Allowed', 'مسموح'),
    BilRuntimePermissionState.denied => _text(
      'Not allowed',
      'غير مسموح حاليًا',
    ),
    BilRuntimePermissionState.permanentlyDenied => _text(
      'Off in system settings',
      'متوقف في إعدادات النظام',
    ),
    BilRuntimePermissionState.restricted => _text(
      'Restricted by the system',
      'مقيّد من النظام',
    ),
    null => _text('Could not read permission status', 'تعذّر قراءة حالة الإذن'),
  };

  Widget _permissionRow(
    BilRuntimeCapability capability,
    AsyncSnapshot<Map<BilRuntimeCapability, BilRuntimePermissionState?>>
    snapshot,
  ) {
    final (icon, name) = switch (capability) {
      BilRuntimeCapability.camera => (
        Icons.photo_camera_outlined,
        _text('Camera', 'الكاميرا'),
      ),
      BilRuntimeCapability.microphone => (
        Icons.mic_none,
        _text('Microphone', 'الميكروفون'),
      ),
      BilRuntimeCapability.speechRecognition => (
        Icons.record_voice_over_outlined,
        _text('Speech recognition', 'التعرّف على الكلام'),
      ),
      BilRuntimeCapability.notifications => (
        Icons.notifications_none,
        _text('Notifications', 'الإشعارات'),
      ),
    };
    return ListTile(
      key: ValueKey('device-permission-${capability.name}'),
      leading: Icon(icon),
      title: Text(name),
      subtitle: Text(
        snapshot.connectionState != ConnectionState.done
            ? _text('Checking…', 'جارٍ قراءة الحالة…')
            : _statusText(snapshot.data?[capability]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: const Key('device-permissions-summary'),
    leading: const Icon(Icons.admin_panel_settings_outlined),
    title: Text(_text('Device permissions', 'أذونات الجهاز')),
    subtitle: Text(
      _text(
        'Camera, voice, notifications and connected health',
        'الكاميرا والصوت والإشعارات والصحة المتصلة',
      ),
    ),
    childrenPadding: const EdgeInsetsDirectional.only(start: 8, end: 8),
    children: [
      FutureBuilder<Map<BilRuntimeCapability, BilRuntimePermissionState?>>(
        future: _status,
        builder: (context, snapshot) => Column(
          children: [
            for (final capability in _capabilities)
              _permissionRow(capability, snapshot),
          ],
        ),
      ),
      if (defaultTargetPlatform == TargetPlatform.iOS)
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 4),
          child: Text(
            _text(
              'On iPhone, voice entry needs both Microphone and Speech Recognition.',
              'على الآيفون، يحتاج الإدخال الصوتي إلى إذنَي الميكروفون والتعرّف على الكلام.',
            ),
          ),
        ),
      ListTile(
        leading: const Icon(Icons.settings_outlined),
        title: Text(_text('Open system settings', 'فتح إعدادات النظام')),
        onTap: _openSettings,
      ),
      ListTile(
        leading: const Icon(Icons.watch_outlined),
        title: Text(_text('Health and watch access', 'أذونات الصحة والساعة')),
        onTap: widget.onManageHealth,
      ),
    ],
  );
}
