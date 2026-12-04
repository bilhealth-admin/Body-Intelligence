import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../commerce/presentation/app_purchase_presentation_routes.dart';
import '../../commerce/providers/commerce_providers.dart';
import '../providers/ad_providers.dart';
import '../services/admob_ump_consent_gate.dart';

/// Starts Google's mobile UMP flow automatically for the current eligible
/// account after Flutter's first frame.
///
/// BIL does not persist a second advertising opt-in or age confirmation. The
/// audience is the current server-verified adult Free account; Premium and
/// Guest never enter UMP for ad delivery. Account identity is part of the
/// refresh signature so a logout or account switch cannot carry eligibility
/// from the previous session.
class BilMobileUmpBootstrap extends ConsumerStatefulWidget {
  const BilMobileUmpBootstrap({
    required this.child,
    super.key,
    this.coordinator,
    this.enabled,
    this.audienceEligible,
    this.accountKey,
  });

  final Widget child;
  final UmpConsentCoordinator? coordinator;

  @visibleForTesting
  final bool? enabled;

  @visibleForTesting
  final bool? audienceEligible;

  @visibleForTesting
  final String? accountKey;

  @override
  ConsumerState<BilMobileUmpBootstrap> createState() =>
      _BilMobileUmpBootstrapState();
}

class _BilMobileUmpBootstrapState extends ConsumerState<BilMobileUmpBootstrap>
    with WidgetsBindingObserver {
  String? _lastSignature;
  int _generation = 0;
  bool _scheduledForSignature = false;
  bool _retryFrameScheduled = false;

  late final bool _waitForIosForeground =
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool _refreshInFlight = false;
  bool _iosNeedsAuthorizationRetry = false;
  bool _iosWasInBackground = false;
  int _iosForegroundVisit = 0;

  bool get _canStartRefresh =>
      !_waitForIosForeground ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  bool get _canPresentRefresh =>
      _canStartRefresh && !bilStorePresentationRouteObserver.blocked;

  @override
  void initState() {
    super.initState();
    if (_waitForIosForeground) WidgetsBinding.instance.addObserver(this);
    bilStorePresentationRouteObserver.changed.addListener(
      _retryWhenPresentable,
    );
  }

  @override
  void dispose() {
    bilStorePresentationRouteObserver.changed.removeListener(
      _retryWhenPresentable,
    );
    if (_waitForIosForeground) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _retryWhenPresentable() {
    if (!mounted ||
        _retryFrameScheduled ||
        _scheduledForSignature ||
        _refreshInFlight ||
        !_canPresentRefresh) {
      return;
    }
    _retryFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _retryFrameScheduled = false;
      if (mounted &&
          !_scheduledForSignature &&
          !_refreshInFlight &&
          _canPresentRefresh) {
        setState(() {});
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _iosWasInBackground = true;
        break;
      case AppLifecycleState.inactive:
        // Apple’s permission sheet can cause inactive/resumed transitions.
        // Treat those differently from leaving and reopening the app.
        break;
      case AppLifecycleState.resumed:
        if (_iosWasInBackground) {
          _iosWasInBackground = false;
          ++_iosForegroundVisit;
          if (_iosNeedsAuthorizationRetry) _scheduledForSignature = false;
        }
        _retryWhenPresentable();
    }
  }

  void _scheduleRefresh({
    required bool enabled,
    required bool audienceEligible,
    required String? accountKey,
  }) {
    final signature = '$enabled|$audienceEligible|${accountKey ?? '-'}';
    if (_lastSignature != signature) {
      _lastSignature = signature;
      ++_generation;
      _scheduledForSignature = false;
      _iosNeedsAuthorizationRetry = false;
    }
    if (_scheduledForSignature || !_canPresentRefresh || _refreshInFlight) {
      return;
    }
    _scheduledForSignature = true;
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation) return;
      if (!_canPresentRefresh || _refreshInFlight) {
        _scheduledForSignature = false;
        return;
      }
      unawaited(
        _refreshIfEligible(
          enabled: enabled,
          audienceEligible: audienceEligible,
          accountKey: accountKey,
          generation: generation,
        ),
      );
    });
  }

  Future<void> _refreshIfEligible({
    required bool enabled,
    required bool audienceEligible,
    required String? accountKey,
    required int generation,
  }) async {
    if (!enabled || !audienceEligible || accountKey == null) return;
    var deferredByModal = false;
    bool stillEligible() {
      if (!mounted || generation != _generation) return false;
      if (bilStorePresentationRouteObserver.blocked) deferredByModal = true;
      return !deferredByModal &&
          (widget.enabled ??
              (_coordinator.isApplicable &&
                  ref.read(contextualAdGatewayProvider).isConfigured)) &&
          (widget.audienceEligible ??
              ref.read(registeredAdultFreeAdAudienceProvider)) &&
          (widget.accountKey ??
                  ref.read(verifiedEntitlementOwnerProvider).asData?.value) ==
              accountKey;
    }

    if (!stillEligible()) {
      if (deferredByModal) _scheduledForSignature = false;
      return;
    }
    final foregroundVisit = _iosForegroundVisit;
    _refreshInFlight = true;
    try {
      final authorization = ref.read(iosAdSdkPrivacyProvider);
      final allowed = await authorization.requestAuthorizationIfNeeded(
        stillEligible: stillEligible,
      );
      if (!stillEligible()) return;
      if (!allowed) {
        if (_waitForIosForeground) {
          _iosNeedsAuthorizationRetry = true;
          if (_iosForegroundVisit != foregroundVisit) {
            _scheduledForSignature = false;
          }
        }
        return;
      }
      _iosNeedsAuthorizationRetry = false;
      if (!_canStartRefresh) {
        // The system may return a decision before Flutter regains focus.
        // Apple has stored the decision; resume will read it before UMP.
        _scheduledForSignature = false;
        return;
      }
      await _coordinator.refresh(force: true, stillEligible: stillEligible);
    } on Object {
      // UMP itself remains fail closed. Startup never turns a platform or
      // network failure into permission to request an ad.
    } finally {
      _refreshInFlight = false;
      if (deferredByModal && generation == _generation) {
        _scheduledForSignature = false;
      }
      _retryWhenPresentable();
    }
  }

  UmpConsentCoordinator get _coordinator =>
      widget.coordinator ?? AdMobUmpConsentGate.instance;

  @override
  Widget build(BuildContext context) {
    final enabled =
        widget.enabled ??
        (_coordinator.isApplicable &&
            ref.watch(contextualAdGatewayProvider).isConfigured);
    final owner = ref.watch(verifiedEntitlementOwnerProvider);
    final accountKey = widget.accountKey ?? owner.asData?.value;
    final bool audienceEligible =
        widget.audienceEligible ??
        ref.watch(registeredAdultFreeAdAudienceProvider);
    _scheduleRefresh(
      enabled: enabled,
      audienceEligible: audienceEligible,
      accountKey: accountKey,
    );
    return widget.child;
  }
}
