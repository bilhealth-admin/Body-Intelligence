part of 'web_diary_app.dart';

extension _WebDiarySpecialistDraftAction on _WebDiaryPageState {
  Future<SpecialistProposalDraftStore> _loadSpecialistDraftStore(
    String owner,
    bool Function() isCurrent,
  ) async {
    final binding = await _binding;
    if (!_current ||
        !isCurrent() ||
        binding.requiresAccountResolution ||
        _database.localOwnerId != owner) {
      throw const SpecialistSessionChanged();
    }
    return SpecialistProposalDraftStore(PreferencesRepository(_database));
  }
}
