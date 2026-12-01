import '../../../app/environment/app_environment.dart';

final class RecipeShareConfiguration {
  const RecipeShareConfiguration._(this.webOrigin, this.backendOrigin);

  final Uri webOrigin;
  final Uri backendOrigin;

  static final current = RecipeShareConfiguration.isolated(
    enabled: const bool.fromEnvironment('BIL_RECIPE_SHARE_QA'),
    isIsolatedProfile:
        AppEnvironment.profile == EnvironmentProfile.testing ||
        AppEnvironment.profile == EnvironmentProfile.staging,
    installedBackend: AppEnvironment.supabaseUrl,
    expectedBackend: const String.fromEnvironment(
      'BIL_RECIPE_SHARE_QA_BACKEND_ORIGIN',
    ),
    previewOrigin: const String.fromEnvironment(
      'BIL_RECIPE_SHARE_QA_WEB_ORIGIN',
    ),
  );

  static RecipeShareConfiguration? isolated({
    required bool enabled,
    required bool isIsolatedProfile,
    required String installedBackend,
    required String expectedBackend,
    required String previewOrigin,
  }) {
    if (!enabled ||
        !isIsolatedProfile ||
        installedBackend != _qaBackendOrigin ||
        expectedBackend != _qaBackendOrigin) {
      return null;
    }
    final web = _isolatedWebOrigin(previewOrigin);
    if (web == null) return null;
    return RecipeShareConfiguration._(web, Uri.parse(_qaBackendOrigin));
  }

  static Uri? _isolatedWebOrigin(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'https' ||
        !uri.hasAuthority ||
        !_hostName.hasMatch(uri.host) ||
        uri.host.endsWith('.') ||
        uri.hasPort ||
        uri.origin != raw ||
        uri.host == 'workers.dev' ||
        uri.host == 'pages.dev' ||
        _blockedWebDomains.any(
          (domain) => uri.host == domain || uri.host.endsWith('.$domain'),
        )) {
      return null;
    }
    return uri;
  }

  static const _qaBackendOrigin = 'https://tkwtnoycdelthnxwtpdo.supabase.co';
  static const _blockedWebDomains = {'bilhealth.com', 'supabase.co'};
  static final _hostName = RegExp(r'^[a-z0-9.-]+$');

  Uri get endpoint =>
      backendOrigin.replace(path: '/functions/v1/recipe-share-v1');
}

/// Capability is passed in navigation state, never in a GoRouter location.
final class RecipeShareLink {
  const RecipeShareLink._(this.token);

  static const pagePath = '/nutrition/recipes/shared';
  static const _hostLabel = 'recipe-share';
  static final _tokenPattern = RegExp(r'^[A-Za-z0-9_-]{43}$');

  final String token;

  static RecipeShareLink? fromToken(String raw) =>
      _tokenPattern.hasMatch(raw) && raw.length == 43
      ? RecipeShareLink._(raw)
      : null;

  static RecipeShareLink? parse(
    Uri uri,
    RecipeShareConfiguration configuration,
  ) {
    if (uri.hasQuery ||
        uri.hasFragment ||
        uri.authority.contains('@') ||
        uri.toString().length > 512) {
      return null;
    }
    final web =
        uri.scheme == 'https' &&
        uri.hasAuthority &&
        uri.host.isNotEmpty &&
        uri.origin == configuration.webOrigin.origin;
    // A recipe link is a bearer capability. An unverified custom scheme can
    // dispatch it to a different installed application.
    if (!web) return null;
    const prefix = '/$_hostLabel/';
    if (!uri.path.startsWith(prefix)) return null;
    return fromToken(uri.path.substring(prefix.length));
  }

  Uri url(RecipeShareConfiguration configuration) =>
      configuration.webOrigin.replace(pathSegments: [_hostLabel, token]);
}
