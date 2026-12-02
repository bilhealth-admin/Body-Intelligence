import 'dart:async';

enum SpecialistScope {
  nutrition({'energy_kcal', 'protein_g', 'carbohydrate_g', 'fat_g', 'fiber_g'}),
  activity({'steps', 'active_minutes'}),
  sleep({'sleep_minutes'}),
  progress({'weight_kg'});

  const SpecialistScope(this.metrics);
  final Set<String> metrics;
}

enum SpecialistGrantStatus { pending, active, expired, revoked }

enum SpecialistRelationship { owner, recipient }

enum SpecialistProposalKind { recipe, plan }

typedef RpcFields = Map<String, Object?>;

abstract interface class SpecialistShareGateway {
  String? get ownerId;
  Stream<String?> get ownerChanges;
  Future<Object?> invoke(
    String owner,
    String operation,
    RpcFields fields,
    bool Function() isCurrent,
  );
}

final class SpecialistSessionChanged implements Exception {
  const SpecialistSessionChanged();
}

String specialistDayKey(DateTime date) => [
  date.year.toString().padLeft(4, '0'),
  date.month.toString().padLeft(2, '0'),
  date.day.toString().padLeft(2, '0'),
].join('-');

final class SpecialistPeriod {
  SpecialistPeriod(DateTime from, DateTime through)
    : from = _day(specialistDayKey(from)),
      through = _day(specialistDayKey(through)) {
    if (this.through.isBefore(this.from)) _invalid();
  }

  final DateTime from;
  final DateTime through;
  String get fromKey => specialistDayKey(from);
  String get throughKey => specialistDayKey(through);
  int get length => through.difference(from).inDays + 1;

  bool contains(DateTime day) {
    final value = _day(specialistDayKey(day));
    return !value.isBefore(from) && !value.isAfter(through);
  }

  bool matches(SpecialistPeriod other) =>
      from == other.from && through == other.through;
}

final class SpecialistDay {
  SpecialistDay(DateTime day, this.scope, Map<String, num> metrics)
    : date = _day(specialistDayKey(day)),
      metrics = Map.unmodifiable(metrics) {
    if (this.metrics.isEmpty ||
        this.metrics.entries.any(
          (entry) =>
              !scope.metrics.contains(entry.key) ||
              !entry.value.isFinite ||
              entry.value < 0 ||
              entry.value > 1000000000,
        )) {
      _invalid();
    }
  }

  factory SpecialistDay._parse(Object? raw) {
    final map = _fields(raw);
    _keys(map, {'day', 'scope', 'metrics'});
    return SpecialistDay(
      _day(map['day']),
      _enum(SpecialistScope.values, map['scope']),
      {
        for (final entry in _fields(map['metrics']).entries)
          entry.key: entry.value is num ? entry.value as num : _invalid(),
      },
    );
  }

  final DateTime date;
  final SpecialistScope scope;
  final Map<String, num> metrics;

  RpcFields _wire() => {
    'day': specialistDayKey(date),
    'scope': scope.name,
    'metrics': metrics,
  };
}

final class SpecialistRecipient {
  const SpecialistRecipient._(this.id, this.displayName, this.handle);
  final String id;
  final String displayName;
  final String handle;
}

final class SpecialistGrant {
  SpecialistGrant._(RpcFields fields)
    : id = _uuid(fields['id']),
      scopes = _scopes(fields['scopes']),
      period = SpecialistPeriod(
        _day(fields['data_from']),
        _day(fields['data_through']),
      ),
      inviteExpiresAt = _timestamp(fields['invite_expires_at']),
      accessExpiresAt = _timestamp(fields['access_expires_at']),
      relationship = _enum(
        SpecialistRelationship.values,
        fields['relationship'],
      ),
      status = _enum(SpecialistGrantStatus.values, fields['status']) {
    if (accessExpiresAt.isBefore(inviteExpiresAt)) _invalid();
  }

  final String id;
  final Set<SpecialistScope> scopes;
  final SpecialistPeriod period;
  final DateTime inviteExpiresAt;
  final DateTime accessExpiresAt;
  final SpecialistRelationship relationship;
  final SpecialistGrantStatus status;
}

final class SpecialistReport {
  SpecialistReport._(RpcFields fields, SpecialistGrant grant)
    : scopes = _scopes(fields['scopes']),
      period = SpecialistPeriod(
        _day(fields['data_from']),
        _day(fields['data_through']),
      ),
      accessExpiresAt = _timestamp(fields['access_expires_at']),
      days = List.unmodifiable(
        _rows(fields['days'], 2048).map(SpecialistDay._parse),
      ) {
    _keys(fields, {
      'scopes',
      'data_from',
      'data_through',
      'access_expires_at',
      'days',
    });
    if (accessExpiresAt != grant.accessExpiresAt ||
        scopes.length != grant.scopes.length ||
        !scopes.containsAll(grant.scopes) ||
        !period.matches(grant.period)) {
      _invalid();
    }
    _checkDays(days, scopes, period);
  }

  final Set<SpecialistScope> scopes;
  final SpecialistPeriod period;
  final DateTime accessExpiresAt;
  final List<SpecialistDay> days;
}

