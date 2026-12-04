import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final appLockControllerProvider = Provider<AppLockController>((ref) {
  final lock = AppLockController(MethodChannelAppLock(), LocalAppLockStore());
  ref.onDispose(lock.dispose);
  return lock;
});

@immutable
class AppLockPrompt {
  const AppLockPrompt({
    required this.title,
    required this.reason,
    required this.credentialLabel,
  });

  final String title;
  final String reason;
  final String credentialLabel;
}

abstract interface class AppLockPlatform {
  bool get supported;
  Future<bool> available();
  Future<bool> credentialUsesSeparateActivity();
  Future<AppLockProof> authenticate(AppLockPrompt prompt);
  Future<void> setRecentsPrivacy(bool enabled);
}

typedef AppLockProof = ({bool approved, bool separateCredentialActivity});

class MethodChannelAppLock implements AppLockPlatform {
  static const _channel = MethodChannel('bil/app_lock');

  @override
  bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  @override
  Future<bool> available() async =>
      await _channel.invokeMethod<bool>('available') == true;

  @override
  Future<bool> credentialUsesSeparateActivity() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel
              .invokeMethod<bool>('credentialUsesSeparateActivity')
              .timeout(const Duration(seconds: 2)) ==
          true;
    } on Object {
      return false;
    }
  }

  @override
  Future<AppLockProof> authenticate(AppLockPrompt prompt) async {
    final result = await _channel.invokeMethod<Object?>('authenticate', {
      'title': prompt.title,
      'reason': prompt.reason,
      'credentialLabel': prompt.credentialLabel,
    });
    if (result case {
      'approved': final bool approved,
      'separateCredentialActivity': final bool separate,
    } when defaultTargetPlatform == TargetPlatform.android) {
      return (
        approved: approved,
        separateCredentialActivity: approved && separate,
      );
    }
    // iOS and a legacy boolean reply have no authority to survive a pause.
    return (approved: result == true, separateCredentialActivity: false);
  }

  @override
  Future<void> setRecentsPrivacy(bool enabled) =>
      _channel.invokeMethod<void>('setRecentsPrivacy', enabled);
}

typedef AppLockPreferences = ({bool enabled, bool hideRecents});

const defaultAppLockPreferences = (enabled: false, hideRecents: true);

abstract interface class AppLockStore {
  Future<AppLockPreferences> read();
  Future<void> write(AppLockPreferences preferences);
}

class LocalAppLockStore implements AppLockStore {
  late final _preferences = SharedPreferencesAsync();
  static const _key = 'privacy.appLock.v1';

  @override
  Future<AppLockPreferences> read() async {
    final raw = await _preferences.getString(_key);
    if (raw == null) return defaultAppLockPreferences;
    final decoded = jsonDecode(raw);
    if (decoded case {
      'enabled': final bool enabled,
      'recents': final bool hide,
    }) {
      return (enabled: enabled, hideRecents: hide);
    }
    throw const FormatException('Invalid local app-lock preferences');
  }

  @override
  Future<void> write(AppLockPreferences preferences) async {
    await _preferences.setString(
      _key,
      jsonEncode({
        'enabled': preferences.enabled,
        'recents': preferences.hideRecents,
      }),
    );
    if (await read() != preferences) {
      throw StateError('Local app-lock preferences did not persist');
    }
  }
}

enum AppLockNotice { unavailable, denied, storage }

class _SeparateCredentialActivity {
  _SeparateCredentialActivity(this.epoch);

  int epoch;
  Completer<void>? resume;
}

class AppLockController extends ChangeNotifier {
  AppLockController(this._platform, this._store) {
    if (supported) {
      unawaited(_load());
    } else {
      _loading = false;
    }
  }

  final AppLockPlatform _platform;
  final AppLockStore _store;
  AppLockPreferences _preferences = defaultAppLockPreferences;
  bool _loading = true;
  bool _configurationError = false;
  bool _settingsAvailable = false;
  bool _busy = false;
  bool _foreground = true;
  bool _locked = true;
  bool _ownerKnown = false;
  bool _disposed = false;
  String? _owner;
  int _accessEpoch = 0;
  _SeparateCredentialActivity? _credentialActivity;
  VoidCallback? _pendingExternalIntent;
  bool _deliveryScheduled = false;
  AppLockNotice? _notice;

  bool get supported => _platform.supported;
  bool get settingsAvailable => _settingsAvailable;
  bool get loading => _loading;
  bool get configurationError => _configurationError;
  bool get busy => _busy;
  bool get enabled => _preferences.enabled;
  bool get hideRecents => _preferences.hideRecents;
  bool get blocksContent =>
      _loading ||
      _configurationError ||
      (enabled && (_locked || !_ownerKnown || !_foreground));
  AppLockNotice? get notice => _notice;
  bool get canUnlock =>
      !_busy &&
      !_loading &&
      _foreground &&
      (_ownerKnown || _configurationError);
  bool get canChangeSettings =>
      _settingsAvailable &&
      !_busy &&
      _foreground &&
      _ownerKnown &&
      !blocksContent;

  Future<void> _load() async {
    try {
      final preferences = await _store.read();
      if (_disposed) return;
      _preferences = preferences;
      _configurationError = false;
      unawaited(_restoreRecentsPreference());
    } on Object {
      if (_disposed) return;
      _configurationError = true;
    }
    _loading = false;
    _changed();
  }

