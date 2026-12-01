import 'dart:async';

import 'package:body_intelligence_log/features/daily_log/presentation/quick_macro_entry_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> open(
    WidgetTester tester,
    Future<void> Function(QuickMacroDraft draft) onSave, {
    bool requireCalories = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showQuickMacroEntryDialog(
                context: context,
                copy: (english, _) => english,
                mealLabel: 'Breakfast',
                onSave: onSave,
                requireCalories: requireCalories,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('meal Quick Add requires valid calories before confirm', (
    tester,
  ) async {
    QuickMacroDraft? saved;
    await open(tester, (draft) async => saved = draft, requireCalories: true);
    final confirm = find.byKey(const Key('quick-macro-confirm'));
    final calories = find.byKey(const Key('quick-macro-field-0'));
    final fat = find.byKey(const Key('quick-macro-field-3'));
    final carbs = find.byKey(const Key('quick-macro-field-2'));
    final protein = find.byKey(const Key('quick-macro-field-1'));
    bool canConfirm() => tester.widget<FilledButton>(confirm).onPressed != null;
    expect(find.text('Breakfast'), findsOneWidget);
    expect(find.text('Required'), findsOneWidget);
    expect(
      find.descendant(of: confirm, matching: find.byIcon(Icons.check_rounded)),
      findsOneWidget,
    );
    for (final field in [fat, carbs, protein]) {
      final input = find.descendant(
        of: field,
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(input).decoration?.suffixText, 'g');
    }
    expect(canConfirm(), isFalse);
    await tester.enterText(fat, '9');
    await tester.pump();
    expect(canConfirm(), isFalse);
    await tester.enterText(calories, '9');
    await tester.pump();
    expect(canConfirm(), isTrue);
    expect(saved, isNull);
    await tester.enterText(carbs, '-1');
    await tester.pump();
    expect(canConfirm(), isFalse);
    await tester.enterText(carbs, '');
    await tester.enterText(fat, '0');
    await tester.pump();
    expect(canConfirm(), isTrue);
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(saved?.calories, 9);
    expect(saved?.caloriesKnown, isTrue);
    expect(saved?.fat, 0);
    expect(saved?.fatKnown, isTrue);
    expect(saved?.proteinKnown, isFalse);
    expect(saved?.carbohydratesKnown, isFalse);
  });

  testWidgets('saves explicit fields without inventing blank macro evidence', (
    tester,
  ) async {
    QuickMacroDraft? saved;
    await open(tester, (draft) async => saved = draft);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Calories'),
      '455',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(saved?.calories, 455);
    expect(saved?.caloriesKnown, isTrue);
    expect(saved?.protein, 0);
    expect(saved?.proteinKnown, isFalse);
    expect(find.text('Quick Add macros'), findsNothing);
  });

  testWidgets(
    'Arabic Persian digits retain explicit zero and blank evidence in Quick Macro',
    (tester) async {
      QuickMacroDraft? saved;
      await open(tester, (draft) async => saved = draft);
      await tester.enterText(
        find.byKey(const Key('quick-macro-field-0')),
        '٤٥٥٫٥',
      );
      await tester.enterText(find.byKey(const Key('quick-macro-field-1')), '۰');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(saved?.calories, 455.5);
      expect(saved?.caloriesKnown, isTrue);
      expect(saved?.protein, 0);
      expect(saved?.proteinKnown, isTrue);
      expect(saved?.carbohydratesKnown, isFalse);
      expect(saved?.fatKnown, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('write failure keeps the dialog and entered draft', (
    tester,
  ) async {
    await open(tester, (_) async => throw StateError('rejected'));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Calories'),
      '455',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Quick Add macros'), findsOneWidget);
    expect(find.text('Could not save this entry. Try again.'), findsOneWidget);
    expect(find.text('455'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two callbacks in the same frame commit the draft only once', (
    tester,
  ) async {
    final pending = Completer<void>();
    var writes = 0;
    await open(tester, (_) {
      writes++;
      return pending.future;
    });
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Calories'),
      '455',
    );
    final submit = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add'))
        .onPressed!;
    submit();
    submit();
    final actualWrites = writes;
    pending.complete();
    await tester.pumpAndSettle();
    expect(actualWrites, 1);
    expect(find.text('Quick Add macros'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing the route releases every field controller', (
    tester,
  ) async {
    await open(tester, (_) async {});
    final controllers = tester
        .widgetList<TextFormField>(find.byType(TextFormField))
        .map((field) => field.controller!)
        .toList();
    expect(controllers, hasLength(4));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    for (final controller in controllers) {
      expect(() => controller.addListener(() {}), throwsFlutterError);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Quick Macro visual identity is centred in LTR', (tester) async {
    await open(tester, (_) async {});
    final dialog = find.byKey(const Key('quick-macro-dialog'));
    final lockup = _visualWordmark(const Key('quick-macro-wordmark'));
    expect(
      (tester.getRect(lockup).center.dx - tester.getRect(dialog).center.dx)
          .abs(),
      lessThanOrEqualTo(1),
    );
  });

  for (final requireCalories in [false, true]) {
    testWidgets(
      'compact RTL dark layout at 200% keeps fields, required=$requireCalories',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final semantics = tester.ensureSemantics();
        QuickMacroDraft? saved;

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ar'),
            theme: ThemeData.dark(useMaterial3: true).copyWith(
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFF1D4ED8),
                brightness: Brightness.dark,
              ),
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showQuickMacroEntryDialog(
                    context: context,
                    copy: (_, arabic) => arabic,
                    mealLabel: 'الإفطار',
                    requireCalories: requireCalories,
                    onSave: (draft) async => saved = draft,
                  ),
                  child: const Text('فتح'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('فتح'));
        await tester.pumpAndSettle();

        final wordmark = find.byKey(const Key('quick-macro-wordmark'));
        expect(wordmark, findsOneWidget);
        expect(tester.getSemantics(wordmark).label, 'Body Intelligence Log');
        expect(
          (tester
                      .getRect(
                        _visualWordmark(const Key('quick-macro-wordmark')),
                      )
                      .center
                      .dx -
                  tester
                      .getRect(find.byKey(const Key('quick-macro-dialog')))
                      .center
                      .dx)
              .abs(),
          lessThanOrEqualTo(1),
        );
        expect(find.byKey(const Key('quick-macro-field-0')), findsOneWidget);
        expect(find.byKey(const Key('quick-macro-field-3')), findsOneWidget);
        expect(find.text('إضافة'), findsOneWidget);
        if (requireCalories) {
          final calories = find.byKey(const Key('quick-macro-field-0'));
          final confirm = find.byKey(const Key('quick-macro-confirm'));
          expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
          expect(find.text('مطلوب'), findsOneWidget);
          await tester.ensureVisible(calories);
          await tester.enterText(calories, '٩');
          await tester.pump();
          expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
          await tester.ensureVisible(confirm);
          await tester.tap(confirm);
          await tester.pumpAndSettle();
          expect(saved?.calories, 9);
          expect(saved?.proteinKnown, isFalse);
          expect(saved?.carbohydratesKnown, isFalse);
          expect(saved?.fatKnown, isFalse);
        }
        expect(tester.takeException(), isNull);
        semantics.dispose();
      },
    );
  }
}

Finder _visualWordmark(Key ownerKey) => find
    .ancestor(
      of: find.descendant(
        of: find.byKey(ownerKey),
        matching: find.text('BODY INTELLIGENCE LOG'),
      ),
      matching: find.byType(Row),
    )
    .first;
