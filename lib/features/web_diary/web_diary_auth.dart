part of 'web_diary_app.dart';

final class _WebDiaryAuth extends StatefulWidget {
  const _WebDiaryAuth({
    required this.client,
    required this.clock,
    this.authRedirect,
    this.googleHealthQa,
  });
  final SupabaseClient client;
  final DateTime Function() clock;
  final WebDiaryAuthRedirect? authRedirect;
  final GoogleHealthQaConfiguration? googleHealthQa;
  @override
  State<_WebDiaryAuth> createState() => _WebDiaryAuthState();
}

final class _WebDiaryAuthState extends State<_WebDiaryAuth> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  String? _sentTo;
  bool _busy = false, _error = false;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    if (_busy) return;
    final email = _email.text.trim(), code = _code.text.trim(), sent = _sentTo;
    if (sent == null ? !email.contains('@') : code.isEmpty) return;
    setState(() {
      _busy = true;
      _error = false;
    });
    try {
      if (sent == null) {
        await widget.client.auth.signInWithOtp(
          email: email,
          shouldCreateUser: false,
          emailRedirectTo: widget.authRedirect?.target.toString(),
        );
        if (mounted) setState(() => _sentTo = email);
      } else {
        await widget.client.auth.verifyOTP(
          email: sent,
          token: code,
          type: OtpType.email,
        );
        if (mounted) {
          _code.clear();
          setState(() => _sentTo = null);
        }
      }
    } on Object {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: widget.client.auth.onAuthStateChange,
    builder: (context, _) {
      final owner = signedWebDiaryOwner(widget.client.auth.currentSession);
      if (owner != null) {
        return _WebDiaryPage(
          key: ValueKey(owner),
          client: widget.client,
          ownerId: owner,
          clock: widget.clock,
          googleHealthQa: widget.googleHealthQa,
        );
      }
      final sent = _sentTo != null;
      return Scaffold(
        appBar: AppBar(
          title: Text(_text(context, 'Private diary', 'يومياتي الخاصة')),
          actions: [_languageMenu(context)],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                Text(
                  _text(
                    context,
                    'Sign in to view your diary',
                    'سجّل الدخول لعرض يومياتك',
                  ),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: sent ? _code : _email,
                  key: ValueKey(sent),
                  keyboardType: sent
                      ? TextInputType.number
                      : TextInputType.emailAddress,
                  autofillHints: [
                    sent ? AutofillHints.oneTimeCode : AutofillHints.email,
                  ],
                  decoration: InputDecoration(
                    labelText: sent
                        ? _text(context, 'Email code', 'رمز البريد')
                        : _text(context, 'BIL email', 'بريد حساب BIL'),
                  ),
                  onSubmitted: (_) => _continue(),
                ),
                const SizedBox(height: 12),
                if (sent)
                  Text(
                    _text(
                      context,
                      'Your email may contain a code or a sign-in link. Open the link in the browser where you requested it.',
                      'قد يحتوي البريد على رمز أو رابط دخول. افتح الرابط في المتصفح الذي طلبته منه.',
                    ),
                  ),
                FilledButton(
                  onPressed: _busy ? null : _continue,
                  child: Text(
                    sent
                        ? _text(context, 'Verify code', 'تأكيد الرمز')
                        : _text(
                            context,
                            'Send sign-in code',
                            'إرسال رمز الدخول',
                          ),
                  ),
                ),
                if (sent)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _code.clear();
                            _sentTo = null;
                            _error = false;
                          }),
                    child: Text(
                      _text(
                        context,
                        'Change email or resend',
                        'تغيير البريد أو إعادة الإرسال',
                      ),
                    ),
                  ),
                if (_error)
                  Text(
                    _text(
                      context,
                      'Sign-in could not be completed. Try again.',
                      'تعذّر إكمال تسجيل الدخول. حاول مجددًا.',
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
