import 'package:flutter/material.dart';

import '../../../shared/widgets/bil_pearl_material.dart';
import '../services/account_recipe_link_reader.dart';
import '../services/public_recipe_page_parser.dart';
import '../services/recipe_link_reader.dart';
import 'recipe_editor_copy.dart';

typedef RecipeLinkSelection = ({
  PublicRecipeCandidate recipe,
  Uri source,
  DateTime importedAt,
});

Future<RecipeLinkSelection?> showRecipeLinkImportDialog(
  BuildContext context, {
  required RecipeLinkReader reader,
  required bool Function() isCurrent,
  required bool replacesDraft,
}) => showDialog<RecipeLinkSelection>(
  context: context,
  builder: (context) => _RecipeLinkImportDialog(
    reader: reader,
    isCurrent: isCurrent,
    replacesDraft: replacesDraft,
  ),
);

class _RecipeLinkImportDialog extends StatefulWidget {
  const _RecipeLinkImportDialog({
    required this.reader,
    required this.isCurrent,
    required this.replacesDraft,
  });

  final RecipeLinkReader reader;
  final bool Function() isCurrent;
  final bool replacesDraft;

  @override
  State<_RecipeLinkImportDialog> createState() =>
      _RecipeLinkImportDialogState();
}

class _RecipeLinkImportDialogState extends State<_RecipeLinkImportDialog> {
  final _url = TextEditingController();
  List<PublicRecipeCandidate> _recipes = const [];
  Uri? _source;
  int? _selected;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    if (_loading || !widget.isCurrent()) return;
    final url = Uri.tryParse(_url.text.trim());
    if (url == null ||
        (url.scheme != 'https' && url.scheme != 'http') ||
        url.host.isEmpty) {
      setState(() => _error = 'Enter a public recipe link.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _selected = null;
      _recipes = const [];
      _source = null;
    });
    try {
      final page = await widget.reader.fetch(url);
      if (!mounted || !widget.isCurrent()) return;
      final recipes = page.recipes ?? PublicRecipePageParser.parse(page.html);
      setState(() {
        _recipes = recipes;
        _source = page.url;
        _selected = recipes.length == 1 ? 0 : null;
        if (recipes.isEmpty) {
          _error = 'No recipe could be read. You can paste the ingredients.';
        }
      });
    } on RecipeLinkReadException catch (error) {
      if (!mounted || !widget.isCurrent()) return;
      setState(() {
        _error = switch (error.code) {
          'invalid_url' => 'Enter a public recipe link.',
          'blocked_destination' || 'unsafe_redirect' =>
            'This link cannot be opened safely. You can paste the ingredients.',
          _ => 'Could not read this link. You can paste the ingredients.',
        };
      });
    } on Object {
      if (mounted && widget.isCurrent()) {
        setState(
          () => _error =
              'Could not read this link. You can paste the ingredients.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String text) => recipeEditorText(context, text);
    final current = widget.isCurrent();
    final selected = _selected;
    final source = _source;
    final reader = widget.reader;
    final input = Uri.tryParse(_url.text.trim());
    final usesRelay =
        reader is AccountRecipeLinkReader &&
        input != null &&
        input.hasAuthority &&
        reader.usesRelay(input);
    return BilPearlMaterialAlertDialog(
      scrollable: true,
      title: Text(t('Import a recipe link')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t(
              'Open a public recipe website and review the details before saving.',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('public-recipe-link-input'),
            controller: _url,
            enabled: current && !_loading,
            keyboardType: TextInputType.url,
            textDirection: TextDirection.ltr,
            onChanged: (_) => setState(() {
              _recipes = const [];
              _source = null;
              _selected = null;
              _error = null;
            }),
            decoration: InputDecoration(labelText: t('Recipe link')),
          ),
          if (usesRelay) ...[
            const SizedBox(height: 8),
            Text(recipeLinkRelayDisclosure(Localizations.localeOf(context))),
          ],
          if (_loading) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
          if (!current || _error != null) ...[
            const SizedBox(height: 12),
            Text(
              t(current ? _error! : 'Account changed. Reopen the recipe.'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (current && _recipes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(t('Choose a recipe to review')),
            for (final (index, recipe) in _recipes.indexed)
              ListTile(
                key: ValueKey('public-recipe-link-candidate-$index'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(recipe.name),
                selected: selected == index,
                trailing: Icon(
                  selected == index
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                onTap: () => setState(() => _selected = index),
              ),
            if (widget.replacesDraft)
              Text(t('Using this recipe replaces the current draft fields.')),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('Cancel')),
        ),
        if (current && _recipes.isEmpty)
          FilledButton(
            key: const Key('public-recipe-link-fetch'),
            onPressed: _loading ? null : _fetch,
            child: Text(t('Read link')),
          ),
        if (current && _recipes.isNotEmpty)
          FilledButton(
            key: const Key('public-recipe-link-select'),
            onPressed: selected == null || source == null
                ? null
                : () => Navigator.pop(context, (
                    recipe: _recipes[selected],
                    source: source,
                    importedAt: DateTime.now().toUtc(),
                  )),
            child: Text(t('Use this recipe')),
          ),
      ],
    );
  }
}
