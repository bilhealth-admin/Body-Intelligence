import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/theme/bil_flagship_theme.dart';
import 'package:body_intelligence_log/app/theme/bil_semantic_icons.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/daily_log_input_sections.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/quick_macro_entry_dialog.dart';
import 'package:body_intelligence_log/features/settings/settings_page.dart';
import 'package:drift/native.dart';
import 'package:flutter/cupertino.dart' show CupertinoTheme;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  for (final direction in TextDirection.values) {
    for (final brightness in Brightness.values) {
      testWidgets('Shared theme separates unconfigured icon rows in '
          '${direction.name} ${brightness.name}', (tester) async {
        _setPhoneSurface(tester);
        await tester.pumpWidget(
          _localizedApp(
            direction: direction,
            theme: brightness == Brightness.dark
                ? BilFlagshipTheme.dark()
                : BilFlagshipTheme.light(),
            home: const Scaffold(
              body: ListTile(
                leading: BilSemanticIconBadge(kind: BilSemanticIconKind.health),
                title: Text('Body context'),
                subtitle: Text('An entry point with no local spacing override'),
                trailing: Icon(Icons.chevron_right_rounded),
                onTap: _noop,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final tile = find.byType(ListTile);
        expect(tester.widget<ListTile>(tile).horizontalTitleGap, isNull);
        for (final text
            in find
                .descendant(of: tile, matching: find.byType(Text))
                .evaluate()) {
          expect(
            _directionalGap(
              direction: direction,
              leading: tester.getRect(find.byType(BilSemanticIconBadge)),
              title: tester.getRect(find.byWidget(text.widget)),
            ),
            greaterThanOrEqualTo(12),
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
    testWidgets(
      'Daily Water artwork keeps a 12 px title gap in ${direction.name}',
      (tester) async {
        _setPhoneSurface(tester);
        await tester.pumpWidget(
          _localizedApp(
            direction: direction,
            home: const Scaffold(
              body: DailyWaterShortcut(entries: AsyncData([]), onTap: _noop),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final shortcut = find.byKey(const Key('daily-log-water-shortcut'));
        final artwork = find.descendant(
          of: shortcut,
          matching: find.byKey(const Key('daily-water-shortcut-art')),
        );
        final title = find.descendant(
          of: shortcut,
          matching: find.text('Water'),
        );
        final tile = find.descendant(
          of: shortcut,
          matching: find.byType(ListTile),
        );

        expect(artwork, findsOneWidget);
        expect(title, findsOneWidget);
        expect(tester.widget<ListTile>(tile).horizontalTitleGap, 12);
        expect(Directionality.of(tester.element(tile)), direction);
        expect(
          _directionalGap(
            direction: direction,
            leading: tester.getRect(artwork),
            title: tester.getRect(title),
          ),
          greaterThanOrEqualTo(12),
        );
      },
    );

    testWidgets(
      'More secondary rows have distinct tappable leading icons in ${direction.name}',
      (tester) async {
        _setPhoneSurface(tester);
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);
        final router = GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => const SettingsPage()),
            for (final path in [
              '/settings/preferences',
              '/notification-settings',
            ])
              GoRoute(
                path: path,
                builder: (_, _) => Scaffold(body: Text(path)),
              ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              verifiedSubscriptionStateProvider.overrideWithValue(
                AsyncData(FreePlan.createState()),
              ),
            ],
            child: _localizedApp(
              direction: direction,
              home: Router.withConfig(config: router),
            ),
          ),
        );
        await tester.pumpAndSettle();

        for (final (label, kind, path) in [
          (
            'Settings',
            BilSemanticIconKind.preferences,
            '/settings/preferences',
          ),
          (
            'Reminders',
            BilSemanticIconKind.notifications,
            '/notification-settings',
          ),
        ]) {
          final title = find.text(label);
          await tester.scrollUntilVisible(
            title,
            250,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(title);
          final tile = find.ancestor(
            of: title,
            matching: find.byType(ListTile),
          );
          final row = tester.widget<ListTile>(tile);
          final badge = find.descendant(
            of: find.byWidget(row.leading!),
            matching: find.byKey(Key('more-premium-icon-${kind.name}')),
          );
          expect(badge, findsOneWidget);
          expect(row.horizontalTitleGap, 8);
          expect(
            _directionalGap(
              direction: direction,
              leading: tester.getRect(badge),
              title: tester.getRect(title),
            ),
            greaterThanOrEqualTo(8),
          );
          expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
          final titleParagraph = find.descendant(
            of: title,
            matching: find.byType(RichText),
          );
          final renderedStyle = tester
              .widget<RichText>(titleParagraph)
              .text
              .style;
          final settingsStyle = CupertinoTheme.of(
            tester.element(title),
          ).textTheme.textStyle;
          expect(renderedStyle?.fontSize, 17);
          expect(renderedStyle, settingsStyle.copyWith(inherit: false));
          expect(Directionality.of(tester.element(tile)), direction);
          await tester.tap(badge);
          await tester.pumpAndSettle();
          expect(find.text(path), findsOneWidget);
          router.pop();
          await tester.pumpAndSettle();
        }

        final action = find.byKey(const Key('settings-review-onboarding'));
        await tester.scrollUntilVisible(
          action,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        final glyph = find.descendant(
          of: action,
          matching: find.byIcon(Icons.chevron_right_rounded),
        );
        expect(glyph, findsOneWidget);
        expect(Icons.chevron_right_rounded.matchTextDirection, isTrue);
        final mirrored = find.descendant(
          of: glyph,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Transform && widget.transform.storage[0] == -1,
          ),
        );
        expect(
          mirrored,
          direction == TextDirection.rtl ? findsOneWidget : findsNothing,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Quick Macro info tiles keep a 12 px title gap in ${direction.name}',
      (tester) async {
        _setPhoneSurface(tester);
        await tester.pumpWidget(
          _localizedApp(
            direction: direction,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showQuickMacroEntryDialog(
                    context: context,
                    copy: (english, _) => english,
                    mealLabel: 'Breakfast',
                    initialTime: const TimeOfDay(hour: 9, minute: 41),
                    onSave: (_) async {},
                  ),
                  child: const Text('Open quick macros'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open quick macros'));
        await tester.pumpAndSettle();

        final title = find.text('Meal');
        final tile = find.ancestor(of: title, matching: find.byType(ListTile));
        final badge = find.descendant(
          of: tile,
          matching: find.byType(BilSemanticIconBadge),
        );

        expect(tile, findsOneWidget);
        expect(badge, findsOneWidget);
        expect(tester.widget<ListTile>(tile).horizontalTitleGap, 12);
        expect(Directionality.of(tester.element(tile)), direction);
        expect(
          _directionalGap(
            direction: direction,
            leading: tester.getRect(badge),
            title: tester.getRect(title),
          ),
          greaterThanOrEqualTo(12),
        );
      },
    );
  }
}

void _setPhoneSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _localizedApp({
  required TextDirection direction,
  required Widget home,
  ThemeData? theme,
}) => MaterialApp(
  theme: theme ?? BilFlagshipTheme.light(),
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  builder: (context, child) => Directionality(
    textDirection: direction,
    child: child ?? const SizedBox.shrink(),
  ),
  home: home,
);

double _directionalGap({
  required TextDirection direction,
  required Rect leading,
  required Rect title,
}) => switch (direction) {
  TextDirection.ltr => title.left - leading.right,
  TextDirection.rtl => leading.left - title.right,
};

void _noop() {}