final class SpecialistInvitation {
  SpecialistInvitation({
    required this.requestId,
    required this.recipient,
    required Set<SpecialistScope> scopes,
    required this.period,
    required this.inviteExpiresAt,
    required this.accessExpiresAt,
    required List<SpecialistDay> days,
  }) : scopes = Set.unmodifiable(scopes),
       days = List.unmodifiable(days) {
    _uuid(requestId);
    if (this.scopes.isEmpty || accessExpiresAt.isBefore(inviteExpiresAt)) {
      _invalid();
    }
    _checkDays(this.days, this.scopes, period);
  }

  final String requestId;
  final SpecialistRecipient recipient;
  final Set<SpecialistScope> scopes;
  final SpecialistPeriod period;
  final DateTime inviteExpiresAt;
  final DateTime accessExpiresAt;
  final List<SpecialistDay> days;

  RpcFields _wire() => {
    'p_request_id': requestId,
    'p_recipient_id': recipient.id,
    'p_scopes': scopes.map((scope) => scope.name).toList(),
    'p_data_from': period.fromKey,
    'p_data_through': period.throughKey,
    'p_invite_expires_at': inviteExpiresAt.toUtc().toIso8601String(),
    'p_access_expires_at': accessExpiresAt.toUtc().toIso8601String(),
    'p_days': days.map((day) => day._wire()).toList(),
  };
}

final class SpecialistProposalContent {
  SpecialistProposalContent({
    required this.kind,
    required String title,
    required List<String> lines,
    List<String> steps = const [],
  }) : title = _string(title, 160),
       lines = List.unmodifiable(lines.map((line) => _string(line, 500))),
       steps = List.unmodifiable(steps.map((step) => _string(step, 500))) {
    final recipe = kind == SpecialistProposalKind.recipe;
    if (this.lines.isEmpty ||
        this.lines.length > (recipe ? 30 : 40) ||
        (recipe
            ? this.steps.isEmpty || this.steps.length > 30
            : this.steps.isNotEmpty)) {
      _invalid();
    }
  }

  factory SpecialistProposalContent._parse(
    SpecialistProposalKind kind,
    Object? raw,
  ) {
    final payload = _fields(raw);
    final recipe = kind == SpecialistProposalKind.recipe;
    _keys(
      payload,
      recipe ? {'title', 'ingredients', 'steps'} : {'title', 'actions'},
    );
    List<String> lines(String field) =>
        _rows(payload[field], 40).map((line) => _string(line, 500)).toList();
    return SpecialistProposalContent(
      kind: kind,
      title: _string(payload['title'], 160),
      lines: lines(recipe ? 'ingredients' : 'actions'),
      steps: recipe ? lines('steps') : const [],
    );
  }

  final SpecialistProposalKind kind;
  final String title;
  final List<String> lines;
  final List<String> steps;

  RpcFields _wire() => {
    'title': title,
    if (kind == SpecialistProposalKind.recipe) ...{
      'ingredients': lines,
      'steps': steps,
    } else
      'actions': lines,
  };
}

final class SpecialistProposal {
  SpecialistProposal._(RpcFields fields)
    : id = _positiveInteger(fields['id']),
      createdAt = _timestamp(fields['created_at']),
      content = SpecialistProposalContent._parse(
        _enum(SpecialistProposalKind.values, fields['kind']),
        fields['payload'],
      );

  final int id;
  final DateTime createdAt;
  final SpecialistProposalContent content;
}

final class SpecialistShareRepository {
  SpecialistShareRepository(this._gateway, this.ownerId, this._isCurrent) {
    _uuid(ownerId);
  }

  static const proposalPageSize = 50;

  final SpecialistShareGateway _gateway;
  final String ownerId;
  final bool Function() _isCurrent;
  bool get isCurrent => _isCurrent() && _gateway.ownerId == ownerId;

  Future<Object?> _invoke(String operation, RpcFields fields) async {
    if (!isCurrent) throw const SpecialistSessionChanged();
    try {
      return await _gateway.invoke(ownerId, operation, fields, () => isCurrent);
    } finally {
      if (!isCurrent) throw const SpecialistSessionChanged();
    }
  }

  Future<SpecialistRecipient?> resolveRecipient(String pasted) async {
    final code = RegExp(
      r'^(?:bil://community/member/)?([0-9a-fA-F]{32})$',
    ).firstMatch(pasted.trim())?.group(1)?.toLowerCase();
    if (code == null) _invalid();
    final response = await _invoke('bil_social_resolve_public_code_v2', {
      'p_code': code,
    });
    if (response == null) return null;
    final fields = _fields(response);
    final id = _uuid(fields['user_id']);
    if (id == ownerId) return null;
    final handle = _string(fields['handle'], 30);
    if (!RegExp(r'^[a-z][a-z0-9_]{2,29}$').hasMatch(handle)) _invalid();
    return SpecialistRecipient._(
      id,
      _string(fields['display_name'], 60),
      handle,
    );
  }

