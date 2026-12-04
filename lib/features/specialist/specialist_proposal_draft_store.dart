import 'dart:convert';

import '../../data/repositories/preferences_repository.dart';
import 'specialist_share_repository.dart';

typedef SpecialistDraftStoreLoader =
    Future<SpecialistProposalDraftStore> Function(
      String ownerId,
      bool Function() isCurrent,
    );

/// An explicit owner copy. It contains no shared report or diary entries.
final class SpecialistSavedProposalDraft {
  const SpecialistSavedProposalDraft({
    required this.grantId,
    required this.proposalId,
    required this.content,
  });

  final String grantId;
  final int proposalId;
  final SpecialistProposalContent content;

  Map<String, Object> toJson() => {
    'grantId': grantId,
    'proposalId': proposalId,
    'kind': content.kind.name,
    'title': content.title,
    'lines': content.lines,
    'steps': content.steps,
  };
}

final class SpecialistProposalDraftStore {
  SpecialistProposalDraftStore(this._preferences);

  static const storageKey = 'specialist.approved-proposal-drafts.v1';
  final PreferencesRepository _preferences;

  Future<List<SpecialistSavedProposalDraft>> load(
    String ownerId,
    bool Function() isCurrent,
  ) async {
    _check(ownerId, isCurrent);
    final raw = await _preferences.get(storageKey);
    _check(ownerId, isCurrent);
    return List.unmodifiable(_decode(raw));
  }

  Future<void> save({
    required String ownerId,
    required SpecialistGrant grant,
    required SpecialistProposal proposal,
    required bool Function() isCurrent,
  }) async {
    bool canWrite() =>
        _preferences.localOwnerId == ownerId &&
        isCurrent() &&
        grant.relationship == SpecialistRelationship.owner &&
        grant.status == SpecialistGrantStatus.active &&
        grant.accessExpiresAt.isAfter(DateTime.now());
    _check(ownerId, canWrite);
    final saved = SpecialistSavedProposalDraft(
      grantId: grant.id,
      proposalId: proposal.id,
      content: proposal.content,
    );
    await _preferences.update(storageKey, (raw) {
      final drafts = _decode(raw);
      final existing = drafts.where(
        (draft) =>
            draft.grantId == saved.grantId &&
            draft.proposalId == saved.proposalId,
      );
      if (existing.isNotEmpty) {
        if (existing.length != 1 ||
            jsonEncode(existing.single.toJson()) !=
                jsonEncode(saved.toJson())) {
          throw const FormatException('The saved proposal copy differs.');
        }
        return raw!;
      }
      return _encode([saved, ...drafts]);
    }, isCurrent: canWrite);
  }

  Future<void> delete({
    required String ownerId,
    required SpecialistSavedProposalDraft draft,
    required bool Function() isCurrent,
  }) async {
    _check(ownerId, isCurrent);
    await _preferences.update(
      storageKey,
      (raw) => _encode([
        for (final saved in _decode(raw))
          if (saved.grantId != draft.grantId ||
              saved.proposalId != draft.proposalId)
            saved,
      ]),
      isCurrent: () => _preferences.localOwnerId == ownerId && isCurrent(),
    );
  }

  void _check(String ownerId, bool Function() isCurrent) {
    if (_preferences.localOwnerId != ownerId || !isCurrent()) {
      throw const SpecialistSessionChanged();
    }
  }

  static String _encode(List<SpecialistSavedProposalDraft> drafts) =>
      jsonEncode(drafts.map((draft) => draft.toJson()).toList());

  static List<SpecialistSavedProposalDraft> _decode(String? raw) {
    if (raw == null) return [];
    return [
      for (final fields
          in (jsonDecode(raw) as List).cast<Map<String, dynamic>>())
        SpecialistSavedProposalDraft(
          grantId: fields['grantId'] as String,
          proposalId: fields['proposalId'] as int,
          content: SpecialistProposalContent(
            kind: SpecialistProposalKind.values.byName(
              fields['kind'] as String,
            ),
            title: fields['title'] as String,
            lines: (fields['lines'] as List).cast<String>(),
            steps: (fields['steps'] as List).cast<String>(),
          ),
        ),
    ];
  }
}
