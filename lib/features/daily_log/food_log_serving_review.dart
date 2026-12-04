part of 'food_log_page.dart';

extension _FoodLogServingReview on _FoodLogPageState {
  Future<void> _addPreviewFood(
    BuildContext context,
    NutritionPickerSearchRow row, {
    required bool quick,
    required _FoodLogRowOrigin origin,
  }) async {
    if (_openingPreview != null) return;
    final authority = ref.read(foodRuntimeSearchAuthorityProvider);
    final diaryVisit = ref.read(diaryDateVisitProvider);
    final date = ref.read(selectedLogDateProvider);
    final destination = mealType;
    final generation = _searchGeneration;
    final voiceRevision = voiceDraft.revision;
    final pending = (id: row.id, token: Object());
    _updateState(() => _openingPreview = pending);
    bool ownsSelection() => identical(_openingPreview?.token, pending.token);
    bool current() =>
        mounted &&
        context.mounted &&
        ownsSelection() &&
        identical(authority, ref.read(foodRuntimeSearchAuthorityProvider)) &&
        identical(diaryVisit, ref.read(diaryDateVisitProvider)) &&
        date == ref.read(selectedLogDateProvider) &&
        destination == mealType &&
        generation == _searchGeneration &&
        identical(origin.visit, _foodRowVisit) &&
        voiceRevision == voiceDraft.revision &&
        (ModalRoute.of(context)?.isCurrent ?? true);

    try {
      final food = await authority.resolvePickerRow(row, isCurrent: current);
      if (!context.mounted || !current()) return;
      if (food == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t(context, 'Could not add food'))),
        );
        return;
      }
      _updateState(() => _openedPreviewFoods[row.id] = food);
      await _addFood(context, food, quick: quick, origin: origin);
    } finally {
      if (mounted && ownsSelection()) {
        _updateState(() => _openingPreview = null);
      }
    }
  }

  Future<T?> _showServingReview<T>({
    required BuildContext context,
    required Object diaryVisit,
    required WidgetBuilder builder,
  }) async {
    // Food Log can sit inside a nested navigator beneath this root dialog.
    _updateState(() => _activeServingReviews++);
    try {
      return await showDialog<T>(
        context: context,
        builder: (_) => DiaryRouteDay.inheritForOverlay(
          context,
          Consumer(
            builder: (context, ref, child) {
              if (identical(diaryVisit, ref.watch(diaryDateVisitProvider))) {
                return child!;
              }
              final route = ModalRoute.of(context);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (route != null && route.isActive) {
                  route.navigator?.removeRoute(route);
                }
              });
              return const SizedBox.shrink();
            },
            child: Builder(builder: builder),
          ),
        ),
      );
    } finally {
      if (mounted) _updateState(() => _activeServingReviews--);
    }
  }

  FirstUseContextCoachmark _foodLogServingQuantityGuide(
    BuildContext dialogContext, {
    required VoidCallback onSkip,
  }) => FirstUseContextCoachmark(
    key: const Key('food-log-quantity-guide'),
    compact: true,
    title: _foodTourText(
      dialogContext,
      en: 'Make it accurate',
      ar: 'خلّي الكمية دقيقة',
      fr: 'Soyez précis',
      es: 'Ajusta la cantidad',
      tr: 'Miktarı doğru gir',
    ),
    message: _foodTourText(
      dialogContext,
      en: 'Adjust the serving size, then confirm below. No food is saved until you press Add.',
      ar: 'عدّل حجم الحصة ثم أكّد بالأسفل. لن نحفظ شيئًا قبل الضغط على إضافة.',
      fr: 'Ajustez la portion et confirmez avec Ajouter.',
      es: 'Ajusta la porción y confirma con Añadir.',
      tr: 'Porsiyonu ayarla ve Ekle ile onayla.',
    ),
    icon: Icons.scale_rounded,
    accent: const Color(0xFFFFDB95),
    onSkip: onSkip,
    skipKey: const Key('food-log-quantity-guide-skip'),
  );

  FirstUseContextCoachmark _foodLogServingSaveGuide(
    BuildContext dialogContext, {
    required VoidCallback onSkip,
  }) => FirstUseContextCoachmark(
    key: const Key('food-log-save-guide'),
    compact: true,
    title: _foodTourText(
      dialogContext,
      en: 'Ready to save?',
      ar: 'جاهز لحفظ وجبتك؟',
      fr: 'Prêt à enregistrer ?',
      es: '¿Listo para guardar?',
      tr: 'Kaydetmeye hazır mısın?',
    ),
    message: _foodTourText(
      dialogContext,
      en: 'Review your portion, then tap Add. Your meal is saved only after confirmation.',
      ar: 'راجع الكمية ثم اضغط إضافة. نحفظ وجبتك بعد تأكيدك فقط.',
      fr: 'Vérifiez la portion, puis appuyez sur Ajouter.',
      es: 'Revisa la porción y pulsa Añadir.',
      tr: 'Porsiyonu kontrol et ve Ekle’ye dokun.',
    ),
    icon: Icons.check_circle_outline_rounded,
    onSkip: onSkip,
    skipKey: const Key('food-log-save-guide-skip'),
  );
}
