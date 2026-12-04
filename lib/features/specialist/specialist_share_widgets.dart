part of 'specialist_share_page.dart';

String specialistText(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

extension _SpecialistShareWidgets on _SpecialistSharePageState {
  Widget _buildPage() {
    final active = _repository?.isCurrent == true;
    return Scaffold(
      appBar: AppBar(
        title: Text(_text('Specialist sharing', 'المشاركة مع الأخصائي')),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (!active)
                Text(
                  _text(
                    'Sign in to a BIL account to use private sharing.',
                    'سجّل الدخول بحساب BIL لاستخدام المشاركة الخاصة.',
                  ),
                )
              else ...[
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _refresh,
                      icon: const Icon(Icons.refresh),
                      label: Text(_text('Refresh access', 'حدّث المشاركات')),
                    ),
                    FilledButton.icon(
                      onPressed: _busy || _inviting
                          ? null
                          : () => _update(() {
                              _hidePrivate();
                              _inviting = true;
                              _notice = null;
                            }),
                      icon: const Icon(Icons.person_add_alt),
                      label: Text(_text('Share a report', 'شارك تقريرًا')),
                    ),
                  ],
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_notice case final String message)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Semantics(liveRegion: true, child: Text(message)),
                  ),
                if (_inviting) _inviteForm(),
                if (_savedProposalDrafts.isNotEmpty) _savedDraftPanel(),
                if (_privateVisible)
                  KeyedSubtree(
                    key: ValueKey(_opened!.id),
                    child: _privatePanel(),
                  ),
                if (_grants.isEmpty && !_busy && !_inviting)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Text(
                      _text(
                        'No invitations or shared reports.',
                        'لا توجد دعوات أو تقارير مشاركة.',
                      ),
                    ),
                  ),
                for (final grant in _grants) _grantCard(grant),
                if (_hasMore)
                  OutlinedButton(
                    onPressed: _busy ? null : () => _refresh(append: true),
                    child: Text(_text('Show more', 'عرض المزيد')),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _inviteForm() {
    final draft = _draft;
    return BilPearlMaterialCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              draft == null
                  ? _text('Choose what to share', 'اختر ما تشاركه')
                  : _text(
                      'Review this report before sharing',
                      'راجع التقرير قبل المشاركة',
                    ),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            if (draft == null) ...[
              TextField(
                key: const Key('specialist-account-code'),
                controller: _code,
                enabled: !_busy,
                autocorrect: false,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: _text(
                    'Recipient’s BIL code',
                    'رمز BIL للحساب المستلم',
                  ),
                  helperText: _text(
                    'Ask the recipient for their public BIL code.',
                    'اطلب من المستلم رمز BIL العام لحسابه.',
                  ),
                ),
                onChanged: (_) => _update(() {
                  _recipient = null;
                  _draft = null;
                }),
                onSubmitted: (_) => _findRecipient(),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy ? null : _findRecipient,
                child: Text(_text('Find account', 'ابحث عن الحساب')),
              ),
              if (_recipient case final SpecialistRecipient person)
                ListTile(
                  key: const Key('specialist-selected-account'),
                  leading: const Icon(Icons.person_outline),
                  title: Text(person.displayName),
                  subtitle: Text(
                    '@${person.handle}',
                    textDirection: TextDirection.ltr,
                  ),
                ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy ? null : _choosePeriod,
                child: Text(
                  _period == null
                      ? _text('Choose report dates', 'اختر تواريخ التقرير')
                      : _periodLabel(_period!),
                ),
              ),
              for (final scope in SpecialistScope.values)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_scopeLabel(scope)),
                  value: _scopes.contains(scope),
                  onChanged: _busy
                      ? null
                      : (selected) => _update(() {
                          if (selected == true) {
                            _scopes.add(scope);
                          } else {
                            _scopes.remove(scope);
                          }
                          _draft = null;
                        }),
                ),
              OutlinedButton(
                onPressed: _busy ? null : () => _chooseExpiry(invite: true),
                child: Text(
                  _expiryLabel(
                    _text('Accept invitation by', 'آخر موعد لقبول الدعوة'),
                    _inviteExpiry,
                  ),
                ),
              ),
              OutlinedButton(
                onPressed: _busy ? null : () => _chooseExpiry(invite: false),
                child: Text(
                  _expiryLabel(
                    _text('Report access ends', 'ينتهي وصول التقرير'),
                    _accessExpiry,
                  ),
                ),
              ),
              FilledButton(
                key: const Key('specialist-review-invite'),
                onPressed: _busy ? null : _preview,
                child: Text(
                  _text('Review selected data', 'راجع البيانات المختارة'),
                ),
              ),
            ] else ...[
              Text(
                '${draft.recipient.displayName} (@${draft.recipient.handle})',
              ),
              Text(_periodLabel(draft.period)),
              Text(draft.scopes.map(_scopeLabel).join(' · ')),
              Text(
                _expiryLabel(
                  _text('Accept invitation by', 'آخر موعد لقبول الدعوة'),
                  draft.inviteExpiresAt,
                ),
              ),
              Text(
                _expiryLabel(
                  _text('Report access ends', 'ينتهي وصول التقرير'),
                  draft.accessExpiresAt,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _text(
                  'Send these BIL journal totals to the selected account. You can revoke future access. Saved or printed copies may remain with the recipient.',
                  'أرسل هذه المجاميع من سجل BIL للحساب المحدد. يمكنك إلغاء الوصول لاحقًا. قد تبقى النسخ المحفوظة أو المطبوعة لدى المستلم.',
                ),
              ),
              _dayRows(draft.days),
              FilledButton(
                key: const Key('specialist-confirm-invite'),
                onPressed: _busy ? null : _sendInvite,
                child: Text(
                  _text('Consent and send invitation', 'وافق وأرسل الدعوة'),
                ),
              ),
              TextButton(
                onPressed: _busy ? null : () => _update(() => _draft = null),
                child: Text(_text('Edit selection', 'عدّل الاختيار')),
              ),
            ],
            TextButton(
              onPressed: _busy ? null : () => _update(_resetInvite),
              child: Text(_text('Cancel', 'إلغاء')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _grantCard(SpecialistGrant grant) {
    final own = grant.relationship == SpecialistRelationship.owner;
    final pending = grant.status == SpecialistGrantStatus.pending;
    final active = grant.status == SpecialistGrantStatus.active;
    final direction = own
        ? _text('Sent invitation', 'دعوة مرسلة')
        : _text('Received invitation', 'دعوة مستلمة');
    final status = switch (grant.status) {
      SpecialistGrantStatus.pending => _text(
        'Awaiting acceptance',
        'بانتظار القبول',
      ),
      SpecialistGrantStatus.active => _text('Access active', 'الوصول متاح'),
      SpecialistGrantStatus.expired => _text('Expired', 'منتهية'),
      SpecialistGrantStatus.revoked => _text('Revoked', 'ملغاة'),
    };
    return BilPearlMaterialCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$direction · $status',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(_periodLabel(grant.period)),
            Text(grant.scopes.map(_scopeLabel).join(' · ')),
            Text(
              _expiryLabel(
                _text('Report access ends', 'ينتهي وصول التقرير'),
                grant.accessExpiresAt,
              ),
            ),
            if (pending)
              Text(
                _expiryLabel(
                  _text('Accept invitation by', 'آخر موعد لقبول الدعوة'),
                  grant.inviteExpiresAt,
                ),
              ),
            Text(
              '${_text('Invitation reference', 'مرجع الدعوة')} #${grant.id.substring(0, 8)}',
            ),
            if (!own && pending)
              Text(
                _text(
                  'Confirm this reference with the person who sent it before accepting.',
                  'تحقّق من مرجع الدعوة مع مرسلها قبل القبول.',
                ),
              ),
            Wrap(
              spacing: 10,
              children: [
                if (!own && pending)
                  FilledButton(
                    onPressed: _busy ? null : () => _accept(grant),
                    child: Text(_text('Accept access', 'اقبل الدعوة')),
                  ),
                if (active)
                  OutlinedButton(
                    onPressed: _busy ? null : () => _open(grant),
                    child: Text(
                      own
                          ? _text('View proposals', 'اعرض المقترحات')
                          : _text('View report', 'اعرض التقرير'),
                    ),
                  ),
                if (own && grant.status != SpecialistGrantStatus.revoked)
                  TextButton(
                    onPressed: _busy ? null : () => _revoke(grant),
                    child: Text(_text('Revoke', 'ألغِ المشاركة')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _privatePanel() => BilPearlMaterialCard(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _report == null
                      ? _text('Private proposals', 'المقترحات الخاصة')
                      : _text('Shared BIL report', 'تقرير BIL المشارك'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: _text('Close report', 'أغلق العرض'),
                onPressed: () => _update(_hidePrivate),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          if (_report case final SpecialistReport report) ...[
            Text(_periodLabel(report.period)),
            _dayRows(report.days),
            if (kIsWeb) ...[
              OutlinedButton.icon(
                onPressed: _busy ? null : _print,
                icon: const Icon(Icons.print_outlined),
                label: Text(_text('Print report', 'اطبع التقرير')),
              ),
              Text(
                _text(
                  'Your browser controls print previews and saved copies.',
                  'يتحكّم متصفحك في معاينة الطباعة والنسخ المحفوظة.',
                ),
              ),
            ],
            _proposalForm(),
          ],
          if (_proposals case final List<SpecialistProposal> items) ...[
            if (_proposalCursors.length > 1 ||
                items.length == SpecialistShareRepository.proposalPageSize)
              Wrap(
                spacing: 8,
                children: [
                  if (_proposalCursors.length > 1)
                    TextButton(
                      key: const Key('specialist-proposals-previous'),
                      onPressed: _busy
                          ? null
                          : () => _changeProposalPage(previous: true),
                      child: Text(
                        _text('Previous proposals', 'المقترحات السابقة'),
                      ),
                    ),
                  if (items.length ==
                      SpecialistShareRepository.proposalPageSize)
                    TextButton(
                      key: const Key('specialist-proposals-next'),
                      onPressed: _busy
                          ? null
                          : () => _changeProposalPage(previous: false),
                      child: Text(_text('Next proposals', 'المقترحات التالية')),
                    ),
                ],
              ),
            if (items.isEmpty)
              Text(
                _proposalCursors.length == 1
                    ? _text(
                        'No proposals have been sent.',
                        'لا توجد مقترحات مرسلة.',
                      )
                    : _text('No more proposals.', 'لا توجد مقترحات أخرى.'),
              )
            else
              for (final item in items)
                ExpansionTile(
                  key: PageStorageKey<int>(item.id),
                  title: Text(item.content.title),
                  subtitle: Text(
                    item.content.kind == SpecialistProposalKind.recipe
                        ? _text('Recipe proposal', 'مقترح وصفة')
                        : _text('Plan proposal', 'مقترح خطة'),
                  ),
                  children: [
                    for (final line in [
                      ...item.content.lines,
                      ...item.content.steps,
                    ])
                      ListTile(title: Text(line)),
                    if (widget.loadDraftStore != null)
                      TextButton(
                        key: ValueKey('specialist-approve-proposal-${item.id}'),
                        onPressed: _busy ? null : () => _approveProposal(item),
                        child: Text(_text('Save as draft', 'حفظ كمسودة')),
                      ),
                  ],
                ),
          ],
        ],
      ),
    ),
  );

  Widget _savedDraftPanel() => BilPearlMaterialCard(
    child: Column(
      children: [
        ListTile(
          title: Text(
            _text('Saved proposal drafts', 'مسودات المقترحات المحفوظة'),
          ),
        ),
        for (final draft in _savedProposalDrafts)
          ExpansionTile(
            key: ValueKey((draft.grantId, draft.proposalId)),
            title: Text(draft.content.title),
            subtitle: Text(
              draft.content.kind == SpecialistProposalKind.recipe
                  ? _text('Recipe draft', 'مسودة وصفة')
                  : _text('Plan draft', 'مسودة خطة'),
            ),
            children: [
              for (final line in [
                ...draft.content.lines,
                ...draft.content.steps,
              ])
                ListTile(title: Text(line)),
              if (draft.content.kind == SpecialistProposalKind.recipe &&
                  widget.openRecipeDraft != null)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run((repository) async {
                          if (!_savedProposalDrafts.contains(draft)) return;
                          await widget.openRecipeDraft!(
                            context,
                            repository.ownerId,
                            draft,
                            () => _current(repository),
                          );
                        }),
                  child: Text(
                    _text('Review in recipe editor', 'راجع في محرر الوصفات'),
                  ),
                ),
              if (draft.content.kind == SpecialistProposalKind.plan &&
                  widget.openPlanDraft != null)
                TextButton(
                  key: ValueKey('specialist-review-plan-${draft.proposalId}'),
                  onPressed: _busy ? null : () => _reviewSavedPlan(draft),
                  child: Text(
                    _text('Review in meal planner', 'راجع في مخطّط الوجبات'),
                  ),
                ),
              TextButton(
                onPressed: _busy ? null : () => _deleteSavedProposal(draft),
                child: Text(_text('Delete draft', 'حذف المسودة')),
              ),
            ],
          ),
      ],
    ),
  );

  Widget _proposalForm() {
    final recipe = _proposalKind == SpecialistProposalKind.recipe;
    return ExpansionTile(
      title: Text(_text('Send a private proposal', 'أرسل مقترحًا خاصًا')),
      subtitle: Text(
        _text(
          'The recipient can review it in BIL.',
          'يستطيع صاحب التقرير مراجعته داخل BIL.',
        ),
      ),
      childrenPadding: const EdgeInsets.only(bottom: 8),
      children: [
        SegmentedButton<SpecialistProposalKind>(
          segments: [
            ButtonSegment(
              value: SpecialistProposalKind.plan,
              label: Text(_text('Plan', 'خطة')),
            ),
            ButtonSegment(
              value: SpecialistProposalKind.recipe,
              label: Text(_text('Recipe', 'وصفة')),
            ),
          ],
          selected: {_proposalKind},
          onSelectionChanged: _busy
              ? null
              : (kind) => _update(() {
                  _clearProposal();
                  _proposalKind = kind.single;
                }),
        ),
        TextField(
          enabled: !_busy,
          controller: _proposalTitle,
          maxLength: 160,
          decoration: InputDecoration(labelText: _text('Title', 'العنوان')),
          onChanged: (_) => _proposalRequestId = null,
        ),
        TextField(
          enabled: !_busy,
          controller: _proposalItems,
          maxLines: 4,
          decoration: InputDecoration(
            labelText: recipe
                ? _text(
                    'Ingredients, one per line',
                    'المكوّنات، كل مكوّن في سطر',
                  )
                : _text('Actions, one per line', 'الإجراءات، كل إجراء في سطر'),
          ),
          onChanged: (_) => _proposalRequestId = null,
        ),
        if (recipe)
          TextField(
            enabled: !_busy,
            controller: _proposalSteps,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: _text(
                'Steps, one per line',
                'الخطوات، كل خطوة في سطر',
              ),
            ),
            onChanged: (_) => _proposalRequestId = null,
          ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy ? null : _sendProposal,
          child: Text(_text('Send proposal', 'أرسل المقترح')),
        ),
      ],
    );
  }

  Widget _dayRows(List<SpecialistDay> days) => SizedBox(
    height: days.length <= 3 ? 90.0 * days.length : 270,
    child: ListView.builder(
      primary: false,
      itemCount: days.length,
      itemBuilder: (context, index) {
        final entry = days[index];
        return ListTile(
          title: Text('${_date(entry.date)} · ${_scopeLabel(entry.scope)}'),
          subtitle: Text(_valuesLabel(entry)),
        );
      },
    ),
  );

  String _rowLabel(SpecialistDay day) =>
      '${_date(day.date)} · ${_scopeLabel(day.scope)} · ${_valuesLabel(day)}';

  String _valuesLabel(SpecialistDay day) {
    final number = NumberFormat(
      '0.##',
      Localizations.localeOf(context).toString(),
    );
    return day.metrics.entries
        .map(
          (entry) => '${_metricLabel(entry.key)} ${number.format(entry.value)}',
        )
        .join(' · ');
  }

  String _date(DateTime day) =>
      MaterialLocalizations.of(context).formatMediumDate(day);

  String _periodLabel(SpecialistPeriod selected) =>
      '${_date(selected.from)} – ${_date(selected.through)}';

  String _expiryLabel(String label, DateTime? expiry) {
    if (expiry == null) return label;
    final local = expiry.toLocal();
    final time = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(local));
    return '$label · ${_date(local)} $time';
  }

  String _scopeLabel(SpecialistScope scope) => switch (scope) {
    SpecialistScope.nutrition => _text('Nutrition totals', 'مجاميع التغذية'),
    SpecialistScope.activity => _text('Journal activity', 'النشاط المسجّل'),
    SpecialistScope.sleep => _text('Journal sleep', 'النوم المسجّل'),
    SpecialistScope.progress => _text('Recorded weight', 'الوزن المسجّل'),
  };

  String _metricLabel(String key) => switch (key) {
    'energy_kcal' => _text('Calories (kcal)', 'السعرات (كيلوكالوري)'),
    'protein_g' => _text('Protein (g)', 'البروتين (غ)'),
    'carbohydrate_g' => _text('Carbohydrate (g)', 'الكربوهيدرات (غ)'),
    'fat_g' => _text('Fat (g)', 'الدهون (غ)'),
    'fiber_g' => _text('Fiber (g)', 'الألياف (غ)'),
    'steps' => _text('Steps', 'الخطوات'),
    'active_minutes' => _text('Active minutes', 'دقائق النشاط'),
    'sleep_minutes' => _text('Sleep minutes', 'دقائق النوم'),
    'weight_kg' => _text('Weight (kg)', 'الوزن (كغ)'),
    _ => key,
  };
}
