import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/database_provider.dart';
import '../../../shared/widgets/bil_pearl_feature_welcome.dart';
import '../../daily_log/providers/daily_log_provider.dart';
import '../../nutrition/presentation/nutrition_entry_fields.dart';
import '../../nutrition/presentation/recipe_diary_confirmation_page.dart';
import '../../nutrition/services/food_presentation_localizer.dart';
import '../../../app/localization/bil_locale_policy.dart';
import '../domain/recipe_share_link.dart';
import '../domain/trusted_recipe.dart';
import '../providers/recipe_share_providers.dart';
import '../providers/trusted_recipe_providers.dart';
import '../repositories/trusted_recipe_repository.dart';
import '../services/recipe_share_client.dart';

class RecipeSharePreviewPage extends ConsumerStatefulWidget {
  const RecipeSharePreviewPage({required this.link, super.key});

  final RecipeShareLink link;

  @override
  ConsumerState<RecipeSharePreviewPage> createState() =>
      _RecipeSharePreviewPageState();
}

class _RecipeSharePreviewPageState
    extends ConsumerState<RecipeSharePreviewPage> {
  late final _database = ref.read(databaseProvider);
  late final _repository = ref.read(trustedRecipeRepositoryProvider);
  late Future<TrustedRecipeDraft> _read = _resolve();
  bool _saving = false;
  bool _retired = false;
  bool _withdrawn = false;
  SavedTrustedRecipe? _saved;
  String? _message;

  bool get _current =>
      mounted &&
      !_retired &&
      identical(_database, ref.read(databaseProvider)) &&
      _database.localOwnerId == ref.read(recipeShareSessionOwnerProvider)() &&
      identical(_repository, ref.read(trustedRecipeRepositoryProvider));

  String _copy(String english, String arabic) =>
      nutritionEntryText(context, english, arabic);

  Future<TrustedRecipeDraft> _resolve() async {
    // Capture on the original visit before awaiting a remote response.
    if (!_current) {
      throw const RecipeShareException(RecipeShareFailure.ownerChanged);
    }
    final client = ref.read(recipeShareClientProvider);
    if (client == null) {
      throw const RecipeShareException(RecipeShareFailure.unavailable);
    }
    final draft = await client.resolve(widget.link);
    if (!_current) {
      throw const RecipeShareException(RecipeShareFailure.ownerChanged);
    }
    return draft;
  }

  Future<void> _saveCopy() async {
    if (!_current || _saving || _saved != null) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      // A revoke between preview and confirmation must prevent a new save.
      final currentRecipe = await _resolve();
      if (!_current) return;
      final copy = await _repository.saveReviewed(
        currentRecipe,
        isCurrent: () => _current,
      );
      if (!_current) return;
      ref.invalidate(trustedRecipesProvider);
      setState(() {
        _saved = copy;
        _message = _copy('Saved to My recipes.', 'حُفظت في وصفاتي.');
      });
    } on DuplicateRecipeException {
      if (_current) {
        setState(
          () => _message = _copy(
            'This recipe is already in My recipes.',
            'هذه الوصفة موجودة في وصفاتي.',
          ),
        );
      }
    } on RecipeShareException catch (error) {
      if (_current) {
        setState(() {
          if (error.reason == RecipeShareFailure.unavailable) {
            _withdrawn = true;
          } else {
            _message = _copy(
              'Could not save your copy. Try again.',
              'تعذّر حفظ نسختك. حاول مرة أخرى.',
            );
          }
        });
      }
    } on Object {
      if (_current) {
        setState(
          () => _message = _copy(
            'Could not save your copy. Try again.',
            'تعذّر حفظ نسختك. حاول مرة أخرى.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(databaseProvider, (before, next) {
      if (before != null && !identical(before, next)) {
        setState(() => _retired = true);
      }
    });
    return Scaffold(
      appBar: AppBar(title: Text(_copy('Shared recipe', 'وصفة مشتركة'))),
      body: SafeArea(
        child: !_current
            ? Center(
                child: Text(
                  _copy(
                    'Account changed. Reopen the recipe link.',
                    'تغيّر الحساب. افتح رابط الوصفة مجددًا.',
                  ),
                ),
              )
            : _withdrawn
            ? Center(
                child: Text(
                  _copy(
                    'This recipe link is unavailable.',
                    'رابط الوصفة غير متاح.',
                  ),
                ),
              )
            : FutureBuilder<TrustedRecipeDraft>(
                future: _read,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: BilFeatureWelcomeStatus());
                  }
                  final draft = snapshot.data;
                  if (draft == null) {
                    final error = snapshot.error;
                    final unavailable =
                        error is RecipeShareException &&
                        error.reason == RecipeShareFailure.unavailable;
                    return ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        Text(
                          unavailable
                              ? _copy(
                                  'This recipe link is unavailable.',
                                  'رابط الوصفة غير متاح.',
                                )
                              : _copy(
                                  'Could not open the shared recipe.',
                                  'تعذّر فتح الوصفة المشتركة.',
                                ),
                        ),
                        if (!unavailable)
                          TextButton(
                            onPressed: () => setState(() => _read = _resolve()),
                            child: Text(_copy('Retry', 'إعادة المحاولة')),
                          ),
                      ],
                    );
                  }
                  return _buildRecipe(draft);
                },
              ),
      ),
    );
  }

  Widget _buildRecipe(TrustedRecipeDraft draft) {
    final language = BilLocalePolicy.canonicalTag(
      Localizations.localeOf(context),
    );
    final nutrition = draft.nutrition;
    final copy = _saved;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(draft.name, style: Theme.of(context).textTheme.headlineSmall),
        Text('${draft.servings} ${_copy('servings', 'حصص')}'),
        if (draft.cookedWeightGrams case final double grams)
          Text(
            '${_copy('Cooked portion weight', 'وزن الحصة المطبوخة')} '
            '${(grams / draft.servings).toStringAsFixed(1)} '
            '${_copy('g', 'غ')}',
          ),
        const SizedBox(height: 12),
        if (draft.sourceUrl != null) ...[
          Text(_copy('Source', 'المصدر')),
          SelectableText(draft.sourceUrl!.toString()),
        ],
        if (nutrition != null) ...[
          Text(
            '${nutrition.caloriesKcal} ${_copy('kcal per serving', 'سعرة للحصة')}',
          ),
          Text(nutrition.provenance.source),
        ],
        const SizedBox(height: 16),
        Text(
          _copy('Ingredients', 'المكوّنات'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (final row in draft.ingredients)
          Text(
            '${row.quantity} ${FoodPresentationLocalizer.servingUnit(row.unit, language)} ${row.name}',
          ),
        const SizedBox(height: 16),
        Text(
          _copy('Method', 'الطريقة'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (var index = 0; index < draft.steps.length; index++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('${index + 1}. ${draft.steps[index]}'),
          ),
        const SizedBox(height: 16),
        if (copy == null)
          FilledButton(
            onPressed: _saving ? null : _saveCopy,
            child: Text(
              _saving
                  ? _copy('Saving copy…', 'جارٍ حفظ النسخة…')
                  : _copy('Save copy to My recipes', 'احفظ نسخة في وصفاتي'),
            ),
          )
        else if (copy.recipe.nutrition != null)
          FilledButton(
            onPressed: () => Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => RecipeDiaryConfirmationPage(
                  saved: copy,
                  initialDate: ref.read(selectedLogDateProvider),
                  initialMealType: 'lunch',
                ),
              ),
            ),
            child: Text(
              _copy('Adjust and log a portion', 'عدّل الحصة وسجّلها'),
            ),
          ),
        if (_message != null)
          Text(_message!, key: const Key('recipe-share-save-result')),
      ],
    );
  }
}
