part of 'meal_planner_page.dart';

class _PantryDialog extends ConsumerStatefulWidget {
  const _PantryDialog({
    required this.copy,
    required this.repository,
    required this.isCurrent,
    required this.findRecipes,
    required this.saveGroceries,
  });

  final _PlannerCopy copy;
  final PreferencesRepository repository;
  final bool Function() isCurrent;
  final Future<List<PlannerPantryMatch>> Function(List<PlannerPantryEntry>)
  findRecipes;
  final Future<bool> Function(PlannerPantryMatch) saveGroceries;

  @override
  ConsumerState<_PantryDialog> createState() => _PantryDialogState();
}

class _PantryDialogState extends ConsumerState<_PantryDialog> {
  final _names = TextEditingController();
  final _entries = <PlannerPantryEntry>[];
  final _photoDigests = <String>{};
  final _recognizedPhotoDigests = <String>{};
  final _photoConfidence = <PlannerPantryEntry, double>{};
  PantryPhotoReview? _selectedPhoto;
  ImageProvider? _photoPreview;
  Completer<void>? _photoSuggestionAbort;
  List<PlannerPantryMatch>? _matches;
  Set<String> _saved = {};
  bool _busy = false;
  String? _message;

  _PlannerCopy get _copy => widget.copy;

  @override
  void dispose() {
    _abortPhotoSuggestion();
    _setPhotoPreview(null);
    _names.dispose();
    super.dispose();
  }

  void _setPhotoPreview(ImageProvider? next) {
    final old = _photoPreview;
    _photoPreview = next;
    if (next == null) _selectedPhoto = null;
    if (old != null) unawaited(old.evict());
  }

  void _abortPhotoSuggestion() {
    final abort = _photoSuggestionAbort;
    if (abort != null && !abort.isCompleted) abort.complete();
  }

