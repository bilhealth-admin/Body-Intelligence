import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../../app/environment/app_environment.dart';
import '../../../shared/consent/consent_presentation_queue.dart';
import 'admob_qa_configuration.dart';
import 'admob_qa_native_identity.dart';
import 'ios_no_idfa_ad_sdk_boundary.dart';

enum UmpConsentPhase { uninitialized, updating, ready, blocked, notApplicable }

enum UmpPrivacyOptionsRequirement { unknown, required, notRequired }

@immutable
final class UmpConsentSnapshot {
  const UmpConsentSnapshot({
    required this.phase,
    required this.canRequestAds,
    required this.privacyOptionsRequirement,
    this.failure,
  });

  const UmpConsentSnapshot.uninitialized()
    : this(
        phase: UmpConsentPhase.uninitialized,
        canRequestAds: false,
        privacyOptionsRequirement: UmpPrivacyOptionsRequirement.unknown,
      );

  final UmpConsentPhase phase;
  final bool canRequestAds;
  final UmpPrivacyOptionsRequirement privacyOptionsRequirement;
  final Object? failure;

  bool get privacyOptionsRequired =>
      privacyOptionsRequirement == UmpPrivacyOptionsRequirement.required;
}

abstract interface class UmpConsentCoordinator {
  bool get isApplicable;
  UmpConsentSnapshot get snapshot;

  Future<UmpConsentSnapshot> refresh({
    bool force = false,
    bool Function()? stillEligible,
  });

  /// Re-checks Google's live `canRequestAds` value immediately before an ad
  /// request. A cached ready snapshot is never sufficient at this boundary.
  Future<UmpConsentSnapshot> verifyCanRequestAds({
    bool Function()? stillEligible,
  });

  Future<UmpConsentSnapshot> showPrivacyOptions();
}

abstract interface class UmpPlatformBridge {
  Future<void> requestConsentInfoUpdate({bool Function()? stillEligible});

  Future<void> loadAndShowConsentFormIfRequired({
    bool Function()? stillEligible,
  });

  Future<bool> canRequestAds();

  Future<UmpPrivacyOptionsRequirement> getPrivacyOptionsRequirement();

  Future<void> showPrivacyOptionsForm();
}

