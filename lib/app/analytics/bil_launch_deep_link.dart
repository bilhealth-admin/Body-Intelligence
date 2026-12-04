import '../../features/notifications/domain/community_deep_link.dart';

/// Privacy-safe launch-link parsing. Only known routes and bounded campaign
/// fields survive; arbitrary redirect targets and health data are discarded.
final class BilLaunchDeepLink {
  const BilLaunchDeepLink({required this.route, required this.attribution});

  final String route;
  final Map<String, String> attribution;

  /// A coarse screen label for telemetry. A navigation target may include
  /// invitation tokens, content identifiers, or private query values.
  String get analyticsRoute {
    final uri = Uri.parse(route);
    final segments = uri.pathSegments;
    if (segments.length > 2 && segments.first == 'community') {
      return '/community/${segments[1]}';
    }
    return uri.path;
  }

  static const _routes = <String, String>{
    'plans': '/plans',
    'login': '/login',
    'register': '/register',
    'settings': '/settings',
    'notifications': '/notification-settings',
    'connected-health': '/connected-health',
    'privacy': '/legal/privacy',
  };
  static const _campaignKeys = <String>{
    'utm_source',
    'utm_medium',
    'utm_campaign',
    'utm_content',
  };

  static BilLaunchDeepLink? parse(Uri uri) {
    // URI parsing can succeed while decoding percent-encoded UTF-8 later
    // fails. External launch input must never throw into app startup.
    if (uri.toString().length > 8192) return null;
    try {
      return _parseBounded(uri);
    } on FormatException {
      return null;
    }
  }

  static BilLaunchDeepLink? _parseBounded(Uri uri) {
    if (uri.userInfo.isNotEmpty || uri.hasPort || uri.fragment.isNotEmpty) {
      return null;
    }
    final isCustom = uri.scheme.toLowerCase() == 'bil';
    final isWeb =
        uri.scheme.toLowerCase() == 'https' &&
        const {
          'bilhealth.com',
          'www.bilhealth.com',
        }.contains(uri.host.toLowerCase());
    if (!isCustom && !isWeb) return null;
    final segments = <String>[
      if (isCustom && uri.host.isNotEmpty) uri.host,
      ...uri.pathSegments,
    ].where((value) => value.isNotEmpty).toList(growable: false);
    if (segments.isEmpty) return null;
    final route = segments.length == 1
        ? _routes[segments.single.toLowerCase()]
        : null;
    // Public member invitations must be validated as HTTPS before any
    // legacy web-to-bil alias conversion (which would discard the host).
    final memberInvitation = isWeb && uri.path == '/download'
        ? CommunityDeepLink.routeFor(uri)
        : null;
    final normalizedRoute =
        memberInvitation ??
        route ??
        (isCustom
            ? CommunityDeepLink.routeFor(uri)
            : CommunityDeepLink.routeFor(
                Uri(
                  scheme: 'bil',
                  host: segments.first,
                  pathSegments: segments.skip(1),
                  queryParameters: uri.queryParameters.isEmpty
                      ? null
                      : uri.queryParameters,
                ),
              ));
    if (normalizedRoute == null) return null;

    final attribution = <String, String>{};
    for (final entry in uri.queryParameters.entries) {
      if (!_campaignKeys.contains(entry.key)) continue;
      final value = entry.value.trim();
      if (value.isEmpty || value.length > 80) continue;
      if (!RegExp(r'^[A-Za-z0-9._~-]+$').hasMatch(value)) continue;
      attribution[entry.key] = value;
    }
    return BilLaunchDeepLink(
      route: normalizedRoute,
      attribution: Map.unmodifiable(attribution),
    );
  }
}
