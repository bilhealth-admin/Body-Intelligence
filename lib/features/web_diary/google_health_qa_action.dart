import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/widgets/bil_pearl_material.dart';
import 'google_health_qa_link.dart';
import 'google_health_qa_stub.dart'
    if (dart.library.js_interop) 'google_health_qa_browser.dart';

final class GoogleHealthQaAction extends StatefulWidget {
  const GoogleHealthQaAction({
    required this.client,
    required this.config,
    required this.ownerId,
    required this.clock,
    required this.useArabic,
    super.key,
  });

  final SupabaseClient client;
  final GoogleHealthQaConfiguration config;
  final String ownerId;
  final DateTime Function() clock;
  final bool useArabic;

  @override
  State<GoogleHealthQaAction> createState() => _GoogleHealthQaActionState();
}

final class _GoogleHealthQaActionState extends State<GoogleHealthQaAction> {
  late final GoogleHealthQaLink _link;
  late final StreamSubscription<AuthState> _auth;
  bool _available = false;

  @override
  void initState() {
    super.initState();
    _link = GoogleHealthQaLink(
      config: widget.config,
      ownerId: widget.ownerId,
      session: () {
        final session = widget.client.auth.currentSession;
        if (session == null || session.isExpired || session.user.isAnonymous) {
          return null;
        }
        return (ownerId: session.user.id, accessToken: session.accessToken);
      },
      send: _send,
    );
    _auth = widget.client.auth.onAuthStateChange.listen((event) {
      if (event.session?.user.id != widget.ownerId) _link.retire();
    }, onError: (Object _) => _link.retire());
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _link.retire();
    unawaited(_auth.cancel());
    super.dispose();
  }

  Future<Map<String, Object?>> _send(
    String action,
    Map<String, Object?> body,
    String accessToken,
  ) async {
    try {
      final response = await widget.client.functions
          .invoke(
            'google-health-activity/$action',
            headers: {'Authorization': 'Bearer $accessToken'},
            body: body,
          )
          .timeout(const Duration(seconds: 20));
      final result = response.data;
      return result is Map<String, Object?> ? result : const {};
    } on FunctionException catch (failure) {
      final details = failure.details;
      return details is Map<String, Object?> ? details : const {};
    }
  }

  Future<void> _refresh() async {
    final status = await _link.status();
    if (mounted) {
      setState(() => _available = status != GoogleHealthQaStatus.unavailable);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_available) return const SizedBox.shrink();
    return IconButton(
      key: const Key('web-diary-google-health-qa'),
      tooltip: widget.useArabic
          ? 'ربط Google Health'
          : 'Google Health connection',
      icon: const Icon(Icons.watch_outlined),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => _GoogleHealthQaDialog(
          link: _link,
          useArabic: widget.useArabic,
          clock: widget.clock,
        ),
      ),
    );
  }
}

final class _GoogleHealthQaDialog extends StatefulWidget {
  const _GoogleHealthQaDialog({
    required this.link,
    required this.useArabic,
    required this.clock,
  });

  final GoogleHealthQaLink link;
  final bool useArabic;
  final DateTime Function() clock;

  @override
  State<_GoogleHealthQaDialog> createState() => _GoogleHealthQaDialogState();
}

final class _GoogleHealthQaDialogState extends State<_GoogleHealthQaDialog> {
  bool _busy = true;
  GoogleHealthQaStatus _status = GoogleHealthQaStatus.unavailable;
  int? _steps;

  String _text(String en, String ar) => widget.useArabic ? ar : en;

  @override
  void initState() {
    super.initState();
    unawaited(widget.link.status().then(_showStatus));
  }

  @override
  void dispose() {
    widget.link.cancelAuthorization();
    super.dispose();
  }

  Future<void> _connect() async {
    final tab = openGoogleHealthQaTab();
    if (tab == null) {
      _showStatus(GoogleHealthQaStatus.unavailable);
      return;
    }
    setState(() => _busy = true);
    _showStatus(await widget.link.connect(tab));
  }

  Future<void> _pull() async {
    setState(() => _busy = true);
    final receipt = await widget.link.pull(widget.clock());
    if (!mounted) return;
    _steps = receipt.stepCount;
    _showStatus(receipt.status);
  }

  Future<void> _disconnect() async {
    setState(() => _busy = true);
    final status = await widget.link.disconnect();
    if (!mounted) return;
    _steps = null;
    _showStatus(status);
  }

  void _showStatus(GoogleHealthQaStatus status) {
    if (mounted) {
      setState(() {
        _busy = false;
        _status = status;
      });
    }
  }

  String get _statusText {
    if (_busy) return _text('Working…', 'جارٍ التنفيذ…');
    return switch (_status) {
      GoogleHealthQaStatus.notConnected => _text('Ready to link', 'جاهز للربط'),
      GoogleHealthQaStatus.awaitingFirstSync => _text(
        'Permission granted. Sync your steps to finish.',
        'تم التفويض. زامن خطواتك لإكمال الربط.',
      ),
      GoogleHealthQaStatus.connected => _text('Connected', 'متصل'),
      GoogleHealthQaStatus.needsConsent => _text(
        'Permission is needed. Try connecting again.',
        'يلزم الإذن. جرّب الربط مجددًا.',
      ),
      GoogleHealthQaStatus.accountNotLinked => _text(
        'Link your profile in Google Health before continuing.',
        'اربط ملفك في Google Health قبل المتابعة.',
      ),
      GoogleHealthQaStatus.disconnectPending => _text(
        'Disconnection is pending.',
        'فصل الاتصال قيد الانتظار.',
      ),
      GoogleHealthQaStatus.unavailable => _text(
        'The connection could not be completed. Keep this tab open and try again.',
        'تعذّر إكمال الربط. أبقِ علامة التبويب هذه مفتوحة وحاول مجددًا.',
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final connected =
        _status == GoogleHealthQaStatus.connected ||
        _status == GoogleHealthQaStatus.awaitingFirstSync;
    final canConnect =
        !connected && _status != GoogleHealthQaStatus.disconnectPending;
    return BilPearlMaterialAlertDialog(
      title: const Text('Google Health'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _text(
              'Allow this QA session to read your fitness tracker steps from Google Health.',
              'اسمح لجلسة الاختبار بقراءة خطوات جهازك من Google Health.',
            ),
          ),
          const SizedBox(height: 12),
          Semantics(liveRegion: true, child: Text(_statusText)),
          if (_steps case final steps?)
            Text(
              _text(
                '$steps steps in the last 24 hours',
                '$steps خطوة خلال آخر ٢٤ ساعة',
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_text('Close', 'إغلاق')),
        ),
        if (connected ||
            _status == GoogleHealthQaStatus.disconnectPending ||
            _status == GoogleHealthQaStatus.needsConsent)
          TextButton(
            onPressed: _busy ? null : _disconnect,
            child: Text(_text('Disconnect', 'فصل الاتصال')),
          ),
        if (connected || canConnect)
          FilledButton(
            onPressed: _busy ? null : (connected ? _pull : _connect),
            child: Text(
              connected
                  ? _text('Sync steps', 'مزامنة الخطوات')
                  : _text('Connect', 'ربط'),
            ),
          ),
      ],
    );
  }
}