/// Mobile, fail-closed gate around Google's User Messaging Platform.
///
/// Google UMP manages regional advertising consent. Apple ATT authorization
/// and the current registered adult Free account are separate prerequisites.
final class AdMobUmpConsentGate extends ChangeNotifier
    implements UmpConsentCoordinator {
  AdMobUmpConsentGate({
    required this.platform,
    required this.isApplicable,
    this.consentInfoTimeout = const Duration(seconds: 30),
    this.machineReadTimeout = const Duration(seconds: 10),
  }) : assert(consentInfoTimeout > Duration.zero),
       assert(machineReadTimeout > Duration.zero);

  static AdMobUmpConsentGate? _instance;

  static AdMobUmpConsentGate get instance => _instance ??= AdMobUmpConsentGate(
    // Production callers reach this bridge only after BIL's existing account
    // profile has resolved through the product-wide 18+ gate.
    platform: const GoogleMobileAdsUmpPlatformBridge(
      tagForUnderAgeOfConsent: false,
    ),
    isApplicable:
        !AppEnvironment.adMobQa.simulatesNoFill &&
        supportsPlatform(defaultTargetPlatform, isWeb: kIsWeb),
  );

  static bool supportsPlatform(TargetPlatform platform, {bool isWeb = false}) =>
      !isWeb &&
      (platform == TargetPlatform.android || platform == TargetPlatform.iOS);

  final UmpPlatformBridge platform;

  @override
  final bool isApplicable;

  /// Bounds the SDK callback used to refresh machine-owned consent metadata.
  /// The human consent form that may follow is deliberately not timed out.
  final Duration consentInfoTimeout;

  /// Bounds non-interactive UMP state reads. Human-owned forms remain awaited.
  final Duration machineReadTimeout;

  UmpConsentSnapshot _snapshot = const UmpConsentSnapshot.uninitialized();
  Future<UmpConsentSnapshot>? _inFlight;
  int _operationGeneration = 0;
  int _verificationGeneration = 0;

  @override
  UmpConsentSnapshot get snapshot => _snapshot;

  void _publish(UmpConsentSnapshot value) {
    _snapshot = value;
    notifyListeners();
  }

  @override
  Future<UmpConsentSnapshot> refresh({
    bool force = false,
    bool Function()? stillEligible,
  }) {
    if (stillEligible?.call() == false) {
      return Future.value(_ineligibleSnapshot());
    }
    if (!isApplicable) {
      const value = UmpConsentSnapshot(
        phase: UmpConsentPhase.notApplicable,
        canRequestAds: false,
        privacyOptionsRequirement: UmpPrivacyOptionsRequirement.unknown,
      );
      _publish(value);
      return Future.value(value);
    }
    final inFlight = _inFlight;
    if (inFlight != null) {
      return _awaitRefreshForAudience(
        inFlight,
        force: force,
        stillEligible: stillEligible,
      );
    }
    // Ready includes the legitimate user-denied state (`canRequestAds=false`),
    // so it remains cached. Blocked represents a transient machine failure and
    // must be retryable on the next eligible request without a settings detour.
    if (!force && _snapshot.phase == UmpConsentPhase.ready) {
      return Future.value(_snapshot);
    }
    return _scheduleConsentChange(() => _refresh(stillEligible));
  }

  Future<UmpConsentSnapshot> _awaitRefreshForAudience(
    Future<UmpConsentSnapshot> pending, {
    required bool force,
    required bool Function()? stillEligible,
  }) async {
    final value = await pending;
    if (stillEligible?.call() == false) return _ineligibleSnapshot();
    // A newly eligible account may have joined a refresh that belonged to
    // the previous account. Let the new account collect its own consent.
    if (value.failure is _UmpAudienceChanged) {
      return refresh(force: force, stillEligible: stillEligible);
    }
    return value;
  }

  UmpConsentSnapshot _ineligibleSnapshot() => UmpConsentSnapshot(
    phase: UmpConsentPhase.blocked,
    canRequestAds: false,
    privacyOptionsRequirement: _snapshot.privacyOptionsRequirement,
    failure: const _UmpAudienceChanged(),
  );

  Future<UmpConsentSnapshot> _refresh(bool Function()? stillEligible) async {
    try {
      _requireCurrentUmpAudience(stillEligible);
      // Google's guidance requires a fresh update once per process launch;
      // cached consent strings are never used as BIL's source of truth.
      await _machineCall(
        platform.requestConsentInfoUpdate(stillEligible: stillEligible),
        operation: 'requestConsentInfoUpdate',
        timeout: consentInfoTimeout,
      );
      // Never time out an interactive consent form. While it is visible,
      // `_inFlight` remains occupied so no refresh or privacy form can overlap.
      _requireCurrentUmpAudience(stillEligible);
      await platform.loadAndShowConsentFormIfRequired(
        stillEligible: stillEligible,
      );
      _requireCurrentUmpAudience(stillEligible);
      final privacyOptions = await _machineCall(
        platform.getPrivacyOptionsRequirement(),
        operation: 'getPrivacyOptionsRequirement',
        timeout: machineReadTimeout,
      );
      _requireCurrentUmpAudience(stillEligible);
      final canRequest = await _machineCall(
        platform.canRequestAds(),
        operation: 'canRequestAds',
        timeout: machineReadTimeout,
      );
      _requireCurrentUmpAudience(stillEligible);
      final value = UmpConsentSnapshot(
        phase: UmpConsentPhase.ready,
        canRequestAds: canRequest,
        privacyOptionsRequirement: privacyOptions,
      );
      _publish(value);
      return value;
    } on _UmpAudienceChanged {
      final value = _ineligibleSnapshot();
      _publish(value);
      return value;
    } on Object catch (error) {
      final value = UmpConsentSnapshot(
        phase: UmpConsentPhase.blocked,
        canRequestAds: false,
        privacyOptionsRequirement: UmpPrivacyOptionsRequirement.unknown,
        failure: error,
      );
      _publish(value);
      return value;
    }
  }

  @override
  Future<UmpConsentSnapshot> verifyCanRequestAds({
    bool Function()? stillEligible,
  }) async {
    final verificationGeneration = ++_verificationGeneration;
    final current = await refresh(stillEligible: stillEligible);
    if (stillEligible?.call() == false) return _ineligibleSnapshot();
    if (!isApplicable || current.phase != UmpConsentPhase.ready) {
      return current;
    }
    final generation = _operationGeneration;
    try {
      final canRequest = await _machineCall(
        platform.canRequestAds(),
        operation: 'canRequestAds',
        timeout: machineReadTimeout,
      );
      if (stillEligible?.call() == false) return _ineligibleSnapshot();
      if (generation != _operationGeneration) {
        final newer = await _supersedingOperationOrSnapshot();
        return stillEligible?.call() == false ? _ineligibleSnapshot() : newer;
      }
      if (verificationGeneration != _verificationGeneration) {
        return _staleVerificationSnapshot();
      }
      final value = UmpConsentSnapshot(
        phase: UmpConsentPhase.ready,
        canRequestAds: canRequest,
        privacyOptionsRequirement: current.privacyOptionsRequirement,
      );
      _publish(value);
      return value;
    } on Object catch (error) {
      if (stillEligible?.call() == false) return _ineligibleSnapshot();
      if (generation != _operationGeneration) {
        final newer = await _supersedingOperationOrSnapshot();
        return stillEligible?.call() == false ? _ineligibleSnapshot() : newer;
      }
      if (verificationGeneration != _verificationGeneration) {
        return _staleVerificationSnapshot();
      }
      final value = UmpConsentSnapshot(
        phase: UmpConsentPhase.blocked,
        canRequestAds: false,
        privacyOptionsRequirement: UmpPrivacyOptionsRequirement.unknown,
        failure: error,
      );
      _publish(value);
      return value;
    }
  }

  @override
  Future<UmpConsentSnapshot> showPrivacyOptions() {
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;
    if (!isApplicable || !_snapshot.privacyOptionsRequired) {
      return Future.value(_snapshot);
    }
    return _scheduleConsentChange(_showPrivacyOptions);
  }

  Future<UmpConsentSnapshot> _scheduleConsentChange(
    Future<UmpConsentSnapshot> Function() change,
  ) {
    final result = Completer<UmpConsentSnapshot>();
    final operation = result.future;
    _inFlight = operation;
    // Taking a re-consent request closes the previous ad grant immediately,
    // even while another privacy decision owns the presentation queue.
    _operationGeneration++;
    _publish(
      UmpConsentSnapshot(
        phase: UmpConsentPhase.updating,
        canRequestAds: false,
        privacyOptionsRequirement: _snapshot.privacyOptionsRequirement,
      ),
    );

    Future<UmpConsentSnapshot> present() async {
      try {
        return await bilConsentPresentationQueue.run(change);
      } finally {
        if (identical(_inFlight, operation)) _inFlight = null;
      }
    }

    result.complete(present());
    return operation;
  }

  Future<UmpConsentSnapshot> _showPrivacyOptions() async {
    try {
      // This form belongs to the user and must remain open for as long as the
      // user needs. Machine read limits apply only after the form completes.
      await platform.showPrivacyOptionsForm();
      final privacyOptions = await _machineCall(
        platform.getPrivacyOptionsRequirement(),
        operation: 'getPrivacyOptionsRequirement',
        timeout: machineReadTimeout,
      );
      final canRequest = await _machineCall(
        platform.canRequestAds(),
        operation: 'canRequestAds',
        timeout: machineReadTimeout,
      );
      final value = UmpConsentSnapshot(
        phase: UmpConsentPhase.ready,
        canRequestAds: canRequest,
        privacyOptionsRequirement: privacyOptions,
      );
      _publish(value);
      return value;
    } on Object catch (error) {
      final value = UmpConsentSnapshot(
        phase: UmpConsentPhase.blocked,
        canRequestAds: false,
        privacyOptionsRequirement: UmpPrivacyOptionsRequirement.unknown,
        failure: error,
      );
      _publish(value);
      return value;
    }
  }

  Future<T> _machineCall<T>(
    Future<T> future, {
    required String operation,
    required Duration timeout,
  }) => future.timeout(
    timeout,
    onTimeout: () => throw TimeoutException(
      'UMP machine operation timed out: $operation',
      timeout,
    ),
  );

  Future<UmpConsentSnapshot> _supersedingOperationOrSnapshot() {
    final inFlight = _inFlight;
    return inFlight ?? Future.value(_snapshot);
  }

  UmpConsentSnapshot _staleVerificationSnapshot() {
    final current = _snapshot;
    if (!current.canRequestAds) return current;
    // A newer live verification is authoritative. Until it publishes, an older
    // caller must not inherit the previously cached grant and start an ad load.
    return UmpConsentSnapshot(
      phase: current.phase,
      canRequestAds: false,
      privacyOptionsRequirement: current.privacyOptionsRequirement,
      failure: current.failure,
    );
  }
}

