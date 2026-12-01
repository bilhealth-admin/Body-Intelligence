import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/retryable_auth_session.dart';

/// The initial notification is a snapshot. Use the live session for that
/// event so a replay cannot replace it. Subsequent notifications keep their
/// delivered owner, including a genuine A -> B -> A transition.
Session? communityOwnerEventSession(AuthState state, Session? current) =>
    state.event == AuthChangeEvent.initialSession ? current : state.session;

class CommunityOwnerOperationCancelled extends AuthException {
  const CommunityOwnerOperationCancelled()
    : super('Community operation owner changed');
}

/// One authenticated visit owns every continuation of a Community operation.
/// A delivered A -> B -> A transition still cancels the original A work.
/// This is a cancellation fence, not a substitute for server authorization.
class CommunityOwnerOperation {
  CommunityOwnerOperation._(
    this.client,
    this.ownerId,
    this._readOwner,
    this._isCurrentOwner,
    this._beforeDataSend,
    this._parent,
    this._retainSessionOnRetryableAuthReadError,
  ) {
    // A strict child of an opted-in read installs its own strict observer.
    // An opted-in child can never relax its strict parent's cancellation.
    if (_parent != null &&
        (!_parent._retainSessionOnRetryableAuthReadError ||
            _retainSessionOnRetryableAuthReadError)) {
      return;
    }
    var deliveredOwner = client.auth.currentUser?.id;
    _auth = client.auth.onAuthStateChange.listen(
      (state) {
        final next = communityOwnerEventSession(
          state,
          client.auth.currentSession,
        )?.user.id;
        if (next != deliveredOwner) {
          _cancelled = true;
        }
        deliveredOwner = next;
      },
      onError: (Object error, StackTrace _) {
        if (_retainSessionOnRetryableAuthReadError &&
            deliveredOwner == ownerId &&
            isCurrent &&
            isSameOwnerRetryableAuthReadFailure(
              error,
              auth: client.auth,
              previousOwnerId: ownerId,
            )) {
          return;
        }
        _cancelled = true;
      },
    );
  }

  final SupabaseClient client;
  final String? ownerId;
  final String? Function() _readOwner;
  final bool Function()? _isCurrentOwner;
  final Future<void> Function()? _beforeDataSend;
  final CommunityOwnerOperation? _parent;
  final bool _retainSessionOnRetryableAuthReadError;
  StreamSubscription<AuthState>? _auth;
  bool _cancelled = false;
  static final Object _zoneKey = Object();

  bool get isCurrent {
    if (_cancelled ||
        _parent?.isCurrent == false ||
        _isCurrentOwner?.call() == false) {
      return false;
    }
    try {
      return _readOwner() == ownerId;
    } on AuthException {
      return false;
    }
  }

  void check() {
    if (!isCurrent) {
      throw const CommunityOwnerOperationCancelled();
    }
  }

  /// A cache refresh may outlive the initial cached read. Give that read its
  /// own auth observer while retaining the captured owner and current visit.
  /// Other zone values remain intact; this never changes SDK authorization.
  static Future<T> runIndependentRead<T>({
    required SupabaseClient client,
    required String ownerId,
    required String? Function() readOwner,
    required bool Function() isCurrentOwner,
    required Future<T> Function(CommunityOwnerOperation operation) action,
  }) => runZoned(
    () => run(
      client: client,
      ownerId: ownerId,
      readOwner: readOwner,
      isCurrentOwner: isCurrentOwner,
      action: action,
    ),
    zoneValues: {_zoneKey: null},
  );

  static void checkCurrent() {
    (Zone.current[_zoneKey] as CommunityOwnerOperation?)?.check();
  }

  /// Optional local readback runs after SDK token resolution. The common
  /// owner-only path stays synchronous. Authentication transport never calls
  /// this hook; validators must read local state, not send another request.
  static Future<void>? checkBeforeDataSend() {
    final operation = Zone.current[_zoneKey] as CommunityOwnerOperation?;
    operation?.check();
    if (operation == null || !operation._hasDataSendValidation) return null;
    return operation._validateDataSend();
  }

  bool get _hasDataSendValidation =>
      _beforeDataSend != null || _parent?._hasDataSendValidation == true;

  Future<void> _validateDataSend() async {
    check();
    if (_parent?._hasDataSendValidation == true) {
      await _parent!._validateDataSend();
      check();
    }
    final validate = _beforeDataSend;
    if (validate != null) {
      await validate();
      check();
    }
  }

  /// Nested calls retain both the parent and their own lifetime predicates.
  /// Closing an editor must still cancel its work while its feed stays open.
  /// Without an editor, the repository captures its own session before
  /// the first await. Null only represents an unauthenticated injected store;
  /// real RPC authorization and services still require an authenticated owner.
  static Future<T> run<T>({
    required SupabaseClient client,
    required String? ownerId,
    required Future<T> Function(CommunityOwnerOperation operation) action,
    String? Function()? readOwner,
    bool Function()? isCurrentOwner,
    Future<void> Function()? beforeDataSend,
    // Metadata reads only. The default remains strict for every other caller.
    bool retainSessionOnRetryableAuthReadError = false,
  }) {
    final parent = Zone.current[_zoneKey] as CommunityOwnerOperation?;
    if (parent != null) {
      parent.check();
      if (!identical(client, parent.client) || ownerId != parent.ownerId) {
        throw const CommunityOwnerOperationCancelled();
      }
      if (isCurrentOwner?.call() == false) {
        throw const CommunityOwnerOperationCancelled();
      }
    }
    final operation = CommunityOwnerOperation._(
      client,
      ownerId,
      readOwner ?? parent?._readOwner ?? () => client.auth.currentUser?.id,
      isCurrentOwner,
      beforeDataSend,
      parent,
      retainSessionOnRetryableAuthReadError,
    );
    return runZoned(() async {
      try {
        operation.check();
        final value = await action(operation);
        operation.check();
        return value;
      } finally {
        operation._cancelled = true;
        // Disposing the observer is synchronous from the operation's point of
        // view. Awaiting a root-zone stream cancellation can strand fake-clock
        // widget tests, and is not needed to fence callbacks after completion.
        unawaited(operation._auth?.cancel());
      }
    }, zoneValues: {_zoneKey: operation});
  }
}
