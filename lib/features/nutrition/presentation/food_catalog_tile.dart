part of '../food_page.dart';

class _FoodTile extends ConsumerStatefulWidget {
  const _FoodTile({
    super.key,
    required this.row,
    required this.onChanged,
    required this.isCurrent,
    this.displayLocaleTag,
  });
  final NutritionPickerSearchRow row;
  final Future<void> Function() onChanged;
  final bool Function() isCurrent;
  final String? displayLocaleTag;

  @override
  ConsumerState<_FoodTile> createState() => _FoodTileState();
}

class _FoodTileState extends ConsumerState<_FoodTile> {
  bool _resolving = false;

  Future<void> _edit(Food food) async {
    final repository = ref.read(foodRepositoryProvider);
    bool current() =>
        mounted && identical(repository, ref.read(foodRepositoryProvider));
    final saved = await showEditCustomFoodDialog(
      context,
      repository: repository,
      food: food,
      isCurrent: current,
    );
    if (!saved || !current()) return;
    await widget.onChanged();
  }

  Future<void> _delete(Food food) async {
    var busy = false;
    String? error;
    final deleted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          return PopScope(
            canPop: !busy,
            child: BilPearlMaterialAlertDialog(
              title: Text(context.strings.text('Delete custom food?')),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.strings.text(
                      'Existing meal history keeps its nutrition snapshot. This food will no longer appear in search.',
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () => Navigator.pop(dialogContext, false),
                  child: Text(context.strings.text('Cancel')),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setDialogState(() {
                            busy = true;
                            error = null;
                          });
                          try {
                            final localFoodUuid = food.uuid;
                            await ref
                                .read(foodRepositoryProvider)
                                .deleteCustomFood(food.id);
                            await ref
                                .read(communityFoodSyncServiceProvider)
                                .withdrawFood(localFoodUuid);
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext, true);
                            }
                          } catch (_) {
                            if (dialogContext.mounted) {
                              setDialogState(() {
                                busy = false;
                                error = context.strings.text(
                                  'Could not delete this food. Try again.',
                                );
                              });
                            }
                          }
                        },
                  child: busy
                      ? const SizedBox.square(
                          dimension: 20,
                          child: BilFeatureWelcomeStatus(),
                        )
                      : Text(context.strings.text('Delete')),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (deleted == true) {
      await widget.onChanged();
    }
  }