final class _UmpAudienceChanged implements Exception {
  const _UmpAudienceChanged();
}

void _requireCurrentUmpAudience(bool Function()? stillEligible) {
  if (stillEligible?.call() == false) throw const _UmpAudienceChanged();
}

final class UmpPlatformFailure implements Exception {
  const UmpPlatformFailure(this.operation, this.code, this.message);

  final String operation;
  final int code;
  final String message;

  @override
  String toString() => 'UmpPlatformFailure($operation, $code, $message)';
}

/// Thin adapter over google_mobile_ads 9.1.0. It contains no ad-request API.
final class GoogleMobileAdsUmpPlatformBridge implements UmpPlatformBridge {
  const GoogleMobileAdsUmpPlatformBridge({
    required this.tagForUnderAgeOfConsent,
    this.adSdkPrivacy = const IosAdSdkPrivacyBoundary(),
    this.adMobQa = AppEnvironment.adMobQa,
  });

  /// BIL invokes this bridge only for an eligible registered adult Free
  /// account. There is no separate advertising-age preference.
  final bool tagForUnderAgeOfConsent;
  final AdSdkPrivacyBoundary adSdkPrivacy;
  final AdMobQaConfiguration adMobQa;

  Future<bool> _permitsPlatformRequests() async {
    if (adMobQa.simulatesNoFill) return false;
    if (adMobQa.requested &&
        !await verifyAdMobQaNativeIdentity(configuration: adMobQa)) {
      return false;
    }
    return adSdkPrivacy.permitsSdkRequests();
  }

