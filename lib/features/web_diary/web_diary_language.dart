part of 'web_diary_app.dart';

String _localeTag(BuildContext context) =>
    BilLocalePolicy.canonicalTag(Localizations.localeOf(context));

String _text(BuildContext context, String en, String ar) =>
    WebDiaryCopy.resolve(_localeTag(context), en, ar);

typedef _DiaryStatus = ({String en, String ar});
_DiaryStatus _message(String en, String ar) => (en: en, ar: ar);

String _valueText(BuildContext context, String en, String ar, String value) =>
    _text(context, en, ar).replaceAll('{value}', value);

String _wholeNumber(BuildContext context, num? value) => value == null
    ? '—'
    : NumberFormat.decimalPattern(_localeTag(context)).format(value.round());

final class _WebDiaryLocaleSelection extends InheritedWidget {
  const _WebDiaryLocaleSelection({
    required this.onSelected,
    required super.child,
  });

  final ValueChanged<String> onSelected;

  @override
  bool updateShouldNotify(_WebDiaryLocaleSelection oldWidget) =>
      oldWidget.onSelected != onSelected;
}

Widget _languageMenu(BuildContext context) {
  final selection = context
      .dependOnInheritedWidgetOfExactType<_WebDiaryLocaleSelection>()!;
  return PopupMenuButton<String>(
    key: const Key('web-diary-language'),
    tooltip: _text(context, 'Language', 'اللغة'),
    icon: const Icon(Icons.language),
    initialValue: _localeTag(context),
    onSelected: selection.onSelected,
    itemBuilder: (_) => [
      for (final tag in BilLocaleNames.englishFirstAlphabeticalTags)
        PopupMenuItem(
          value: tag,
          child: Text(
            BilLocaleNames.native[tag]!,
            textDirection: BilLocalePolicy.isRtlTag(tag)
                ? TextDirection.rtl
                : TextDirection.ltr,
          ),
        ),
    ],
  );
}

final class WebDiaryApp extends StatefulWidget {
  const WebDiaryApp({
    this.client,
    this.clock = DateTime.now,
    this.authRedirect,
    this.googleHealthQa,
    super.key,
  });
  final SupabaseClient? client;
  final DateTime Function() clock;
  final WebDiaryAuthRedirect? authRedirect;
  final GoogleHealthQaConfiguration? googleHealthQa;

  @override
  State<WebDiaryApp> createState() => _WebDiaryAppState();
}

final class _WebDiaryAppState extends State<WebDiaryApp> {
  Locale? _locale;

  void _selectLocale(String tag) {
    setState(() => _locale = BilLocalePolicy.localeFromTag(tag));
  }

  @override
  Widget build(BuildContext context) {
    final home = widget.client == null
        ? Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(actions: [_languageMenu(context)]),
              body: Center(
                child: Text(
                  _text(
                    context,
                    'Private diary unavailable',
                    'اليوميات الخاصة غير متاحة',
                  ),
                ),
              ),
            ),
          )
        : ProviderScope(
            child: _WebDiaryAuth(
              client: widget.client!,
              clock: widget.clock,
              authRedirect: widget.authRedirect,
              googleHealthQa: widget.googleHealthQa,
            ),
          );
    return _WebDiaryLocaleSelection(
      onSelected: _selectLocale,
      child: MaterialApp(
        title: 'Body Intelligence Log',
        // Flutter can prefer the browser's default route over initialRoute.
        // Build the one trusted root route without reading the browser value.
        onGenerateInitialRoutes: (_) => [
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: Navigator.defaultRouteName),
            builder: (_) => home,
          ),
        ],
        debugShowCheckedModeBanner: false,
        locale: _locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localeListResolutionCallback: _resolveWebLocale,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF174985)),
          useMaterial3: true,
          visualDensity: VisualDensity.standard,
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
          ),
        ),
        routes: {Navigator.defaultRouteName: (_) => home},
      ),
    );
  }
}

Locale _resolveWebLocale(List<Locale>? desired, Iterable<Locale> available) {
  final preferred = desired?.map((locale) {
    if (locale.languageCode != 'zh' || locale.scriptCode != null) return locale;
    final script = const {'TW', 'HK', 'MO'}.contains(locale.countryCode)
        ? 'Hant'
        : 'Hans';
    return Locale.fromSubtags(languageCode: 'zh', scriptCode: script);
  }).toList();
  // The web diary previously fell back to English for unsupported locales.
  return basicLocaleListResolution(preferred, [
    const Locale('en'),
    ...available.where((item) => item.languageCode != 'en'),
  ]);
}
