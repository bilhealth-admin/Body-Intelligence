/// The private Web entry has one callback location on its approved origin.
/// Configuration must authorize that origin/backend pair before this is used.
/// Only PKCE codes are accepted: the SDK additionally requires the verifier
/// created by this browser's explicit sign-in request before opening a session.
final class WebDiaryAuthRedirect {
  WebDiaryAuthRedirect._(this.target);

  factory WebDiaryAuthRedirect.forOrigin(String approvedOrigin) {
    final origin = Uri.tryParse(approvedOrigin);
    if (origin == null ||
        origin.scheme != 'https' ||
        origin.host.isEmpty ||
        origin.userInfo.isNotEmpty ||
        origin.host.endsWith('.') ||
        origin.origin != approvedOrigin) {
      throw const FormatException('Invalid private diary redirect');
    }
    return WebDiaryAuthRedirect._(origin.replace(path: '/'));
  }

  final Uri target;

  /// Reject unrelated routes, duplicate parameters, implicit bearer fragments,
  /// owner/audience hints and arbitrary continuation URLs before SDK intake.
  /// No callback bytes are returned, displayed, logged or used as identity.
  bool acceptsCallback(Uri uri) {
    if (uri.scheme != 'https' ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty ||
        uri.origin != target.origin ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.fragment.isNotEmpty) {
      return false;
    }
    final Map<String, List<String>> query;
    try {
      query = uri.queryParametersAll;
    } on FormatException {
      return false;
    }
    if (query.length != 1 || !query.containsKey('code')) return false;
    final codes = query['code']!;
    return codes.length == 1 &&
        codes.single.isNotEmpty &&
        codes.single.length <= 4096 &&
        RegExp(r'^[A-Za-z0-9._~-]+$').hasMatch(codes.single);
  }
}
