import '../../../app/environment/app_environment.dart';

/// The private diary runs on one approved browser origin and backend pair.
/// Development fallbacks and public BIL hosts cannot activate it.
final class WebDiaryConfiguration {
  static bool get enabled => permits(
    optedIn: const bool.fromEnvironment('BIL_WEB_DIARY_QA'),
    profile: AppEnvironment.profile,
    page: Uri.base,
    approvedPage: const String.fromEnvironment('BIL_WEB_DIARY_QA_ORIGIN'),
    backend: AppEnvironment.supabaseUrl,
    approvedBackend: const String.fromEnvironment(
      'BIL_WEB_DIARY_QA_BACKEND_ORIGIN',
    ),
  );

  static bool permits({
    required bool optedIn,
    required EnvironmentProfile profile,
    required Uri page,
    required String approvedPage,
    required String backend,
    required String approvedBackend,
  }) {
    if (!optedIn ||
        !const {
          EnvironmentProfile.testing,
          EnvironmentProfile.staging,
        }.contains(profile) ||
        backend != approvedBackend ||
        !_isApprovedOrigin(approvedPage) ||
        !_isApprovedOrigin(backend) ||
        page.scheme != 'https' ||
        !page.hasAuthority ||
        page.authority.contains('@')) {
      return false;
    }
    return page.origin == approvedPage &&
        page.origin != Uri.parse(backend).origin;
  }

  static bool _isApprovedOrigin(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.authority.contains('@') ||
        uri.host.endsWith('.') ||
        uri.host == AppEnvironment.productionSupabaseHost ||
        uri.host == 'bilhealth.com' ||
        uri.host.endsWith('.bilhealth.com')) {
      return false;
    }
    return value == uri.origin;
  }
}
