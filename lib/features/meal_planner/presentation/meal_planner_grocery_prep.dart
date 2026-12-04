part of 'meal_planner_page.dart';

extension _PlannerGroceryPrep on _MealPlannerPageState {
  List<PlannerGroceryItem> _groceryItems(
    WeeklyMealPlan? plan,
    MealPlanPreferences preferences,
    Map<String, RecipeCatalogDetail> details,
    String locale,
  ) {
    final rows = <String, PlannerGroceryItem>{
      if (plan != null)
        for (final item in _engine.groceryList(plan, preferences).entries)
          item.key: PlannerGroceryItem(item.key, item.key, item.value),
      if (plan != null)
        for (final item in releasedGroceries(
          plan,
          preferences.servings,
          details,
          locale,
        ))
          item.key: item,
    };
    for (final supplement in _recipeGroceries.values.expand((items) => items)) {
      final ingredient = supplement.ingredientId!;
      final previous = rows[supplement.key];
      rows[supplement.key] = PlannerGroceryItem(
        supplement.key,
        RecipeContentLocalizer.ingredientName(ingredient, locale),
        (previous?.amount ?? 0) + supplement.amount,
        grams: true,
        ingredientId: ingredient,
      );
    }
    return rows.values.toList();
  }

  Widget _grocery(_PlannerCopy copy) {
    final plan = _plan;
    final items = _groceryItems(
      plan,
      _planPreferences,
      _releasedDetails,
      copy.language,
    )..sort((a, b) => a.title.compareTo(b.title));
    final offPlanStock = _offPlanHomeStock(items, copy);
    if (items.isEmpty &&
        offPlanStock.isEmpty &&
        plan == null &&
        _recipeGroceries.isEmpty) {
      return Center(child: Text(copy.text('generateFirst')));
    }
    final incomplete = (plan?.meals ?? const <PlannedMeal>[]).any(
      (meal) =>
          meal.releaseFingerprint != null &&
          !_releasedDetails.containsKey(meal.recipeId),
    );
    final editable = _canEditGroceries;
    final coverage = _groceryCoverage(items, copy);
    final sections = <PlannerGrocerySection, List<PlannerGroceryItem>>{};
    for (final item in items) {
      (sections[item.section] ??= []).add(item);
    }
    final canExport = editable && !incomplete && items.isNotEmpty;
    final export = canExport ? _groceryExport(copy, sections, coverage) : null;
    final partner = export == null
        ? null
        : ref.watch(plannerGroceryPartnerAccessProvider).asData?.value;
    final readyForPartner =
        partner != null &&
        partner.connector.availability(
              list: export!,
              verifiedMarket: partner.market,
              platform: partner.platform,
            ) ==
            PlannerGroceryPartnerAvailability.ready;
    final copyLabels =
        _groceryCopyLabels[copy.language] ?? _groceryCopyLabels['en']!;
    return _pinnedPlannerList(
      copy,
      title: 'groceryTitle',
      description: 'groceryBody',
      children: [
        if (incomplete) Text(copy.text('missingRecipe')),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            Builder(
              builder: (anchor) => OutlinedButton.icon(
                key: const Key('share-meal-plan-grocery-list'),
                // Export only the confirmed owner-scoped grocery state.
                onPressed: export == null
                    ? null
                    : () => _shareGrocery(anchor, copy, export),
                icon: const Icon(Icons.ios_share_outlined),
                label: Text(copy.text('shareGrocery')),
              ),
            ),
            OutlinedButton.icon(
              key: const Key('copy-meal-plan-grocery-list'),
              onPressed: export == null
                  ? null
                  : () => _reviewAndCopyGrocery(export, copyLabels),
              icon: const Icon(Icons.copy_outlined),
              label: Text(copyLabels.$1),
            ),
            if (readyForPartner)
              OutlinedButton.icon(
                key: const Key('review-meal-plan-on-instacart'),
                onPressed: _groceryPartnerInFlight
                    ? null
                    : () => _reviewGroceryOnInstacart(export, partner, copy),
                icon: const Icon(Icons.open_in_new_rounded),
                label: Text(_groceryPartnerText(copy, 'Review on Instacart')),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (offPlanStock.isNotEmpty) ...[
          Semantics(
            header: true,
            child: Text(
              copy.text('atHome'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          for (final item in offPlanStock) _offPlanHomeStockRow(item, copy),
        ],
        for (final section in PlannerGrocerySection.values)
          if (sections[section] case final rows?) ...[
            Semantics(
              header: true,
              child: Text(
                copy.text(section.name),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final item in rows)
              Row(
                children: [
                  Expanded(
                    child: CheckboxListTile(
                      key: ValueKey(item.key),
                      value: _checkedGrocery.contains(item.key),
                      onChanged: !editable
                          ? null
                          : (value) => _setGroceryStatus(
                              item.key,
                              value == true
                                  ? PlannerGroceryStatus.purchased
                                  : PlannerGroceryStatus.needed,
                            ),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(item.title),
                      subtitle: Text(
                        _groceryCoverageText(item, copy, coverage[item.key]!),
                      ),
                    ),
                  ),
                  if (item.measurement != null ||
                      _homeInventory?.stockByKey.containsKey(item.key) ==
                          true ||
                      _homeInventory?.lastStockUseByKey.containsKey(item.key) ==
                          true)
                    IconButton(
                      key: ValueKey('edit-stock-${item.key}'),
                      tooltip: copy.pantryText('pantryEdit'),
                      onPressed: editable ? () => _editStock(copy, item) : null,
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  IconButton(
                    key: ValueKey('pantry-${item.key}'),
                    tooltip: copy.text(
                      _pantryGrocery.contains(item.key)
                          ? 'markNeeded'
                          : 'markAtHome',
                    ),
                    isSelected: _pantryGrocery.contains(item.key),
                    icon: const Icon(Icons.home_outlined),
                    selectedIcon: const Icon(Icons.home),
                    onPressed: !editable
                        ? null
                        : () => _setGroceryStatus(
                            item.key,
                            _pantryGrocery.contains(item.key)
                                ? PlannerGroceryStatus.needed
                                : PlannerGroceryStatus.atHome,
                          ),
                  ),
                ],
              ),
          ],
      ],
    );
  }

  PlannerGroceryExport _groceryExport(
    _PlannerCopy copy,
    Map<PlannerGrocerySection, List<PlannerGroceryItem>> sections,
    Map<String, ({double covered, double remaining})> coverage,
  ) {
    final title = copy.text('groceryTitle');
    final lines = <String>[
      title,
      '',
      for (final section in PlannerGrocerySection.values)
        if (sections[section] case final rows?) ...[
          copy.text(section.name),
          for (final item in rows)
            '${item.title} · ${_groceryCoverageText(item, copy, coverage[item.key]!, share: true)}',
          '',
        ],
      '',
      copy.text('shareNotice'),
    ];
    return PlannerGroceryExport(
      title: title,
      text: lines.join('\n'),
      items: [
        for (final item in sections.values.expand((rows) => rows))
          PlannerGroceryExportItem(
            item: item,
            remaining: coverage[item.key]!.remaining,
            purchased: _checkedGrocery.contains(item.key),
            markedAtHome:
                _pantryGrocery.contains(item.key) &&
                coverage[item.key]!.covered == 0,
          ),
      ],
    );
  }

  Future<void> _shareGrocery(
    BuildContext anchor,
    _PlannerCopy copy,
    PlannerGroceryExport export,
  ) async {
    try {
      final box = anchor.findRenderObject() as RenderBox?;
      final origin = box != null && box.hasSize
          ? box.localToGlobal(Offset.zero) & box.size
          : null;
      await SharePlus.instance.share(
        ShareParams(text: export.text, sharePositionOrigin: origin),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(copy.text('shareFailed'))));
    }
  }

  Future<void> _reviewAndCopyGrocery(
    PlannerGroceryExport export,
    (String, String, String) labels,
  ) async {
    final repository = _boundRepository;
    if (!_canEditGroceries || repository == null) return;
    final visit = _loadEpoch;
    final snapshot = _readSnapshot;
    bool current() =>
        _canEditGroceries &&
        _isCurrent(visit, repository) &&
        identical(snapshot, _readSnapshot);
    if (!current()) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Consumer(
        builder: (dialogContext, ref, child) {
          final owner = ref.watch(preferencesRepositoryProvider);
          final active = identical(owner, repository) && current();
          return BilPearlMaterialAlertDialog(
            title: Text(export.title),
            scrollable: true,
            content: active
                ? Text(export.text, key: const Key('grocery-copy-review-text'))
                : Text(labels.$3),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(
                  MaterialLocalizations.of(dialogContext).cancelButtonLabel,
                ),
              ),
              if (active)
                FilledButton(
                  key: const Key('confirm-copy-meal-plan-grocery-list'),
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: Text(labels.$1),
                ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !current()) return;
    try {
      await Clipboard.setData(ClipboardData(text: export.text));
      if (current()) _showWeekEditMessage(labels.$2);
    } on Object {
      if (current()) _showWeekEditMessage(labels.$3);
    }
  }

  Widget _prep(_PlannerCopy copy) {
    final plan = _plan;
    if (plan == null) return Center(child: Text(copy.text('generateFirst')));
    return _pinnedPlannerList(
      copy,
      title: 'prepTitle',
      description: 'prepBody',
      children: [
        ...plan.meals.map((meal) {
          final dayLabel = MaterialLocalizations.of(
            context,
          ).formatMediumDate(plan.dateFor(meal));
          final released = _releasedDetails[meal.recipeId];
          if (released != null) {
            final steps =
                (released.localization(copy.language)['steps'] as List)
                    .cast<String>();
            return BilPearlMaterialCard(
              child: ExpansionTile(
                title: Text(
                  '$dayLabel — ${released.summary.titleFor(copy.language)}',
                ),
                subtitle: Text(
                  '${released.summary.totalMinutes} ${copy.text('minutes')}',
                ),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                children: [
                  for (final step in steps.indexed)
                    Text('${step.$1 + 1}. ${step.$2}'),
                ],
              ),
            );
          }
          final recipe = meal.releaseFingerprint == null
              ? recipeById(meal.recipeId)
              : null;
          final details = recipe == null
              ? null
              : plannerRecipeDetails[recipe.id];
          if (recipe == null || details == null) {
            return BilPearlMaterialCard(
              child: ListTile(
                title: Text(copy.text('missingRecipe')),
                subtitle: Text(dayLabel),
              ),
            );
          }
          return BilPearlMaterialCard(
            child: ExpansionTile(
              title: Text(
                '$dayLabel — ${PlannerRecipeDisplay.title(recipe, copy.language)}',
              ),
              subtitle: Text(
                '${copy.text('prep')}: ${details.prepMinutes} ${copy.text('minutes')} • '
                '${copy.text('cook')}: ${recipe.minutes} ${copy.text('minutes')}',
              ),
              childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,

              trailing: const BilCrystalExpansionIndicator(),
              children: details.steps.indexed
                  .map(
                    (step) => Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('${step.$1 + 1}. ${step.$2}'),
                    ),
                  )
                  .toList(growable: false),
            ),
          );
        }),
      ],
    );
  }
}

const _groceryCopyLabels = <String, (String, String, String)>{
  'en': ('Copy list', 'Shopping list copied.', 'Could not copy the list.'),
  'ar': ('نسخ القائمة', 'نُسخت قائمة المشتريات.', 'تعذّر نسخ القائمة.'),
  'fr': (
    'Copier la liste',
    'Liste de courses copiée.',
    'Impossible de copier la liste.',
  ),
  'es': (
    'Copiar lista',
    'Lista de la compra copiada.',
    'No se pudo copiar la lista.',
  ),
  'tr': (
    'Listeyi kopyala',
    'Alışveriş listesi kopyalandı.',
    'Liste kopyalanamadı.',
  ),
  'de': (
    'Liste kopieren',
    'Einkaufsliste kopiert.',
    'Liste konnte nicht kopiert werden.',
  ),
  'it': (
    'Copia lista',
    'Lista della spesa copiata.',
    'Impossibile copiare la lista.',
  ),
  'pt-BR': (
    'Copiar lista',
    'Lista de compras copiada.',
    'Não foi possível copiar a lista.',
  ),
  'pt-PT': (
    'Copiar lista',
    'Lista de compras copiada.',
    'Não foi possível copiar a lista.',
  ),
  'ur': (
    'فہرست کاپی کریں',
    'خریداری کی فہرست کاپی ہوگئی۔',
    'فہرست کاپی نہیں ہو سکی۔',
  ),
  'fa': ('کپی فهرست', 'فهرست خرید کپی شد.', 'کپی فهرست ممکن نبود.'),
  'hi': (
    'सूची कॉपी करें',
    'खरीदारी सूची कॉपी हो गई।',
    'सूची कॉपी नहीं हो सकी।',
  ),
  'id': (
    'Salin daftar',
    'Daftar belanja disalin.',
    'Daftar tidak dapat disalin.',
  ),
  'ms': (
    'Salin senarai',
    'Senarai beli-belah disalin.',
    'Senarai tidak dapat disalin.',
  ),
  'ja': ('リストをコピー', '買い物リストをコピーしました。', 'リストをコピーできませんでした。'),
  'ko': ('목록 복사', '장보기 목록을 복사했습니다.', '목록을 복사할 수 없습니다.'),
  'zh-Hans': ('复制清单', '购物清单已复制。', '无法复制清单。'),
  'zh-Hant': ('複製清單', '購物清單已複製。', '無法複製清單。'),
  'ru': (
    'Копировать список',
    'Список покупок скопирован.',
    'Не удалось скопировать список.',
  ),
  'bn': (
    'তালিকা কপি করুন',
    'কেনাকাটার তালিকা কপি হয়েছে।',
    'তালিকা কপি করা যায়নি।',
  ),
  'vi': (
    'Sao chép danh sách',
    'Đã sao chép danh sách mua sắm.',
    'Không thể sao chép danh sách.',
  ),
  'th': ('คัดลอกรายการ', 'คัดลอกรายการซื้อของแล้ว', 'คัดลอกรายการไม่ได้'),
  'pl': (
    'Kopiuj listę',
    'Skopiowano listę zakupów.',
    'Nie udało się skopiować listy.',
  ),
  'nl': (
    'Lijst kopiëren',
    'Boodschappenlijst gekopieerd.',
    'Kan de lijst niet kopiëren.',
  ),
  'uk': (
    'Копіювати список',
    'Список покупок скопійовано.',
    'Не вдалося скопіювати список.',
  ),
};