  Future<List<SpecialistGrant>> list({String? after}) async {
    final raw = await _invoke('bil_specialist_grants_v1', {'p_after': after});
    return List.unmodifiable(
      _rows(raw, 50).map((value) => SpecialistGrant._(_fields(value))),
    );
  }

  Future<String> invite(SpecialistInvitation draft) async {
    if (draft.recipient.id == ownerId) _invalid();
    return _uuid(await _invoke('bil_specialist_invite_v1', draft._wire()));
  }

  Future<void> accept(SpecialistGrant grant) async {
    if (grant.relationship != SpecialistRelationship.recipient ||
        grant.status != SpecialistGrantStatus.pending) {
      _invalid();
    }
    await _invoke('bil_specialist_accept_v1', {'p_grant_id': grant.id});
  }

  Future<void> revoke(SpecialistGrant grant) async {
    if (grant.relationship != SpecialistRelationship.owner) _invalid();
    await _invoke('bil_specialist_revoke_v1', {'p_grant_id': grant.id});
  }

  Future<SpecialistReport> report(SpecialistGrant grant) async {
    _requireActive(grant, SpecialistRelationship.recipient);
    final raw = await _invoke('bil_specialist_report_v1', {
      'p_grant_id': grant.id,
    });
    return SpecialistReport._(_fields(raw), grant);
  }

  Future<int> sendProposal(
    SpecialistGrant grant,
    SpecialistProposalContent draft, {
    required String requestId,
  }) async {
    _requireActive(grant, SpecialistRelationship.recipient);
    return _positiveInteger(
      await _invoke('bil_specialist_send_proposal_v1', {
        'p_grant_id': grant.id,
        'p_request_id': _uuid(requestId),
        'p_kind': draft.kind.name,
        'p_payload': draft._wire(),
      }),
    );
  }

  Future<List<SpecialistProposal>> proposals(
    SpecialistGrant grant, {
    int after = 0,
  }) async {
    _requireActive(grant, SpecialistRelationship.owner);
    if (after < 0) _invalid();
    final raw = await _invoke('bil_specialist_proposals_v1', {
      'p_grant_id': grant.id,
      'p_after': after,
    });
    final items = <SpecialistProposal>[];
    var last = after;
    for (final value in _rows(raw, proposalPageSize)) {
      final item = SpecialistProposal._(_fields(value));
      if (item.id <= last) _invalid();
      items.add(item);
      last = item.id;
    }
    return List.unmodifiable(items);
  }
}

void _requireActive(SpecialistGrant grant, SpecialistRelationship role) {
  if (grant.relationship != role ||
      grant.status != SpecialistGrantStatus.active) {
    _invalid();
  }
}

void _checkDays(
  List<SpecialistDay> days,
  Set<SpecialistScope> scopes,
  SpecialistPeriod period,
) {
  final seen = <(DateTime, SpecialistScope)>{};
  if (days.length > 2048 ||
      !days.every(
        (day) =>
            scopes.contains(day.scope) &&
            period.contains(day.date) &&
            seen.add((day.date, day.scope)),
      )) {
    _invalid();
  }
}

Set<SpecialistScope> _scopes(Object? raw) {
  final values = _rows(
    raw,
    SpecialistScope.values.length,
  ).map((scope) => _enum(SpecialistScope.values, scope)).toList();
  if (values.isEmpty || values.toSet().length != values.length) _invalid();
  return Set.unmodifiable(values);
}

void _keys(RpcFields map, Set<String> keys) {
  if (map.length != keys.length || !map.keys.every(keys.contains)) _invalid();
}

RpcFields _fields(Object? raw) {
  if (raw is! Map || raw.keys.any((key) => key is! String)) _invalid();
  return Map<String, Object?>.from(raw);
}

List<Object?> _rows(Object? raw, int limit) {
  if (raw is! List || raw.length > limit) _invalid();
  return List<Object?>.of(raw);
}

DateTime _day(Object? raw) {
  if (raw is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) {
    _invalid();
  }
  final date = DateTime.tryParse('${raw}T00:00:00Z');
  if (date == null || specialistDayKey(date) != raw) _invalid();
  return date;
}

DateTime _timestamp(Object? raw) {
  if (raw is! String || !RegExp(r'(?:Z|[+-]\d{2}:\d{2})$').hasMatch(raw)) {
    _invalid();
  }
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) _invalid();
  return parsed.toUtc();
}

String _uuid(Object? raw) {
  if (raw is! String ||
      !RegExp(
        r'^[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$',
      ).hasMatch(raw)) {
    _invalid();
  }
  return raw.toLowerCase();
}

E _enum<E extends Enum>(List<E> values, Object? raw) =>
    values.firstWhere((value) => value.name == raw, orElse: _invalid);

String _string(Object? raw, int limit) {
  if (raw is! String || raw.trim().isEmpty || raw.length > limit) _invalid();
  return raw.trim();
}

int _positiveInteger(Object? raw) {
  if (raw is int && raw > 0) return raw;
  if (raw is String) {
    final value = int.tryParse(raw);
    if (value != null && value > 0) return value;
  }
  return _invalid();
}

Never _invalid() =>
    throw const FormatException('Invalid specialist share data');
