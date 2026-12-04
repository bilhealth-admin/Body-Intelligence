part of '../food_page.dart';

extension _FoodPageActions on _FoodPageState {
  Future<void> _createFood([String? initialBarcode]) async {
    final repository = ref.read(foodRepositoryProvider);
    bool current() =>
        mounted && identical(repository, ref.read(foodRepositoryProvider));
    final created = await showCreateCustomFoodDialog(
      context,
      repository: repository,
      isCurrent: current,
      initialBarcode: initialBarcode,
    );
    if (created == null || !current()) return;
    await _runSearch(search.text);
  }

  Future<void> _cameraBarcodeLookup() async {
    final repository = ref.read(foodRepositoryProvider);
    bool sameOwner() => identical(repository, ref.read(foodRepositoryProvider));

    if (!await requestPremiumBarcodeAccess(context, ref) ||
        !mounted ||
        !sameOwner()) {
      return;
    }
    final permission = await requestFoodCameraPermission(
      context,
      policy: const BilRuntimePermissionPolicy(),
      isCurrent: sameOwner,
    );
    if (permission != FoodCameraPermissionResult.camera ||
        !mounted ||
        !sameOwner()) {
      return;
    }
    final barcode = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const FoodBarcodeScannerPage()),
    );
    if (barcode == null || barcode.isEmpty || !mounted || !sameOwner()) return;
    await _lookupBarcodeValue(barcode, isCurrent: sameOwner);
  }

  Future<void> _lookupBarcodeValue(
    String barcode, {
    bool Function()? isCurrent,
  }) async {
    bool sameOwner() => isCurrent?.call() ?? true;
    if (!mounted || !sameOwner()) return;
    final labelScope = ProviderScope.containerOf(context);
    final t = context.strings.text;
    final barcodeCopy = BarcodeRuntimeCopy.of(
      Localizations.localeOf(context).toLanguageTag(),
    );
    final outcome = await ref
        .read(foodRuntimeSearchAuthorityProvider)
        .lookupBarcodeJourney(barcode);

    if (!mounted || !sameOwner()) return;

    if (outcome.invalid) {
      await showDialog<void>(
        context: context,
        builder: (context) => BilPearlAlertDialog(
          title: Text(barcodeCopy.invalidTitle),
          content: Text(barcodeCopy.invalidBody),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t('OK')),
            ),
          ],
        ),
      );
      return;
    }

    if (outcome.found) {
      _retireCatalogSearch();
      search.text = outcome.normalizedBarcode;
      _mutateFoodPage(() {
        results = _savedRows(outcome.foods);
        runtimeSearchPending = false;
        runtimeSearchState = switch (outcome.source) {
          FoodRuntimeSearchSource.catalogAndLocal =>
            _RuntimeSearchUiState.catalogAndLocal,
          FoodRuntimeSearchSource.localOnly => _RuntimeSearchUiState.localOnly,
          FoodRuntimeSearchSource.localFallback =>
            _RuntimeSearchUiState.localFallback,
        };
      });
      return;
    }

    if (outcome.product case final product?) {
      final arabic = Localizations.localeOf(context).languageCode == 'ar';
      final action = await showDialog<_UnverifiedBarcodeAction>(
        context: context,
        builder: (context) => BilPearlAlertDialog(
          title: Text(
            productKindLabel(
              product.kind,
              arabic: arabic,
              languageCode: Localizations.localeOf(context).languageCode,
            ),
          ),
          content: Text(
            productIdentityExplanation(
              product,
              arabic: arabic,
              languageCode: Localizations.localeOf(context).languageCode,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, _UnverifiedBarcodeAction.submitReview),
              child: Text(
                nutritionText(context, 'Submit for review', 'إرسال للمراجعة'),
              ),
            ),
            if (product.hasNutritionUse)
              TextButton(
                onPressed: () =>
                    Navigator.pop(context, _UnverifiedBarcodeAction.createFood),
                child: Text(
                  nutritionText(
                    context,
                    'Enter label values',
                    'أدخل قيم الملصق',
                  ),
                ),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t('OK')),
            ),
          ],
        ),
      );
      if (!mounted || !sameOwner()) return;
      if (action == _UnverifiedBarcodeAction.submitReview) {
        await showProductReviewSubmissionDialog(
          context,
          barcode: outcome.normalizedBarcode,
          suggestedProduct: product,
        );
      } else if (action == _UnverifiedBarcodeAction.createFood) {
        await _createFood(outcome.normalizedBarcode);
      }
      return;
    }

    _mutateFoodPage(() {
      runtimeSearchState = outcome.degraded
          ? _RuntimeSearchUiState.localFallback
          : _RuntimeSearchUiState.localOnly;
    });

    final action = await showDialog<_UnverifiedBarcodeAction>(
      context: context,
      builder: (context) => UncontrolledProviderScope(
        container: labelScope,
        child: Consumer(
          builder: (context, ref, _) => BilPearlAlertDialog(
            title: Text(
              outcome.degraded
                  ? t('Catalog unavailable')
                  : t('Barcode not found'),
            ),
            content: Text(
              outcome.degraded
                  ? t(
                      'The verified catalog could not be reached. BIL will not invent nutrition values. You can create this product from its label, or try again later.',
                    )
                  : t(
                      'No verified product matched this barcode. BIL will not invent nutrition values. You can create a food from the product label and the barcode will be prefilled.',
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () =>
                    Navigator.pop(context, _UnverifiedBarcodeAction.dismiss),
                child: Text(t('Not now')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(
                  context,
                  _UnverifiedBarcodeAction.submitReview,
                ),
                child: Text(
                  nutritionText(context, 'Submit for review', 'إرسال للمراجعة'),
                ),
              ),
              TextButton.icon(
                onPressed: () => Navigator.pop(
                  context,
                  _UnverifiedBarcodeAction.scanProductLabel,
                ),
                icon: const Icon(Icons.document_scanner_rounded),
                label: Text(
                  nutritionText(
                    context,
                    'Analyze food photo (estimate)',
                    'حلّل صورة الطعام (تقدير)',
                  ),
                ),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(context, _UnverifiedBarcodeAction.createFood),
                child: Text(
                  nutritionText(
                    context,
                    'Enter label values',
                    'أدخل قيم الملصق',
                  ),
                ),
              ),
              if (ref.watch(nutritionLabelCapabilityProvider).asData?.value ==
                  true)
                TextButton.icon(
                  key: const Key('barcode-read-printed-label'),
                  onPressed: () => Navigator.pop(
                    context,
                    _UnverifiedBarcodeAction.readPrintedLabel,
                  ),
                  icon: const Icon(Icons.document_scanner_outlined),
                  label: Text(
                    nutritionText(
                      context,
                      'Read nutrition label',
                      'قراءة الملصق الغذائي',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || !sameOwner()) return;
    if (action == _UnverifiedBarcodeAction.submitReview) {
      await showProductReviewSubmissionDialog(
        context,
        barcode: outcome.normalizedBarcode,
      );
    } else if (action == _UnverifiedBarcodeAction.createFood) {
      await _createFood(outcome.normalizedBarcode);
    } else if (action == _UnverifiedBarcodeAction.scanProductLabel) {
      // An optional photo estimate is a separate Vision flow. It does not
      // populate or verify the printed label fields in the local form.
      final accepted = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => const MealImageGuidePage(),
          fullscreenDialog: true,
        ),
      );
      if (accepted == true && mounted && sameOwner()) {
        await context.push(
          '/intelligence-center?vision=capture&barcode=${Uri.encodeQueryComponent(outcome.normalizedBarcode)}',
        );
      }
    } else if (action == _UnverifiedBarcodeAction.readPrintedLabel) {
      final food = await showNutritionLabelCapture(
        context,
        ref,
        initialBarcode: outcome.normalizedBarcode,
      );
      if (food != null && mounted && sameOwner()) await _runSearch(search.text);
    }
  }

  Future<void> _barcodeLookup() async {
    if (!await requestPremiumBarcodeAccess(context, ref) || !mounted) return;
    final t = context.strings.text;
    final barcode = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _ManualBarcodeDialog(
        t: t,
        onCancel: () => Navigator.pop(dialogContext),
        onSubmit: (value) => Navigator.pop(dialogContext, value),
      ),
    );

    if (barcode == null) return;

    await _lookupBarcodeValue(barcode);
  }

  Future<void> _showAddFoodActions() async {
    final labelScope = ProviderScope.containerOf(context);
    final method = await showBilModalBottomSheet<_FoodAddMethod>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _FoodAddActionSheet(
        labelAction: UncontrolledProviderScope(
          container: labelScope,
          child: Consumer(
            builder: (context, ref, _) =>
                ref.watch(nutritionLabelCapabilityProvider).asData?.value ==
                    true
                ? _FoodAddActionTile(
                    actionKey: const Key('food-add-nutrition-label'),
                    kind: BilSemanticIconKind.notes,
                    iconOverride: Icons.document_scanner_outlined,
                    label: nutritionText(
                      context,
                      'Read nutrition label',
                      'قراءة الملصق الغذائي',
                    ),
                    onTap: () =>
                        Navigator.pop(context, _FoodAddMethod.nutritionLabel),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
    if (!mounted || method == null) return;
    switch (method) {
      case _FoodAddMethod.scanBarcode:
        await _cameraBarcodeLookup();
        return;
      case _FoodAddMethod.manualBarcode:
        await _barcodeLookup();
        return;
      case _FoodAddMethod.mealPhoto:
        final origin = widget.embedded ? '/nutrition' : '/foods';
        final route = Uri(
          path: '/intelligence-center',
          queryParameters: {'vision': 'capture', 'from': origin},
        ).toString();
        await context.push(route);
        return;
      case _FoodAddMethod.customFood:
        await _createFood();
        return;
      case _FoodAddMethod.nutritionLabel:
        final food = await showNutritionLabelCapture(context, ref);
        if (food != null && mounted) await _runSearch(search.text);
        return;
    }
  }
}
