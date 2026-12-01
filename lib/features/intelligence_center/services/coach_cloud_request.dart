/// One logical cloud turn. It retains identity and accounting state only;
/// questions, health context and AI output are never stored here.
enum CoachCloudRequestState {
  notSubmitted,
  pending,
  settled,
  refunded,
  unknown,
}

class CoachCloudRequest {
  CoachCloudRequest({
    required this.requestId,
    this._isCurrent,
    this.usesEarnedGold = false,
    this.statusTimeout = const Duration(seconds: 8),
  });

  final String requestId;
  final bool usesEarnedGold;
  final Duration statusTimeout;
  final bool Function()? _isCurrent;
  bool _submitted = false;
  Future<Object?> Function()? _readReceipt;
  Future<CoachCloudRequestState>? _checking;

  bool get submitted => _submitted;
  bool get isCurrent => _isCurrent?.call() ?? true;

  /// Admission is synchronous, so two callers cannot start the same turn.
  bool beginSubmission({required Future<Object?> Function() readReceipt}) {
    if (_submitted || !isCurrent) return false;
    _submitted = true;
    _readReceipt = readReceipt;
    return true;
  }

  Future<CoachCloudRequestState> reconcile() {
    if (!isCurrent) return Future.value(CoachCloudRequestState.unknown);
    if (!_submitted) return Future.value(CoachCloudRequestState.notSubmitted);
    return _checking ??= _readState().whenComplete(() => _checking = null);
  }

  Future<CoachCloudRequestState> _readState() async {
    try {
      final read = _readReceipt;
      if (read == null) return CoachCloudRequestState.unknown;
      final raw = await read().timeout(statusTimeout);
      if (!isCurrent ||
          raw is! Map ||
          raw['request_id'] != requestId ||
          raw['capability'] != 'text') {
        return CoachCloudRequestState.unknown;
      }
      final goldFunding = raw['coach_gold_funding_v1'];
      final gold = raw['credit_gold_actual'];
      if ((goldFunding != null && goldFunding is! bool) ||
          (goldFunding != true && gold != null)) {
        return CoachCloudRequestState.unknown;
      }
      // Reserved rows only hold funds; their final Gold allocation is unset.
      // Only a terminal receipt can prove that another attempt is safe.
      if (raw['state'] == 'reserved') {
        return gold == null
            ? CoachCloudRequestState.pending
            : CoachCloudRequestState.unknown;
      }
      var goldCredits = 0;
      if (goldFunding == true) {
        if (gold is! int || gold < 0) return CoachCloudRequestState.unknown;
        goldCredits = gold;
      }
      final completed = raw['completed_at'];
      final actual = raw['credit_actual'];
      final included = raw['credit_included_actual'];
      final paid = raw['credit_paid_actual'];
      if (completed is! String ||
          DateTime.tryParse(completed) == null ||
          actual is! num ||
          !actual.isFinite ||
          actual < 0) {
        return CoachCloudRequestState.unknown;
      }
      // An expiry refund can leave the legacy allocations null. A
      // Gold-funded terminal refund must include an explicit zero for Gold.
      bool released(Object? value) =>
          value == null || (value is num && value == 0);
      if (raw['state'] == 'refunded' &&
          actual == 0 &&
          goldCredits == 0 &&
          released(included) &&
          released(paid)) {
        return CoachCloudRequestState.refunded;
      }
      if (included is! num ||
          !included.isFinite ||
          included < 0 ||
          paid is! num ||
          !paid.isFinite ||
          paid < 0 ||
          actual != included + paid + goldCredits) {
        return CoachCloudRequestState.unknown;
      }
      if (raw['state'] == 'succeeded') return CoachCloudRequestState.settled;
    } on Object {
      // A failed status read must never admit a second paid generation.
    }
    return CoachCloudRequestState.unknown;
  }
}
