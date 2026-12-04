part of 'meal_planner_page.dart';

extension _PlannerGroceryPartnerReview on _MealPlannerPageState {
  Future<void> _reviewGroceryOnInstacart(
    PlannerGroceryExport export,
    PlannerGroceryPartnerAccess partner,
    _PlannerCopy copy,
  ) async {
    final repository = _boundRepository;
    if (!_canEditGroceries || repository == null || _groceryPartnerInFlight) {
      return;
    }
    final visit = _loadEpoch;
    final snapshot = _readSnapshot;
    bool current() =>
        _canEditGroceries &&
        _isCurrent(visit, repository) &&
        identical(_readSnapshot, snapshot) &&
        identical(
          ref.read(plannerGroceryPartnerAccessProvider).asData?.value,
          partner,
        );
    if (!current()) return;

    final needed = export.items.where((item) => item.needsPurchase).toList();
    _updateMealPlannerState(() => _groceryPartnerInFlight = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => Consumer(
          builder: (dialogContext, dialogRef, child) {
            final owner = dialogRef.watch(preferencesRepositoryProvider);
            final access = dialogRef.watch(plannerGroceryPartnerAccessProvider);
            final active =
                identical(owner, repository) &&
                identical(access.asData?.value, partner) &&
                current();
            return BilPearlMaterialAlertDialog(
              title: Text(_groceryPartnerText(copy, 'Review on Instacart')),
              scrollable: true,
              content: active
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_groceryPartnerText(copy, 'Grocery disclosure')),
                        const SizedBox(height: 12),
                        for (final item in needed)
                          if (item.item.measurement case final unit?)
                            Text(
                              '${item.item.title} · ${_stockAmount(item.remaining, unit, copy)}',
                            ),
                      ],
                    )
                  : Text(_groceryPartnerText(copy, 'Grocery link unavailable')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: Text(
                    MaterialLocalizations.of(dialogContext).cancelButtonLabel,
                  ),
                ),
                if (active)
                  FilledButton(
                    key: const Key('confirm-meal-plan-instacart-review'),
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: Text(_groceryPartnerText(copy, 'Open on Instacart')),
                  ),
              ],
            );
          },
        ),
      );
      if (confirmed != true || !current()) return;
      final link = await partner.connector.createReviewLink(
        list: export,
        verifiedMarket: partner.market,
        platform: partner.platform,
        userConfirmed: true,
        isCurrent: current,
      );
      if (!current()) return;
      if (link == null ||
          !await launchUrl(link, mode: LaunchMode.externalApplication)) {
        if (current()) {
          _showWeekEditMessage(
            _groceryPartnerText(copy, 'Grocery link unavailable'),
          );
        }
      }
    } on Object {
      if (current()) {
        _showWeekEditMessage(
          _groceryPartnerText(copy, 'Grocery link unavailable'),
        );
      }
    } finally {
      if (mounted) {
        _updateMealPlannerState(() => _groceryPartnerInFlight = false);
      }
    }
  }
}

String _groceryPartnerText(_PlannerCopy copy, String key) {
  final language = copy.language.split('-').first;
  return _groceryPartnerLabels[language]?[key] ??
      _groceryPartnerLabels['en']![key]!;
}

const _groceryPartnerLabels = <String, Map<String, String>>{
  'en': {
    'Review on Instacart': 'Review on Instacart',
    'Open on Instacart': 'Open on Instacart',
    'Grocery disclosure':
        'BIL sends the items and amounts below. Review current prices, availability and substitutions on Instacart before deciding to buy.',
    'Grocery link unavailable':
        'The shopping link is unavailable. You can still copy or share your list.',
  },
  'ar': {
    'Review on Instacart': 'راجع قائمتك على Instacart',
    'Open on Instacart': 'افتح في Instacart',
    'Grocery disclosure':
        'يرسل BIL الأصناف والكميات أدناه. راجع الأسعار الحالية والتوفر والبدائل على Instacart قبل أن تقرر الشراء.',
    'Grocery link unavailable':
        'رابط التسوق غير متاح حاليًا. يمكنك نسخ القائمة أو مشاركتها.',
  },
  'fr': {
    'Review on Instacart': 'Vérifier la liste sur Instacart',
    'Open on Instacart': 'Ouvrir dans Instacart',
    'Grocery disclosure':
        'BIL transmet les articles et quantités ci-dessous. Vérifiez les prix, la disponibilité et les produits de remplacement sur Instacart avant d’acheter.',
    'Grocery link unavailable':
        'Le lien est indisponible. Vous pouvez toujours copier ou partager votre liste.',
  },
  'es': {
    'Review on Instacart': 'Revisar la lista en Instacart',
    'Open on Instacart': 'Abrir en Instacart',
    'Grocery disclosure':
        'BIL envía los artículos y las cantidades de abajo. Revisa el precio, la disponibilidad y las alternativas en Instacart antes de comprar.',
    'Grocery link unavailable':
        'El enlace no está disponible. Puedes copiar o compartir la lista.',
  },
};
