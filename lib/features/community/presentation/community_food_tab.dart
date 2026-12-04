part of 'community_hub_page.dart';

class _CommunityFoodTab extends StatefulWidget {
  const _CommunityFoodTab({required this.repository});
  final CommunityRepository repository;
  @override
  State<_CommunityFoodTab> createState() => _CommunityFoodTabState();
}

class _CommunityFoodTabState extends State<_CommunityFoodTab> {
  late Future<List<Map<String, dynamic>>> _submissions;
  bool _formOpen = false;
  bool _submitted = false;
  String? _withdrawing;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant _CommunityFoodTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.repository, widget.repository)) _reload();
  }

  void _reload() {
    _submissions = widget.repository.loadMyFoodSubmissions();
  }

  Future<void> _withdraw(String id) async {
    if (_withdrawing != null) return;
    final repository = widget.repository;
    setState(() => _withdrawing = id);
    try {
      final withdrawn = await repository.withdrawSharedFood(id);
      if (!mounted || !identical(repository, widget.repository)) return;
      setState(_reload);
      if (withdrawn) return;
      _showWithdrawalError();
    } on Object {
      if (mounted && identical(repository, widget.repository)) {
        _showWithdrawalError();
      }
    } finally {
      if (mounted) setState(() => _withdrawing = null);
    }
  }

  void _showWithdrawalError() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          communityText(
            context,
            'Food withdrawal could not be confirmed.',
            'تعذّر تأكيد سحب الصنف.',
          ),
        ),
      ),
    );
  }

  Widget _foodStatusAction(Map<String, dynamic> row) {
    final id = row['id'];
    final status = row['status'];
    if (widget.repository.usesSharedFoodQa &&
        id is String &&
        (status == 'approved' || status == 'pending')) {
      return IconButton(
        onPressed: _withdrawing == null ? () => _withdraw(id) : null,
        tooltip: communityText(
          context,
          'Withdraw contribution',
          'سحب المساهمة',
        ),
        icon: _withdrawing == id
            ? const SizedBox.square(
                dimension: 20,
                child: BilFeatureWelcomeStatus(),
              )
            : const Icon(Icons.remove_circle_outline),
      );
    }
    return Icon(
      status == 'approved'
          ? Icons.verified_outlined
          : Icons.hourglass_top_rounded,
    );
  }

  Future<void> _openForm() async {
    if (_formOpen) return;
    setState(() => _formOpen = true);
    try {
      final submitted = await showBilPearlBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        isDismissible: false,
        enableDrag: false,
        builder: (_) => CommunityFoodSubmissionSheet(
          onSubmit: widget.repository.submitFood,
        ),
      );
      if (!mounted) return;
      setState(() {
        if (submitted == true) _submitted = true;
        // Also refresh after cancellation: a timed-out request may have saved.
        _reload();
      });
    } finally {
      if (mounted) setState(() => _formOpen = false);
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _submissions,
    builder: (context, snapshot) => ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          communityText(
            context,
            'Share a food for review. Approved foods are available in food search.',
            'أرسل صنفًا للمراجعة. تظهر الأصناف المعتمدة في بحث الطعام.',
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _formOpen ? null : _openForm,
          icon: const Icon(Icons.add_rounded),
          label: Text(communityText(context, 'Submit food', 'إضافة غذاء')),
        ),
        if (_submitted) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              communityText(
                context,
                'Food submitted. You can follow its review here.',
                'أُرسل الصنف. يمكنك متابعة مراجعته هنا.',
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (snapshot.connectionState != ConnectionState.done &&
            !snapshot.hasData)
          const Center(child: BilFeatureWelcomeStatus()),
        if (snapshot.hasError) _InlineError(onRetry: () => setState(_reload)),
        for (final row in snapshot.data ?? const <Map<String, dynamic>>[])
          BilPearlMaterialCard(
            child: ListTile(
              title: Text(row['canonical_name'] as String),
              subtitle: Text(switch (row['status']) {
                'approved' => communityText(context, 'Approved', 'معتمد'),
                'rejected' => communityText(context, 'Rejected', 'مرفوض'),
                'needs_changes' => communityText(
                  context,
                  'Changes requested',
                  'مطلوب تعديل',
                ),
                'withdrawn' => communityText(context, 'Withdrawn', 'مسحوب'),
                _ => communityText(
                  context,
                  'Pending review',
                  'بانتظار المراجعة',
                ),
              }),
              trailing: _foodStatusAction(row),
            ),
          ),
      ],
    ),
  );
}

class _InlineError extends StatelessWidget {
  const _InlineError({this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          communityText(
            context,
            'Community could not be loaded. No data was lost.',
            'تعذر تحميل المجتمع الآن. لم تُفقد أي بيانات.',
          ),
          textAlign: TextAlign.center,
        ),
        if (onRetry != null) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onRetry,
            child: Text(communityText(context, 'Retry', 'إعادة المحاولة')),
          ),
        ],
      ],
    ),
  );
}