  Future<void> _withFood(Future<void> Function(Food food) action) async {
    final row = widget.row;
    final isCurrent = widget.isCurrent;
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    bool current() =>
        mounted &&
        widget.row.id == row.id &&
        isCurrent() &&
        identical(authority, ref.read(foodRuntimeSearchAuthorityProvider)) &&
        (ModalRoute.of(context)?.isCurrent ?? true);

    if (_resolving || !current()) return;
    if (row case SavedNutritionPickerRow(:final food)) {
      if (food.deletedAt == null) await action(food);
      return;
    }

    setState(() => _resolving = true);
    final food = await authority.resolvePickerRow(row, isCurrent: current);
    if (!mounted) return;
    setState(() => _resolving = false);
    if (!current()) return;
    if (food == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nutritionText(
              context,
              'Food details are unavailable. Try again.',
              'تعذّر تحميل تفاصيل هذا الطعام. حاول مجددًا.',
            ),
          ),
        ),
      );
      return;
    }
    await action(food);
  }

  Future<void> _openDetails(Food food, String localeTag) async {
    final labelValueScope = ProviderScope.containerOf(context);
    final t = context.strings.text;
    final barcode = BarcodeIdentity.parse(food.barcode ?? '');
    final canSuggestCorrection =
        food.verified && !food.isCustom && barcode.isValid;
    final displayName = _catalogDisplayName(
      SavedNutritionPickerRow(food),
      localeTag,
    );
    final arabic = localeTag == 'ar';
    final servingText = _catalogServingText(
      food.servingSize,
      food.servingUnit,
      localeTag,
    );
    await showBilPearlBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 720),
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          24 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height - 96,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GoogleFoodNameText(
                  name: food.name,
                  arabicName: food.arabicName,
                  localeTag: localeTag,
                  isCustom: food.isCustom,
                  source: food.source,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (displayName != food.name && !arabic) Text(food.name),
                const SizedBox(height: 12),
                // Provenance labels are authoritative identifiers, not UI
                // copy. Translating them can alter the cited dataset and
                // also routes arbitrary catalog data through RuntimeCopy.
                Text('${t('Source')}: ${food.source}'),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    icon: const Icon(Icons.menu_book_outlined),
                    label: Text(t('Sources')),
                    onPressed: () async {
                      final source = Uri.tryParse(food.source.trim());
                      final link =
                          source?.scheme == 'https' && source!.host.isNotEmpty
                          ? source
                          : food.source.contains('USDA')
                          ? Uri.parse('https://fdc.nal.usda.gov/')
                          : null;
                      if (link != null) {
                        final opened = await launchUrl(
                          link,
                          mode: LaunchMode.externalApplication,
                        );
                        if (opened || !context.mounted) return;
                      }
                      if (!context.mounted) return;
                      await showDialog<void>(
                        context: context,
                        builder: (context) => BilPearlMaterialAlertDialog(
                          title: Text(t('Source')),
                          content: SelectableText(food.source),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(t('OK')),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Text(
                  food.verified
                      ? t('Verified catalog record')
                      : t('Not independently verified'),
                ),
                Text(
                  '${t('Normalized serving')}: ${servingText ?? food.servingSize.toStringAsFixed(0)}',
                ),
                Text('${t('Updated locally')}: ${food.updatedAt.toLocal()}'),
                const SizedBox(height: 12),
                _FoodNutrientDetails(food: food),
                UncontrolledProviderScope(
                  container: labelValueScope,
                  child: ConfirmedPrintedLabelFacts(
                    food: food,
                    quantity: food.servingSize,
                    unit: food.servingUnit,
                    displayedName: food.name,
                  ),
                ),
                if (canSuggestCorrection)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () async {
                        final submitted =
                            await showProductReviewSubmissionDialog(
                              context,
                              barcode: barcode.digits,
                              suggestedProduct: ProductIdentity(
                                barcode: barcode.digits,
                                kind: ProductKind.food,
                                name: food.name,
                                arabicName: food.arabicName,
                                source: food.source,
                                confidence: ProductIdentityConfidence.high,
                              ),
                              isLabelBackedCorrection: true,
                            );
                        if (!submitted || !context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              nutritionText(
                                context,
                                'Find the correction in your submissions.',
                                'ستجد التصحيح في مساهماتك.',
                              ),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.fact_check_outlined),
                      label: Text(
                        nutritionText(
                          context,
                          'Suggest a product correction',
                          'اقتراح تصحيح للمنتج',
                        ),
                      ),
                    ),
                  ),
                if (food.isCustom) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                            _edit(food);
                          },
                          icon: const Icon(Icons.edit_outlined),
                          label: Text(t('Edit custom food')),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                            _delete(food);
                          },
                          icon: const Icon(Icons.delete_outline),
                          label: Text(t('Delete')),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _catalogDisplayName(NutritionPickerSearchRow row, String localeTag) =>
      FoodPresentationLocalizer.foodName(
        name: row.name,
        arabicName: row.arabicName,
        localeTag: localeTag,
        isCustom: row.isCustom,
        source: row.sourceLabel,
        allowCloudTranslation: true,
      );

  String? _catalogServingText(double amount, String unit, String localeTag) =>
      FoodPresentationLocalizer.browseServingText(
        amount: amount.toStringAsFixed(0),
        unit: unit,
        localeTag: localeTag,
      );

  @override
  Widget build(BuildContext context) {
    final t = context.strings.text;
    final row = widget.row;
    final favorite = ref.watch(
      favoriteFoodsProvider.select(
        (state) =>
            state.asData?.value.any((food) => food.uuid == row.id) ?? false,
      ),
    );
    final localeTag =
        widget.displayLocaleTag ??
        Localizations.localeOf(context).toLanguageTag();
    final displayName = _catalogDisplayName(row, localeTag);
    final arabic = localeTag == 'ar';
    final servingText = _catalogServingText(
      row.servingSize,
      row.servingUnit,
      localeTag,
    );
    return BilPearlMaterialCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ListTile(
        onTap: _resolving
            ? null
            : () => _withFood((food) => _openDetails(food, localeTag)),
        title: GoogleFoodNameText(
          name: row.name,
          arabicName: row.arabicName,
          localeTag: localeTag,
          isCustom: row.isCustom,
          source: row.sourceLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (displayName != row.name && !arabic)
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(row.name),
              ),
            const SizedBox(height: 8),
            _CompactFoodNutrientSummary(values: _compactCatalogNutrients(row)),
            const SizedBox(height: 6),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                '${servingText ?? '${row.servingSize.toStringAsFixed(0)} ${row.servingUnit}'} · '
                '${row.sourceLabel} · '
                '${t(row.verified ? 'verified' : 'unverified')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        isThreeLine: false,
        contentPadding: const EdgeInsetsDirectional.fromSTEB(14, 4, 8, 4),
        minVerticalPadding: 6,
        trailing: IconButton(
          tooltip: t(favorite ? 'Remove favorite' : 'Add favorite'),
          icon: _resolving
              ? const SizedBox.square(
                  dimension: 20,
                  child: BilFeatureWelcomeStatus(),
                )
              : Icon(favorite ? Icons.favorite : Icons.favorite_border),
          onPressed: _resolving
              ? null
              : () => _withFood(
                  (food) => ref
                      .read(foodRepositoryProvider)
                      .setFavorite(food.id, !favorite),
                ),
        ),
      ),
    );
  }
}
