part of 'meals_recipes_foods_page.dart';

class _RecipesTab extends ConsumerWidget {
  const _RecipesTab({this.onPick, this.onDiscover});
  final ValueChanged<SavedTrustedRecipe>? onPick;
  final VoidCallback? onDiscover;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(trustedRecipesProvider);
    final shareConfiguration = onPick == null
        ? ref.watch(recipeShareConfigurationProvider)
        : null;
    final shareOwner = shareConfiguration != null
        ? ref.watch(recipeShareOwnerProvider)
        : null;
    return ListView(
      key: const Key('my-recipes-tab'),
      padding: const EdgeInsets.all(20),
      children: [
        if (onPick == null) ...[
          Row(
            children: [
              for (final action in [
                (BilSemanticIconKind.recipes, 'Create recipe'),
                (BilSemanticIconKind.learn, 'Discover'),
              ]) ...[
                Expanded(
                  child: _ActionCard(
                    kind: action.$1,
                    label: _c(context, action.$2),
                    onTap: () => action.$2 == 'Discover'
                        ? context.push('/wellness/recipes')
                        : _showAddRecipeSheet(context),
                  ),
                ),
                if (action.$2 != 'Discover') const SizedBox(width: 8),
              ],
            ],
          ),
          if (shareConfiguration != null)
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () => _openRecipeLink(context, shareConfiguration),
                  icon: const Icon(Icons.link),
                  label: Text(
                    nutritionEntryText(
                      context,
                      'Open recipe link',
                      'فتح رابط وصفة',
                    ),
                  ),
                ),
                if (shareOwner != null)
                  TextButton.icon(
                    onPressed: () {
                      if (!shareOwner.isCurrent) return;
                      Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) =>
                              RecipeShareOwnerPage(store: shareOwner),
                        ),
                      );
                    },
                    icon: const Icon(Icons.ios_share),
                    label: Text(
                      nutritionEntryText(
                        context,
                        'Manage recipe links',
                        'إدارة روابط الوصفات',
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 18),
          Text(
            nutritionEntryText(
              context,
              'Create recipe links foods and calculates nutrition per serving. Discover opens the recipe library; review and save a recipe there to add it here. Tap a saved recipe to review or edit; its menu logs selected servings.',
              '«إنشاء وصفة» يربط الأطعمة ويحسب التغذية لكل حصة. «اكتشف» يفتح مكتبة الوصفات؛ راجع الوصفة واحفظها لتظهر هنا. اضغط وصفة محفوظة لمراجعتها أو تعديلها، واستخدم قائمتها لتسجيل الحصص.',
            ),
          ),
          const SizedBox(height: 18),
        ],
        if (onDiscover case final discover?)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: OutlinedButton.icon(
              key: const Key('diary-discover-recipe-library'),
              onPressed: discover,
              icon: const Icon(Icons.menu_book_outlined),
              label: Text(_c(context, 'Discover')),
            ),
          ),
        if (saved.isLoading) const Center(child: BilFeatureWelcomeStatus()),
        if (saved.hasError)
          TextButton.icon(
            onPressed: () => ref.invalidate(trustedRecipesProvider),
            icon: const BilNavigationFeedback(child: Icon(Icons.refresh)),
            label: Text(
              '${_recipeListCopy(context, 'loadFailed')} ${_c(context, 'Retry')}',
            ),
          ),
        if (!saved.isLoading &&
            !saved.hasError &&
            (saved.value?.isEmpty ?? false))
          _EmptyState(
            icon: Icons.menu_book_rounded,
            title: _c(context, 'Build your recipe collection'),
            body: onPick != null
                ? _recipeListCopy(context, 'nutritionRequired')
                : _c(
                    context,
                    'Discover local recipes and save favorites. Calculated nutrition is labeled and never invented.',
                  ),
          ),
        for (final savedRecipe in saved.value ?? const [])
          BilPearlMaterialCard(
            child: ListTile(
              leading: const BilSemanticIconBadge(
                kind: BilSemanticIconKind.recipes,
              ),
              title: Text(savedRecipe.recipe.name),
              enabled: onPick == null || savedRecipe.recipe.nutrition != null,
              onTap: onPick != null
                  ? savedRecipe.recipe.nutrition == null
                        ? null
                        : () => onPick!(savedRecipe)
                  : () => context.push(
                      '/nutrition/recipes/import?recipeId=${Uri.encodeQueryComponent(savedRecipe.id)}',
                    ),
              subtitle: Text(
                onPick != null && savedRecipe.recipe.nutrition == null
                    ? _recipeListCopy(context, 'nutritionRequired')
                    : '${savedRecipe.recipe.servings} ${_recipeListCopy(context, 'servings')} · ${savedRecipe.recipe.totalMinutes} ${nutritionEntryText(context, 'min', 'د')}',
              ),
              trailing: onPick != null
                  ? null
                  : bilPearlPopupMenuButton<String>(
                      tooltip: _recipeListCopy(context, 'recipeActions'),
                      onSelected: (action) {
                        if (action == '_share') {
                          if (shareOwner == null || !shareOwner.isCurrent) {
                            return;
                          }
                          Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => RecipeShareOwnerPage(
                                store: shareOwner,
                                selected: savedRecipe,
                              ),
                            ),
                          );
                          return;
                        }
                        _addToDiary(context, ref, savedRecipe, action);
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          value: '_edit',
                          child: Text(_recipeListCopy(context, 'edit')),
                        ),
                        PopupMenuItem(
                          value: '_delete',
                          child: Text(_recipeListCopy(context, 'delete')),
                        ),
                        if (shareOwner != null)
                          PopupMenuItem(
                            value: '_share',
                            child: Text(
                              nutritionEntryText(
                                context,
                                'Share recipe',
                                'مشاركة الوصفة',
                              ),
                            ),
                          ),
                        if (savedRecipe.recipe.nutrition == null)
                          PopupMenuItem<String>(
                            value: '_edit',
                            child: Text(
                              _recipeListCopy(context, 'nutritionRequired'),
                            ),
                          )
                        else
                          for (final type in const [
                            'breakfast',
                            'lunch',
                            'dinner',
                            'snack',
                          ])
                            PopupMenuItem(
                              value: type,
                              child: Text(_recipeListCopy(context, type)),
                            ),
                      ],
                    ),
            ),
          ),
      ],
    );
  }

  Future<void> _openRecipeLink(
    BuildContext context,
    RecipeShareConfiguration configuration,
  ) async {
    var value = '';
    final form = GlobalKey<FormState>();
    final link = await showDialog<RecipeShareLink>(
      context: context,
      builder: (dialogContext) => BilPearlMaterialAlertDialog(
        title: Text(
          nutritionEntryText(
            dialogContext,
            'Open recipe link',
            'فتح رابط وصفة',
          ),
        ),
        content: Form(
          key: form,
          child: TextFormField(
            autofocus: true,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: nutritionEntryText(
                dialogContext,
                'Paste recipe link',
                'ألصق رابط الوصفة',
              ),
            ),
            onChanged: (text) => value = text.trim(),
            validator: (_) => _parseLink(value, configuration) != null
                ? null
                : nutritionEntryText(
                    dialogContext,
                    'Enter a valid BIL recipe link.',
                    'أدخل رابط وصفة BIL صالحًا.',
                  ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_recipeListCopy(dialogContext, 'cancel')),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState?.validate() != true) return;
              Navigator.pop(dialogContext, _parseLink(value, configuration));
            },
            child: Text(nutritionEntryText(dialogContext, 'Open', 'فتح')),
          ),
        ],
      ),
    );
    if (context.mounted && link != null) {
      context.push(RecipeShareLink.pagePath, extra: link);
    }
  }

  RecipeShareLink? _parseLink(
    String value,
    RecipeShareConfiguration configuration,
  ) {
    if (value.length > 512) return null;
    final uri = Uri.tryParse(value);
    return uri == null ? null : RecipeShareLink.parse(uri, configuration);
  }

  Future<void> _addToDiary(
    BuildContext context,
    WidgetRef ref,
    SavedTrustedRecipe savedRecipe,
    String mealType,
  ) async {
    if (mealType == '_edit') {
      context.push('/nutrition/recipes/import?recipeId=${savedRecipe.id}');
      return;
    }
    if (mealType == '_delete') {
      final repository = ref.read(trustedRecipeRepositoryProvider);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => BilPearlMaterialAlertDialog(
          title: Text(_recipeListCopy(dialogContext, 'deleteTitle')),
          content: Text(_recipeListCopy(dialogContext, 'deleteBody')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(_recipeListCopy(dialogContext, 'cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(_recipeListCopy(dialogContext, 'delete')),
            ),
          ],
        ),
      );
      if (confirmed != true ||
          !context.mounted ||
          !identical(repository, ref.read(trustedRecipeRepositoryProvider))) {
        return;
      }
      try {
        await repository.delete(savedRecipe.id);
      } on Object {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                nutritionEntryText(
                  context,
                  'Could not delete the recipe. Retry.',
                  'تعذر حذف الوصفة. أعد المحاولة.',
                ),
              ),
            ),
          );
        }
        return;
      }
      if (!context.mounted ||
          !identical(repository, ref.read(trustedRecipeRepositoryProvider))) {
        return;
      }
      ref.invalidate(trustedRecipesProvider);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_recipeListCopy(context, 'deleted'))),
      );
      return;
    }
    final date = await captureDiaryProposalDay(context);
    if (date == null ||
        !context.mounted ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => RecipeDiaryConfirmationPage(
          saved: savedRecipe,
          initialDate: date,
          initialMealType: mealType,
        ),
      ),
    );
  }

  static Future<void> _showAddRecipeSheet(BuildContext context) async {
    final create = await showBilModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            key: const Key('add-recipe-choice-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _recipeChoiceCopy(sheetContext, 'title'),
                style: Theme.of(sheetContext).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 18),
              _RecipeChoiceTile(
                key: const Key('enter-recipe-manually'),
                kind: BilSemanticIconKind.recipes,
                title: _recipeChoiceCopy(sheetContext, 'manualTitle'),
                subtitle: _recipeChoiceCopy(sheetContext, 'manualBody'),
                onTap: () {
                  Navigator.pop(sheetContext, true);
                },
              ),
            ],
          ),
        ),
      ),
    );
    if (create == true && context.mounted) {
      context.push('/nutrition/recipes/import');
    }
  }
}

