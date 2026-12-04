part of 'specialist_share_page.dart';

extension _SpecialistProposalDraftActions on _SpecialistSharePageState {
  Future<void> _loadSavedProposalDrafts() async {
    final repository = _repository;
    final loader = widget.loadDraftStore;
    if (repository == null || loader == null || !_current(repository)) return;
    final request = ++_savedDraftRequest;
    bool current() => _current(repository) && request == _savedDraftRequest;
    try {
      final store = await loader(repository.ownerId, current);
      if (!current()) return;
      final drafts = await store.load(repository.ownerId, current);
      if (current()) _update(() => _savedProposalDrafts = drafts);
    } on Object {
      if (current()) {
        _update(() {
          _savedProposalDrafts = const [];
          _notice = _text(
            'Your saved proposal drafts could not be opened.',
            'تعذّر فتح مسودات مقترحاتك المحفوظة.',
          );
        });
      }
    }
  }

  Future<void> _approveProposal(SpecialistProposal proposal) => _run((
    repository,
  ) async {
    final grant = _opened;
    final loader = widget.loadDraftStore;
    if (loader == null ||
        grant == null ||
        grant.relationship != SpecialistRelationship.owner ||
        !_privateVisible ||
        _proposals?.contains(proposal) != true) {
      return;
    }
    final epoch = _accessEpoch;
    bool current() =>
        _sameView(repository, grant, epoch) &&
        _privateVisible &&
        grant.accessExpiresAt.isAfter(DateTime.now());
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => BilPearlMaterialAlertDialog(
        title: Text(_text('Save proposal as a draft?', 'احفظ المقترح كمسودة؟')),
        content: Text(
          _text(
            'This keeps a copy on this device for your account. It stays until you delete it. Your diary and active plans stay as they are.',
            'تبقى نسخة على هذا الجهاز لحسابك إلى أن تحذفها. تبقى يومياتك وخططك النشطة كما هي.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_text('Cancel', 'إلغاء')),
          ),
          FilledButton(
            key: const Key('specialist-confirm-proposal-draft'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_text('Save draft', 'حفظ المسودة')),
          ),
        ],
      ),
    );
    if (confirmed != true || !current()) return;
    final SpecialistProposal fresh;
    try {
      final reread = await repository.proposals(grant, after: proposal.id - 1);
      if (!current()) return;
      final first = reread.firstOrNull;
      if (first == null ||
          first.id != proposal.id ||
          first.createdAt != proposal.createdAt ||
          first.content.kind != proposal.content.kind ||
          first.content.title != proposal.content.title ||
          !listEquals(first.content.lines, proposal.content.lines) ||
          !listEquals(first.content.steps, proposal.content.steps)) {
        throw const SpecialistSessionChanged();
      }
      fresh = first;
    } on Object {
      if (_sameView(repository, grant, epoch)) {
        _update(() {
          _hidePrivate();
          _setFailure();
        });
      }
      return;
    }
    final store = await loader(repository.ownerId, current);
    if (!current()) return;
    await store.save(
      ownerId: repository.ownerId,
      grant: grant,
      proposal: fresh,
      isCurrent: current,
    );
    if (!_current(repository)) return;
    await _loadSavedProposalDrafts();
  });

  Future<void> _reviewSavedPlan(SpecialistSavedProposalDraft draft) =>
      _run((repository) async {
        final open = widget.openPlanDraft;
        if (open == null || !_savedProposalDrafts.contains(draft)) return;
        final sessionEnd = StreamController<void>.broadcast();
        _planReviewSessionEnd = sessionEnd;
        try {
          await open(
            context,
            repository.ownerId,
            draft,
            () => _current(repository),
            sessionEnd.stream,
          );
        } finally {
          if (identical(_planReviewSessionEnd, sessionEnd)) {
            _planReviewSessionEnd = null;
          }
          await sessionEnd.close();
        }
      });

  Future<void> _deleteSavedProposal(SpecialistSavedProposalDraft draft) =>
      _run((repository) async {
        final loader = widget.loadDraftStore;
        if (loader == null || !_savedProposalDrafts.contains(draft)) return;
        bool current() => _current(repository);
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => BilPearlMaterialAlertDialog(
            title: Text(_text('Delete saved draft?', 'احذف المسودة المحفوظة؟')),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(_text('Cancel', 'إلغاء')),
              ),
              FilledButton(
                key: const Key('specialist-confirm-delete-proposal'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(_text('Delete', 'حذف')),
              ),
            ],
          ),
        );
        if (confirmed != true || !current()) return;
        final store = await loader(repository.ownerId, current);
        if (!current()) return;
        await store.delete(
          ownerId: repository.ownerId,
          draft: draft,
          isCurrent: current,
        );
        if (current()) await _loadSavedProposalDrafts();
      });
}
