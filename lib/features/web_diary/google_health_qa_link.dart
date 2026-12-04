import 'dart:convert';

import '../../app/environment/app_environment.dart';
import '../cloud_platform/services/web_diary_configuration.dart';

enum GoogleHealthQaStatus {
  notConnected,
  awaitingFirstSync,
  connected,
  needsConsent,
  accountNotLinked,
  disconnectPending,
  unavailable,
}

typedef GoogleHealthQaSession = ({String ownerId, String accessToken});
typedef GoogleHealthQaSend =
    Future<Map<String, Object?>> Function(
      String action,
      Map<String, Object?> body,
      String accessToken,
    );

final class GoogleHealthQaConfiguration {
  const GoogleHealthQaConfiguration._(this.pageOrigin, this.backendOrigin);

  static GoogleHealthQaConfiguration? fromEnvironment() => permit(
    optedIn: const bool.fromEnvironment('BIL_GOOGLE_HEALTH_QA'),
    profile: AppEnvironment.profile,
    page: Uri.base,
    pageOrigin: const String.fromEnvironment('BIL_GOOGLE_HEALTH_QA_WEB_ORIGIN'),
    backendOrigin: AppEnvironment.supabaseUrl,
    expectedBackend: const String.fromEnvironment(
      'BIL_GOOGLE_HEALTH_QA_BACKEND_ORIGIN',
    ),
  );

  static GoogleHealthQaConfiguration? permit({
    required bool optedIn,
    required EnvironmentProfile profile,
    required Uri page,
    required String pageOrigin,
    required String backendOrigin,
    required String expectedBackend,
  }) {
    if (!WebDiaryConfiguration.permits(
      optedIn: optedIn,
      profile: profile,
      page: page,
      approvedPage: pageOrigin,
      backend: backendOrigin,
      approvedBackend: expectedBackend,
    )) {
      return null;
    }
    return GoogleHealthQaConfiguration._(pageOrigin, backendOrigin);
  }

  final String pageOrigin;
  final String backendOrigin;

  Uri get googleRedirect =>
      Uri.parse('$backendOrigin/functions/v1/google-health-activity/callback');
}

abstract interface class GoogleHealthQaTab {
  Future<GoogleHealthQaRelayMessage?> authorize({
    required Uri target,
    required String state,
    required String origin,
  });
  void close();
}

typedef GoogleHealthQaRelayMessage = ({String origin, String data});

final class GoogleHealthQaOutcome {
  const GoogleHealthQaOutcome(this.status, {this.stepCount});
  final GoogleHealthQaStatus status;
  final int? stepCount;
}

/// Keeps the browser session in the original QA tab across the Google visit.
final class GoogleHealthQaLink {
  GoogleHealthQaLink({
    required this.config,
    required this.ownerId,
    required this.session,
    required this.send,
  });

  final GoogleHealthQaConfiguration config;
  final String ownerId;
  final GoogleHealthQaSession? Function() session;
  final GoogleHealthQaSend send;

  GoogleHealthQaTab? _tab;
  bool _retired = false;

  GoogleHealthQaSession? get _current {
    final current = session();
    return !_retired &&
            current?.ownerId == ownerId &&
            current!.accessToken.isNotEmpty
        ? current
        : null;
  }

  void retire() {
    _retired = true;
    cancelAuthorization();
  }

  void cancelAuthorization() {
    _tab?.close();
    _tab = null;
  }

  Future<GoogleHealthQaStatus> status() async {
    final body = await _request('status', const {});
    return _status(body);
  }

  Future<GoogleHealthQaStatus> connect(GoogleHealthQaTab tab) async {
    if (_tab != null || _current == null) {
      tab.close();
      return GoogleHealthQaStatus.unavailable;
    }
    _tab = tab;
    try {
      final response = await _request('begin', const {'userConsented': true});
      final url = response?['url'];
      final target = url is String && url.length <= 8192
          ? Uri.tryParse(url)
          : null;
      final state = target == null ? null : _oauthState(target);
      if (target == null ||
          state == null ||
          _current == null ||
          !identical(_tab, tab)) {
        return GoogleHealthQaStatus.unavailable;
      }
      final returned = await tab.authorize(
        target: target,
        state: state,
        origin: config.pageOrigin,
      );
      if (_current == null || !identical(_tab, tab)) {
        return GoogleHealthQaStatus.unavailable;
      }
      final payload = _relayPayload(returned, state);
      if (payload == null) return GoogleHealthQaStatus.unavailable;
      return _status(await _request('complete', payload));
    } on Object {
      return GoogleHealthQaStatus.unavailable;
    } finally {
      if (identical(_tab, tab)) cancelAuthorization();
    }
  }