  Future<void> _restoreRecentsPreference() async {
    try {
      await _platform
          .setRecentsPrivacy(hideRecents)
          .timeout(const Duration(seconds: 3));
      if (!_settingsAvailable && !_disposed) {
        _settingsAvailable = true;
        _changed();
      }
    } on Object {
      // The existing Flutter recents shield still applies its safe default.
    }
  }

  void setOwner({required bool known, String? owner}) {
    if (_ownerKnown == known && (!known || _owner == owner)) return;
    final previouslyKnown = _ownerKnown;
    _ownerKnown = known;
    _owner = known ? owner : null;
    _accessEpoch++;
    if (previouslyKnown || !known) {
      _locked = true;
      _notice = null;
      _pendingExternalIntent = null;
    }
    _changed();
  }

  void openExternalContent(VoidCallback open) {
    if (_disposed) return;
    if (!blocksContent && _foreground) {
      _pendingExternalIntent = null;
      open();
    } else {
      // Keep only the latest explicit content action and no durable history.
      _pendingExternalIntent = open;
    }
  }

  void lifecycle(AppLifecycleState state) {
    if (!supported || state == AppLifecycleState.inactive) return;
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (!foreground) {
      _locked = true;
      _accessEpoch++;
      _notice = null;
      final activity = _credentialActivity;
      if (activity != null &&
          activity.resume == null &&
          activity.epoch == _accessEpoch - 1) {
        activity.epoch = _accessEpoch;
        activity.resume = Completer<void>();
      }
    } else {
      final resume = _credentialActivity?.resume;
      if (resume != null && !resume.isCompleted) resume.complete();
    }
    _changed();
  }

  Future<void> unlock(AppLockPrompt prompt) async {
    if (_configurationError && !_loading) {
      _loading = true;
      _changed();
      await _load();
      return;
    }
    if (!enabled || !_locked) return;
    await _perform(prompt, (epoch) async {
      if (_accessIsCurrent(epoch)) _locked = false;
    });
  }

  Future<void> setEnabled(bool value, AppLockPrompt prompt) async {
    if (enabled == value || blocksContent) return;
    await _perform(prompt, (epoch) async {
      final previous = _preferences;
      final next = (enabled: value, hideRecents: hideRecents);
      // Enabling and disabling is local-device authorization. An owner change
      // during persistence still invalidates proof for opening routed content.
      await _store.write(next);
      if (!_accessIsCurrent(epoch)) {
        await _store.write(previous);
        return;
      }
      _preferences = next;
      _locked = false;
    });
  }

  Future<bool> setHideRecents(bool value) async {
    if (!supported || _busy || blocksContent || hideRecents == value) {
      return false;
    }
    _busy = true;
    _notice = null;
    _changed();
    try {
      await _platform
          .setRecentsPrivacy(value)
          .timeout(const Duration(seconds: 3));
      final next = (enabled: enabled, hideRecents: value);
      try {
        await _store.write(next);
      } on Object {
        if (!_disposed) _notice = AppLockNotice.storage;
        await _restoreRecentsPreference();
        return false;
      }
      if (!_disposed) _preferences = next;
      return true;
    } on Object {
      if (!_disposed) _notice = AppLockNotice.storage;
      return false;
    } finally {
      _busy = false;
      _changed();
    }
  }

  Future<void> _perform(
    AppLockPrompt prompt,
    Future<void> Function(int epoch) onAuthenticated,
  ) async {
    if (!supported || _loading || _busy || !_foreground || !_ownerKnown) return;
    var epoch = _accessEpoch;
    _busy = true;
    _notice = null;
    _changed();
    try {
      final available = await _platform.available().timeout(
        const Duration(seconds: 3),
      );
      if (!_accessIsCurrent(epoch)) return;
      if (!available) {
        _notice = AppLockNotice.unavailable;
        return;
      }
      final usesActivity = await _platform.credentialUsesSeparateActivity();
      if (!_accessIsCurrent(epoch)) return;
      if (usesActivity) {
        _credentialActivity = _SeparateCredentialActivity(epoch);
      }
      final result = await _platform
          .authenticate(prompt)
          .timeout(
            const Duration(minutes: 2),
            onTimeout: () =>
                (approved: false, separateCredentialActivity: false),
          );
      final activity = _credentialActivity;
      final resume = activity?.resume;
      if (result.separateCredentialActivity &&
          activity != null &&
          resume != null) {
        epoch = activity.epoch;
        await resume.future.timeout(const Duration(seconds: 4));
      }
      if (!_accessIsCurrent(epoch)) return;
      if (!result.approved) {
        _notice = AppLockNotice.denied;
        return;
      }
      try {
        await onAuthenticated(epoch);
      } on Object {
        if (_accessIsCurrent(epoch)) _notice = AppLockNotice.storage;
      }
    } on Object {
      if (_accessIsCurrent(epoch)) _notice = AppLockNotice.unavailable;
    } finally {
      _credentialActivity = null;
      _busy = false;
      _changed();
    }
  }

  bool _accessIsCurrent(int epoch) =>
      !_disposed && _ownerKnown && _foreground && epoch == _accessEpoch;

  void _changed() {
    if (_disposed) return;
    notifyListeners();
    if (_deliveryScheduled ||
        _pendingExternalIntent == null ||
        blocksContent ||
        !_foreground) {
      return;
    }
    _deliveryScheduled = true;
    scheduleMicrotask(() {
      _deliveryScheduled = false;
      if (_disposed || blocksContent || !_foreground) return;
      final open = _pendingExternalIntent;
      _pendingExternalIntent = null;
      open?.call();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _pendingExternalIntent = null;
    super.dispose();
  }
}
