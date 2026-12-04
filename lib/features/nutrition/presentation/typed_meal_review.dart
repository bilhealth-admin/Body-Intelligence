part of 'voice_meal_review.dart';

Future<bool> showTypedMealReview(
  BuildContext context, {
  required String initialText,
  required bool Function() isCurrent,
  required Future<bool> Function(MealVoiceCandidate) review,
}) async {
  if (!isCurrent()) return false;
  return await showDialog<bool>(
        context: context,
        builder: (_) => _TypedMealEditor(
          initialText: initialText,
          isCurrent: isCurrent,
          review: review,
        ),
      ) ??
      false;
}

class _TypedMealEditor extends StatefulWidget {
  const _TypedMealEditor({
    required this.initialText,
    required this.isCurrent,
    required this.review,
  });

  final String initialText;
  final bool Function() isCurrent;
  final Future<bool> Function(MealVoiceCandidate) review;

  @override
  State<_TypedMealEditor> createState() => _TypedMealEditorState();
}

class _TypedMealEditorState extends State<_TypedMealEditor> {
  late final _phrase = TextEditingController(text: widget.initialText);
  bool _reviewOpen = false;
  String? _error;

  @override
  void dispose() {
    _phrase.dispose();
    super.dispose();
  }

  Future<void> _review() async {
    if (_reviewOpen) return;
    if (!widget.isCurrent()) {
      Navigator.pop(context, false);
      return;
    }
    final MealVoiceCandidate candidate;
    try {
      candidate = MealVoiceCandidateParser.parseTyped(
        phrase: _phrase.text,
        localeId: BilLocalePolicy.canonicalTag(Localizations.localeOf(context)),
      );
    } on FormatException {
      setState(() {
        _error = nutritionEntryText(
          context,
          'Enter a food name and any amounts you know.',
          'أدخل اسم الطعام وأي كميات تعرفها.',
        );
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _reviewOpen = true);
    final saved = await widget.review(candidate);
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context, true);
    } else {
      setState(() => _reviewOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_reviewOpen,
    child: BilPearlAlertDialog(
      title: Text(typedMealLabel(context)),
      content: TextField(
        key: const Key('typed-meal-phrase'),
        controller: _phrase,
        minLines: 2,
        maxLines: 4,
        maxLength: MealVoiceCandidateParser.maxPhraseLength,
        onChanged: (_) => setState(() => _error = null),
        decoration: InputDecoration(
          labelText: nutritionEntryText(
            context,
            'Foods and amounts',
            'الأصناف والكميات',
          ),
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: _reviewOpen ? null : () => Navigator.pop(context, false),
          child: Text(context.strings.text('Cancel')),
        ),
        FilledButton(
          key: const Key('typed-meal-review'),
          onPressed: _reviewOpen || _phrase.text.trim().isEmpty
              ? null
              : _review,
          child: Text(
            nutritionEntryText(context, 'Review meal', 'راجع الوجبة'),
          ),
        ),
      ],
    ),
  );
}