  Future<GoogleHealthQaOutcome> pull(DateTime now) async {
    // The endpoint accepts millisecond UTC precision and checks its own clock.
    final end = DateTime.fromMillisecondsSinceEpoch(
      (now.millisecondsSinceEpoch ~/ 1000 - 1) * 1000,
      isUtc: true,
    );
    final body = await _request('pull', {
      'startAt': end.subtract(const Duration(days: 1)).toIso8601String(),
      'endAt': end.toIso8601String(),
    });
    final snapshot = body?['snapshot'];
    if (snapshot is! Map || snapshot['source'] != 'google-health-wearables') {
      return GoogleHealthQaOutcome(_status(body));
    }
    final intervals = snapshot['intervals'];
    if (intervals is! List || intervals.length > 2000) {
      return const GoogleHealthQaOutcome(GoogleHealthQaStatus.unavailable);
    }
    var steps = 0;
    for (final entry in intervals) {
      final count = entry is Map ? entry['count'] : null;
      if (count is! int || count < 0 || count > 1000000) {
        return const GoogleHealthQaOutcome(GoogleHealthQaStatus.unavailable);
      }
      steps += count;
    }
    return GoogleHealthQaOutcome(
      GoogleHealthQaStatus.connected,
      stepCount: steps,
    );
  }

  Future<GoogleHealthQaStatus> disconnect() async =>
      _status(await _request('disconnect', const {}));

  Future<Map<String, Object?>?> _request(
    String action,
    Map<String, Object?> body,
  ) async {
    final current = _current;
    if (current == null) return null;
    try {
      final value = await send(action, body, current.accessToken);
      return _current == null ? null : value;
    } on Object {
      return null;
    }
  }

  String? _oauthState(Uri url) {
    if (url.scheme != 'https' ||
        url.origin != 'https://accounts.google.com' ||
        url.path != '/o/oauth2/v2/auth' ||
        url.userInfo.isNotEmpty ||
        url.hasFragment) {
      return null;
    }
    final params = url.queryParametersAll;
    final states = params['state'];
    final scopes = params['scope'];
    final redirects = params['redirect_uri'];
    if (params['response_type']?.singleOrNull != 'code' ||
        params['code_challenge_method']?.singleOrNull != 'S256' ||
        states == null ||
        states.length != 1 ||
        !_state.hasMatch(states.single) ||
        scopes == null ||
        scopes.length != 1 ||
        scopes.single !=
            'https://www.googleapis.com/auth/googlehealth.activity_and_fitness.readonly' ||
        redirects == null ||
        redirects.length != 1 ||
        redirects.single != config.googleRedirect.toString()) {
      return null;
    }
    return states.single;
  }

  Map<String, Object?>? _relayPayload(
    GoogleHealthQaRelayMessage? message,
    String expectedState,
  ) {
    if (message == null ||
        message.origin != config.pageOrigin ||
        message.data.length > 6144) {
      return null;
    }
    final body = jsonDecode(message.data);
    if (body is! Map<String, Object?> ||
        body.length != 2 ||
        body['state'] != expectedState) {
      return null;
    }
    final code = body['code'];
    if (code is String && _code.hasMatch(code)) return body;
    if (body['error'] == 'access_denied') return body;
    return null;
  }

  static final _state = RegExp(r'^[A-Za-z0-9_-]{43}$');
  static final _code = RegExp(r'^[A-Za-z0-9._~/-]{1,4096}$');

  GoogleHealthQaStatus _status(Map<String, Object?>? body) {
    final code = body?['status'] ?? body?['error'];
    return GoogleHealthQaStatus.values.firstWhere(
      (status) => status.name == code,
      orElse: () => GoogleHealthQaStatus.unavailable,
    );
  }
}