  Future<void> _requireNativePrivacy(String operation) async {
    if (!await _permitsPlatformRequests()) {
      throw UmpPlatformFailure(operation, -1, 'Ad privacy is unavailable.');
    }
  }

  @override
  Future<void> requestConsentInfoUpdate({
    bool Function()? stillEligible,
  }) async {
    _requireCurrentUmpAudience(stillEligible);
    await _requireNativePrivacy('requestConsentInfoUpdate');
    _requireCurrentUmpAudience(stillEligible);
    final debugGeography = switch (adMobQa.umpDebugRegion) {
      AdMobQaUmpRegion.eea => DebugGeography.debugGeographyEea,
      AdMobQaUmpRegion.regulatedUsState =>
        DebugGeography.debugGeographyRegulatedUsState,
      AdMobQaUmpRegion.other => DebugGeography.debugGeographyOther,
      null => null,
    };
    final completer = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(
        tagForUnderAgeOfConsent: tagForUnderAgeOfConsent,
        consentDebugSettings: debugGeography == null
            ? null
            : ConsentDebugSettings(
                debugGeography: debugGeography,
                testIdentifiers: [adMobQa.umpTestDeviceId],
              ),
      ),
      () => completer.complete(),
      (error) => completer.completeError(
        UmpPlatformFailure(
          'requestConsentInfoUpdate',
          error.errorCode,
          error.message,
        ),
      ),
    );
    return completer.future;
  }

  @override
  Future<void> loadAndShowConsentFormIfRequired({
    bool Function()? stillEligible,
  }) async {
    _requireCurrentUmpAudience(stillEligible);
    await _requireNativePrivacy('loadAndShowConsentFormIfRequired');
    _requireCurrentUmpAudience(stillEligible);
    final completer = Completer<void>();
    ConsentForm.loadAndShowConsentFormIfRequired((error) {
      if (error == null) {
        completer.complete();
      } else {
        completer.completeError(
          UmpPlatformFailure(
            'loadAndShowConsentFormIfRequired',
            error.errorCode,
            error.message,
          ),
        );
      }
    });
    return completer.future;
  }

  @override
  Future<bool> canRequestAds() async {
    if (!await _permitsPlatformRequests()) return false;
    return ConsentInformation.instance.canRequestAds();
  }

  @override
  Future<UmpPrivacyOptionsRequirement> getPrivacyOptionsRequirement() async {
    if (!await _permitsPlatformRequests()) {
      return UmpPrivacyOptionsRequirement.unknown;
    }
    final status = await ConsentInformation.instance
        .getPrivacyOptionsRequirementStatus();
    return switch (status) {
      PrivacyOptionsRequirementStatus.required =>
        UmpPrivacyOptionsRequirement.required,
      PrivacyOptionsRequirementStatus.notRequired =>
        UmpPrivacyOptionsRequirement.notRequired,
      PrivacyOptionsRequirementStatus.unknown =>
        UmpPrivacyOptionsRequirement.unknown,
    };
  }

  @override
  Future<void> showPrivacyOptionsForm() async {
    await _requireNativePrivacy('showPrivacyOptionsForm');
    final completer = Completer<void>();
    ConsentForm.showPrivacyOptionsForm((error) {
      if (error == null) {
        completer.complete();
      } else {
        completer.completeError(
          UmpPlatformFailure(
            'showPrivacyOptionsForm',
            error.errorCode,
            error.message,
          ),
        );
      }
    });
    return completer.future;
  }
}