  Future<void> _readPantryPhoto(
    PlannerPantryPhotoReader reader,
    ImageSource source,
  ) async {
    if (_busy || _photoDigests.length >= PlannerPantryPhotoReader.maxPhotos) {
      return;
    }
    bool current() =>
        mounted &&
        widget.isCurrent() &&
        identical(ref.read(preferencesRepositoryProvider), widget.repository) &&
        identical(ref.read(plannerPantryPhotoReaderProvider), reader);
    if (!current()) return;
    final copy = _PantryPhotoCopy.forLocale(_copy.language);
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final review = await reader.select(
        source,
        seenDigests: Set.unmodifiable(_photoDigests),
        arabic: _copy.language == 'ar',
        isCurrent: current,
      );
      if (review == null || !current()) return;
      setState(() {
        if (review.digest case final digest?) _photoDigests.add(digest);
        if (review.previewBytes case final bytes?) {
          _selectedPhoto = review;
          _setPhotoPreview(
            ResizeImage.resizeIfNeeded(540, null, MemoryImage(bytes)),
          );
        }
        final existingNames = {for (final entry in _entries) entry.nameKey};
        for (final name in review.candidateNames) {
          final entry = PlannerPantryEntry(name);
          if (existingNames.add(entry.nameKey)) _entries.add(entry);
        }
        _message = switch (review.status) {
          PantryPhotoStatus.ready =>
            review.candidateNames.isEmpty ? copy.noMatches : copy.suggestions,
          PantryPhotoStatus.duplicate => copy.duplicate,
          PantryPhotoStatus.unreadable => copy.unreadable,
          PantryPhotoStatus.scannerUnavailable => copy.unavailable,
        };
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _suggestPhotoIngredients(
    PlannerPantryPhotoRecognition service,
    PantryPhotoReview photo,
  ) async {
    final digest = photo.digest;
    final pixels = photo.previewBytes;
    if (_busy ||
        digest == null ||
        pixels == null ||
        _recognizedPhotoDigests.contains(digest)) {
      return;
    }
    final abort = Completer<void>();
    bool current() =>
        mounted &&
        !abort.isCompleted &&
        widget.isCurrent() &&
        identical(_selectedPhoto, photo) &&
        identical(ref.read(preferencesRepositoryProvider), widget.repository) &&
        identical(ref.read(plannerPantryPhotoRecognitionProvider), service);
    if (!current()) return;
    final copy = _PantryRecognitionCopy.forLocale(_copy.language);
    setState(() {
      _busy = true;
      _photoSuggestionAbort = abort;
      _message = null;
    });
    try {
      final available = await service.availability(
        isCurrent: current,
        abort: abort.future,
      );
      if (!mounted || !current()) return;
      if (available != PantryPhotoRecognitionAvailability.ready) {
        setState(() {
          _message =
              available == PantryPhotoRecognitionAvailability.privacyDisabled
              ? copy.privacy
              : copy.unavailable;
        });
        return;
      }
      setState(() => _busy = false);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => BilPearlMaterialAlertDialog(
          title: Text(copy.action),
          content: Text(copy.disclosure),
          actions: [
            TextButton(
              key: const Key('pantry-keep-photo-local'),
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            FilledButton(
              key: const Key('pantry-consent-photo-upload'),
              onPressed: () {
                if (ModalRoute.of(context)?.isCurrent == true) {
                  Navigator.of(context).pop(true);
                }
              },
              child: Text(copy.send),
            ),
          ],
        ),
      );
      if (confirmed != true || !current()) return;
      setState(() => _busy = true);
      final suggestions = await service.recognize(
        pixels,
        locale: _copy.language,
        uploadConfirmed: true,
        isCurrent: current,
        abort: abort.future,
      );
      if (!current()) return;
      setState(() {
        if (suggestions == null) {
          _message = copy.unavailable;
          return;
        }
        _recognizedPhotoDigests.add(digest);
        final existingNames = {for (final entry in _entries) entry.nameKey};
        for (final suggestion in suggestions) {
          final entry = PlannerPantryEntry(suggestion.name);
          if (existingNames.add(entry.nameKey)) {
            _entries.add(entry);
            _photoConfidence[entry] = suggestion.confidence;
          }
        }
        _message = suggestions.isEmpty
            ? copy.noItems
            : _PantryPhotoCopy.forLocale(_copy.language).suggestions;
      });
    } finally {
      if (!abort.isCompleted) abort.complete();
      if (mounted && identical(_photoSuggestionAbort, abort)) {
        setState(() {
          _photoSuggestionAbort = null;
          _busy = false;
        });
      }
    }
  }

  static final _lineSeparator = RegExp(
    r'(?<![0-9٠-٩۰-۹]),|,(?![0-9٠-٩۰-۹])|[،，、；;؛\r\n]+',
  );
  static final _leadingQuantity = RegExp(
    r'^([0-9٠-٩۰-۹]+(?:[.٫][0-9٠-٩۰-۹]+|,[0-9٠-٩۰-۹]{1,2})?)\s*'
    r'(kilograms?|kg|grams?|g|millilit(?:er|re)s?|ml|lit(?:er|re)s?|l|pieces?|'
    r'كيلوغرام|كيلو|كغ|كجم|غرام|جرام|غم|غ|مل|لتر|حبة|قطعة)\s+(.+)$',
    caseSensitive: false,
  );

  List<PlannerPantryEntry> _pendingEntries() => _names.text
      .split(_lineSeparator)
      .map((line) => _readEntry(line.trim()))
      .where((entry) => entry.nameKey.isNotEmpty)
      .toList(growable: false);

  PlannerPantryEntry _readEntry(String text) {
    final quantity = _leadingQuantity.firstMatch(text);
    if (quantity == null) return PlannerPantryEntry(text);
    final amount = parseNutritionNumber(quantity[1]!);
    if (amount == null || amount <= 0) return PlannerPantryEntry(text);
    final unit = switch (quantity[2]!.toLowerCase()) {
      'g' ||
      'gram' ||
      'grams' ||
      'غرام' ||
      'جرام' ||
      'غم' ||
      'غ' => PlannerPantryUnit.g,
      'kg' ||
      'kilogram' ||
      'kilograms' ||
      'كيلوغرام' ||
      'كيلو' ||
      'كغ' ||
      'كجم' => PlannerPantryUnit.kg,
      'ml' ||
      'milliliter' ||
      'milliliters' ||
      'millilitre' ||
      'millilitres' ||
      'مل' => PlannerPantryUnit.ml,
      'l' ||
      'liter' ||
      'liters' ||
      'litre' ||
      'litres' ||
      'لتر' => PlannerPantryUnit.l,
      _ => PlannerPantryUnit.piece,
    };
    return PlannerPantryEntry(quantity[3]!.trim(), amount: amount, unit: unit);
  }

  void _addEntries() {
    if (_busy) return;
    final entries = _pendingEntries();
    if (entries.isEmpty) return;
    setState(() {
      _entries.addAll(entries);
      _names.clear();
      _message = null;
    });
  }

  Future<void> _edit(int index) async {
    final changed = await showDialog<PlannerPantryEntry>(
      context: context,
      builder: (context) => Consumer(
        builder: (context, ref, child) =>
            identical(
                  ref.watch(preferencesRepositoryProvider),
                  widget.repository,
                ) &&
                widget.isCurrent()
            ? _EditPantryEntry(copy: _copy, entry: _entries[index])
            : _closedPantry(context, _copy),
      ),
    );
    if (!mounted || changed == null || !widget.isCurrent()) return;
    setState(() {
      _photoConfidence.remove(_entries[index]);
      _entries[index] = changed;
    });
  }

  Future<void> _confirm() async {
    if (_busy ||
        _entries.isEmpty ||
        _pendingEntries().isNotEmpty ||
        !widget.isCurrent()) {
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final results = await widget.findRecipes(List.unmodifiable(_entries));
      if (!mounted || !widget.isCurrent()) return;
      setState(() {
        _setPhotoPreview(null);
        _matches = results;
        _saved = {};
      });
    } catch (_) {
      if (mounted && widget.isCurrent()) {
        setState(() => _message = _copy.pantryText('pantryMatchFailed'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addMissing(PlannerPantryMatch match) async {
    if (_busy || !widget.isCurrent()) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final saved = await widget.saveGroceries(match);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!widget.isCurrent()) return;
      if (saved) _saved.add(match.detail.summary.id);
      _message = _copy.pantryText(saved ? 'pantryAdded' : 'saveFailed');
    });
  }

  String _amount(double amount, String unit) {
    final value = NumberFormat.decimalPatternDigits(
      locale: _copy.language.replaceAll('-', '_'),
      decimalDigits: amount == amount.roundToDouble() ? 0 : 2,
    ).format(amount);
    return '$value ${FoodPresentationLocalizer.servingUnit(unit, _copy.language)}';
  }

  String _entryDetails(PlannerPantryEntry entry) {
    final amount = entry.amount;
    final unit = entry.unit;
    final text = amount != null && unit != null
        ? _amount(amount, unit.name)
        : _copy.pantryText('pantryUnknown');
    final confidence = _photoConfidence[entry];
    if (confidence == null) return text;
    final percent = NumberFormat.percentPattern(
      _copy.language,
    ).format(confidence);
    return '$text · Gemini $percent';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(preferencesRepositoryProvider, (_, next) {
      if (!identical(next, widget.repository)) {
        _abortPhotoSuggestion();
        _setPhotoPreview(null);
        _photoDigests.clear();
        _recognizedPhotoDigests.clear();
        _photoConfidence.clear();
        _entries.clear();
        _matches = null;
        _message = null;
      }
    });
    final active = ref.watch(preferencesRepositoryProvider);
    if (!identical(active, widget.repository) || !widget.isCurrent()) {
      return _closedPantry(context, _copy);
    }
    final matches = _matches;
    final photoReader = ref.watch(plannerPantryPhotoReaderProvider);
    final recognition = ref.watch(plannerPantryPhotoRecognitionProvider);
    final selectedPhoto = _selectedPhoto;
    final photoCopy = _PantryPhotoCopy.forLocale(_copy.language);
    final imageCopy = MealVisionUiCopy.ofLocale(
      Localizations.localeOf(context),
    );
    final canSelectPhoto =
        !_busy && _photoDigests.length < PlannerPantryPhotoReader.maxPhotos;
    return BilPearlMaterialAlertDialog(
      scrollable: true,
      title: Text(_copy.pantryText('pantryOpen')),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (matches == null) ...[
              if (photoReader != null) ...[
                Text(photoCopy.instructions),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      key: const Key('pantry-choose-photo-camera'),
                      onPressed: canSelectPhoto
                          ? () => _readPantryPhoto(
                              photoReader,
                              ImageSource.camera,
                            )
                          : null,
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: Text(imageCopy.text('take')),
                    ),
                    TextButton.icon(
                      key: const Key('pantry-choose-photo-gallery'),
                      onPressed: canSelectPhoto
                          ? () => _readPantryPhoto(
                              photoReader,
                              ImageSource.gallery,
                            )
                          : null,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: Text(imageCopy.text('choose')),
                    ),
                  ],
                ),
                if (_photoPreview case final preview?)
                  Stack(
                    children: [
                      Image(
                        key: const Key('pantry-photo-review-preview'),
                        image: preview,
                        semanticLabel: photoCopy.preview,
                        height: 140,
                        width: double.infinity,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) =>
                            Text(photoCopy.unreadable),
                      ),
                      PositionedDirectional(
                        end: 0,
                        top: 0,
                        child: IconButton(
                          key: const Key('pantry-dismiss-photo-preview'),
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).closeButtonTooltip,
                          onPressed: _busy
                              ? null
                              : () => setState(() => _setPhotoPreview(null)),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ],
                  ),
                if (recognition != null &&
                    selectedPhoto != null &&
                    !_recognizedPhotoDigests.contains(selectedPhoto.digest))
                  TextButton.icon(
                    key: const Key('pantry-suggest-photo-ingredients'),
                    onPressed: _busy
                        ? null
                        : () => _suggestPhotoIngredients(
                            recognition,
                            selectedPhoto,
                          ),
                    icon: const Icon(Icons.image_search_outlined),
                    label: Text(
                      _PantryRecognitionCopy.forLocale(_copy.language).action,
                    ),
                  ),
              ],
              TextField(
                key: const Key('pantry-ingredient-text'),
                controller: _names,
                enabled: !_busy,
                minLines: 2,
                maxLines: 4,
                maxLength: 1500,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: _copy.pantryText('pantryNames'),
                  hintText: _copy.pantryText('pantryOnePerLine'),
                ),
              ),
              TextButton.icon(
                key: const Key('pantry-add-entries'),
                onPressed: !_busy && _pendingEntries().isNotEmpty
                    ? _addEntries
                    : null,
                icon: const Icon(Icons.add),
                label: Text(_copy.pantryText('pantryAdd')),
              ),
              for (final (index, entry) in _entries.indexed)
                ListTile(
                  key: ValueKey('pantry-edit-entry-$index'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.name),
                  subtitle: Text(_entryDetails(entry)),
                  onTap: _busy ? null : () => _edit(index),
                  trailing: IconButton(
                    key: ValueKey('pantry-remove-entry-$index'),
                    tooltip: _copy.pantryText('pantryRemove'),
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _photoConfidence.remove(_entries.removeAt(index));
                          }),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
            ] else if (matches.isEmpty)
              Text(_copy.pantryText('pantryNoMatch'))
            else
              for (final match in matches) _card(match),
            if (_busy) const LinearProgressIndicator(),
            if (_message case final message?) Text(message),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy && _photoSuggestionAbort == null
              ? null
              : () {
                  _abortPhotoSuggestion();
                  Navigator.of(context).pop();
                },
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
        if (matches == null)
          FilledButton(
            key: const Key('confirm-pantry-ingredients'),
            onPressed:
                !_busy && _entries.isNotEmpty && _pendingEntries().isEmpty
                ? _confirm
                : null,
            child: Text(_copy.pantryText('pantryConfirm')),
          )
        else
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _matches = null;
                    _message = null;
                  }),
            child: Text(_copy.pantryText('pantryEdit')),
          ),
      ],
    );
  }

  Widget _card(PlannerPantryMatch match) {
    final id = match.detail.summary.id;
    return BilPearlMaterialCard(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(match.detail.summary.titleFor(_copy.language)),
            Text('${_copy.pantryText('servings')}: ${match.servings}'),
            if (match.atHome.isNotEmpty)
              _ingredients('atHome', match.atHome, showAmounts: true),
            if (match.verifyAmount.isNotEmpty)
              _ingredients('pantryVerify', match.verifyAmount),
            if (match.toBuy.isNotEmpty)
              _ingredients('needed', match.toBuy, showAmounts: true),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  key: ValueKey('pantry-open-recipe-$id'),
                  onPressed: !_busy && widget.isCurrent()
                      ? () => Navigator.of(context).pop(match.detail)
                      : null,
                  child: Text(_copy.pantryText('pantryViewRecipe')),
                ),
                if (match.toBuy.isNotEmpty)
                  TextButton(
                    key: ValueKey('pantry-add-groceries-$id'),
                    onPressed: !_busy && !_saved.contains(id)
                        ? () => _addMissing(match)
                        : null,
                    child: Text(_copy.pantryText('pantrySendGroceries')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _ingredients(
    String label,
    List<PlannerGroceryItem> items, {
    bool showAmounts = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      [
        _copy.pantryText(label),
        for (final item in items)
          showAmounts
              ? '${item.title} · ${_amount(item.amount, 'g')}'
              : item.title,
      ].join('\n'),
    ),
  );
}
