import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

typedef BilNotificationOwnerEvent = ({String? owner, bool initial});
typedef BilCommunityNotificationOpen =
    void Function(String route, String owner, {required bool coldHome});
typedef _PendingTap = ({String target, bool verified});

/// A legacy push contains a route but no client-verifiable recipient. Keep it
/// within the same locally observed account and let startup settle first.
final class BilCommunityNotificationStartupGate {
  BilCommunityNotificationStartupGate({
    required this.router,
    required this.readOwner,
    required this.ownerEvents,
    required this.navigate,
    this.verifyAndNavigate,
  });

  final GoRouter router;
  final String? Function() readOwner;
  final Stream<BilNotificationOwnerEvent> Function() ownerEvents;
  final BilCommunityNotificationOpen navigate;
  final BilCommunityNotificationOpen? verifyAndNavigate;

  _PendingTap? _pendingTap;
  String? _pendingOwner;
  String? _approvedStartupPath;
  StreamSubscription<BilNotificationOwnerEvent>? _ownerSubscription;
  int _generation = 0;

  static bool handles(String route) {
    final path = Uri.tryParse(route)?.path;
    return path != null &&
        (path == '/community' || path.startsWith('/community/')) &&
        path != '/community/invite' &&
        !path.startsWith('/community/invite/');
  }

  static const _accountPaths = {
    '/account-gateway',
    '/account-data-conflict',
    '/auth-callback',
    '/login',
    '/onboarding',
    '/register',
    '/reset-password',
    '/reviewer-login',
    '/verify-email',
  };

  // The declarative route still denotes the account/startup flow when an
  // unrelated page sits above it. A notification must not skip that flow.
  String? get _basePath {
    final state = router.routerDelegate.currentConfiguration;
    return state.matches.isEmpty ? null : state.uri.path;
  }

  bool canNavigateFor(String owner) {
    final path = _basePath;
    return path != null &&
        path != '/startup' &&
        !_accountPaths.contains(path) &&
        readOwner() == owner;
  }

  void open(String route) {
    if (!handles(route)) return;
    _open((target: route, verified: false));
  }

  void openVerified(String outboxId) {
    _open((target: outboxId, verified: true));
  }

  void _dispatch(_PendingTap tap, String owner, {required bool coldHome}) {
    final open = tap.verified ? verifyAndNavigate : navigate;
    open?.call(tap.target, owner, coldHome: coldHome);
  }

  void _open(_PendingTap tap) {
    final path = _basePath;
    final owner = readOwner();
    if (_accountPaths.contains(path)) return;
    if (path != null && path != '/startup') {
      if (_pendingTap != null) cancel();
      if (owner != null) _dispatch(tap, owner, coldHome: false);
      return;
    }

    // Keep the latest explicit tap while the original launch is unresolved.
    if (_pendingTap != null) {
      if (owner == _pendingOwner) _pendingTap = tap;
      return;
    }
    _pendingTap = tap;
    _pendingOwner = owner;
    router.routerDelegate.addListener(_startupRouteChanged);
    _ownerSubscription = ownerEvents().listen((event) {
      if (_pendingOwner == null && event.initial && event.owner != null) {
        _pendingOwner = event.owner;
      } else if (_pendingOwner == null || event.owner != _pendingOwner) {
        cancel();
      }
    }, onError: (Object _, StackTrace _) => cancel());
  }

  /// Called by the actual startup decision. A different external action can
  /// also display Home, which does not prove that account setup finished.
  void approveStartupDestination(String location, String? owner) {
    if (_pendingTap == null) return;
    final path = Uri.tryParse(location)?.path;
    if (owner == null ||
        owner != _pendingOwner ||
        (path != '/dashboard' && path != '/daily-check-in')) {
      cancel();
      return;
    }
    _approvedStartupPath = path;
  }

  void _startupRouteChanged() {
    final path = _basePath;
    if (path == null || path == '/startup') return;
    if (path != _approvedStartupPath) {
      cancel();
      return;
    }
    router.routerDelegate.removeListener(_startupRouteChanged);
    final generation = _generation;
    // Wait for the settled route to mount before changing its Navigator.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (generation != _generation) return;
      final tap = _pendingTap;
      final owner = _pendingOwner;
      cancel();
      if (tap != null &&
          owner != null &&
          owner == readOwner() &&
          path == _basePath) {
        _dispatch(tap, owner, coldHome: path == '/dashboard');
      }
    });
  }

  void cancel() {
    _generation++;
    router.routerDelegate.removeListener(_startupRouteChanged);
    unawaited(_ownerSubscription?.cancel());
    _ownerSubscription = null;
    _pendingTap = null;
    _pendingOwner = null;
    _approvedStartupPath = null;
  }
}