String _recipeListCopy(BuildContext context, String key) {
  const copy = <String, Map<String, String>>{
    'en': {
      'loadFailed': 'Saved recipes could not be loaded.',
      'servings': 'servings',
      'addToDiary': 'Add one serving to diary',
      'recipeActions': 'Recipe actions',
      'addedToDiary': 'Recipe servings were added to the selected diary date.',
      'nutritionRequired':
          'Calculated nutrition with sources is required before logging.',
      'breakfast': 'Breakfast',
      'edit': 'Edit recipe',
      'delete': 'Delete recipe',
      'deleteTitle': 'Delete this recipe?',
      'deleteBody': 'This removes the saved recipe from this device.',
      'cancel': 'Cancel',
      'deleted': 'Recipe deleted.',
      'lunch': 'Lunch',
      'dinner': 'Dinner',
      'snack': 'Snack',
    },
    'ar': {
      'loadFailed': 'تعذر تحميل الوصفات المحفوظة.',
      'servings': 'حصص',
      'addToDiary': 'أضف حصة إلى اليوميات',
      'recipeActions': 'إجراءات الوصفة',
      'addedToDiary': 'أُضيفت حصص الوصفة إلى تاريخ اليوميات المحدد.',
      'nutritionRequired': 'يلزم توفر تغذية محسوبة بمصادر قبل التسجيل.',
      'edit': 'تعديل الوصفة',
      'delete': 'حذف الوصفة',
      'deleteTitle': 'حذف هذه الوصفة؟',
      'deleteBody': 'سيؤدي هذا إلى إزالة الوصفة المحفوظة من هذا الجهاز.',
      'cancel': 'إلغاء',
      'deleted': 'تم حذف الوصفة.',
      'breakfast': 'الإفطار',
      'lunch': 'الغداء',
      'dinner': 'العشاء',
      'snack': 'وجبة خفيفة',
    },
    'fr': {
      'loadFailed': 'Impossible de charger les recettes enregistrées.',
      'servings': 'portions',
      'addToDiary': 'Ajouter une portion au journal',
      'recipeActions': 'Actions de la recette',
      'addedToDiary': 'Une portion a été ajoutée à aujourd’hui.',
      'nutritionRequired':
          'Une nutrition calculée avec ses sources est requise.',
      'edit': 'Modifier la recette',
      'delete': 'Supprimer la recette',
      'deleteTitle': 'Supprimer cette recette ?',
      'deleteBody': 'La recette enregistrée sera supprimée de cet appareil.',
      'cancel': 'Annuler',
      'deleted': 'Recette supprimée.',
      'breakfast': 'Petit-déjeuner',
      'lunch': 'Déjeuner',
      'dinner': 'Dîner',
      'snack': 'Collation',
    },
    'es': {
      'loadFailed': 'No se pudieron cargar las recetas guardadas.',
      'servings': 'porciones',
      'addToDiary': 'Añadir una porción al diario',
      'recipeActions': 'Acciones de la receta',
      'addedToDiary': 'Se añadió una porción a hoy.',
      'nutritionRequired': 'Se requiere nutrición calculada con sus fuentes.',
      'edit': 'Editar receta',
      'delete': 'Eliminar receta',
      'deleteTitle': '¿Eliminar esta receta?',
      'deleteBody': 'La receta guardada se eliminará de este dispositivo.',
      'cancel': 'Cancelar',
      'deleted': 'Receta eliminada.',
      'breakfast': 'Desayuno',
      'lunch': 'Almuerzo',
      'dinner': 'Cena',
      'snack': 'Tentempié',
    },
    'tr': {
      'loadFailed': 'Kayıtlı tarifler yüklenemedi.',
      'servings': 'porsiyon',
      'addToDiary': 'Günlüğe bir porsiyon ekle',
      'recipeActions': 'Tarif işlemleri',
      'addedToDiary': 'Bugüne bir porsiyon eklendi.',
      'nutritionRequired':
          'Kaydetmeden önce kaynaklı hesaplanmış beslenme gerekir.',
      'edit': 'Tarifi düzenle',
      'delete': 'Tarifi sil',
      'deleteTitle': 'Bu tarif silinsin mi?',
      'deleteBody': 'Kayıtlı tarif bu cihazdan kaldırılır.',
      'cancel': 'İptal',
      'deleted': 'Tarif silindi.',
      'breakfast': 'Kahvaltı',
      'lunch': 'Öğle yemeği',
      'dinner': 'Akşam yemeği',
      'snack': 'Atıştırmalık',
    },
  };
  final language = Localizations.localeOf(context).languageCode;
  final english = copy['en']![key]!;
  return copy[language]?[key] ??
      RuntimeCopy.resolve(
        english,
        BilLocalePolicy.canonicalTag(Localizations.localeOf(context)),
      ) ??
      english;
}
