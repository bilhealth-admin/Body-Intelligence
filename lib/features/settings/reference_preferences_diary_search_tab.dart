part of 'reference_preferences_pages.dart';

class ReferenceDiarySearchTabPage extends ConsumerStatefulWidget {
  const ReferenceDiarySearchTabPage({super.key});
  @override
  ConsumerState<ReferenceDiarySearchTabPage> createState() =>
      _DiarySearchTabState();
}

class _DiarySearchTabState extends ConsumerState<ReferenceDiarySearchTabPage> {
  String selected = 'my_foods';
  bool loading = true;
  bool saving = false;
  Object? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final value = await ref
          .read(preferencesRepositoryProvider)
          .get('diary.defaultSearchTab');
      if (!mounted) return;
      setState(() {
        if (const {'my_foods', 'meals', 'recipes'}.contains(value)) {
          selected = value!;
        }
        loading = false;
      });
    } catch (caught) {
      if (mounted) {
        setState(() {
          loading = false;
          error = caught;
        });
      }
    }
  }

  Future<void> _select(String value) async {
    if (saving || loading || error != null || value == selected) return;
    final previous = selected;
    setState(() {
      selected = value;
      saving = true;
    });
    try {
      await ref
          .read(preferencesRepositoryProvider)
          .set('diary.defaultSearchTab', value);
    } catch (_) {
      if (mounted) {
        setState(() => selected = previous);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.strings.text('Could not save changes.')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: loading
        ? Scaffold(
            appBar: AppBar(
              title: Text(_diaryText(context, 'Default search tab')),
            ),
            body: const Center(child: BilFeatureWelcomeStatus()),
          )
        : error != null
        ? Scaffold(
            appBar: AppBar(
              title: Text(_diaryText(context, 'Default search tab')),
            ),
            body: Center(
              child: FilledButton.icon(
                onPressed: _load,
                icon: const BilNavigationFeedback(
                  child: Icon(Icons.refresh_rounded),
                ),
                label: Text(context.strings.text('Retry')),
              ),
            ),
          )
        : _ChoiceScaffold(
            title: _diaryText(context, 'Default search tab'),
            options: const ['my_foods', 'meals', 'recipes'],
            selected: selected,
            enabled: !saving,
            label: (value) => _diaryText(context, value),
            onSelected: _select,
          ),
  );
}
