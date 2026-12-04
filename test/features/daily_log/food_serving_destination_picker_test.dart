import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/food_serving_destination_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final anchor = DateTime(2026, 12, 29, 16);
  Finder day(int index) => find.byKey(Key('food-serving-day-$index'));

  SemanticsProperties semantics(WidgetTester tester, int index) => tester
      .widget<Semantics>(
        find.descendant(of: day(index), matching: find.byType(Semantics)).first,
      )
      .properties;

  Future<void> show(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    TextScaler scale = TextScaler.noScaling,
    DateTime? lastDay,
    ValueChanged<String>? mealChanged,
    ValueChanged<Set<DateTime>>? daysChanged,
  }) async {
    var meal = 'breakfast';
    var dates = {anchor};
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: scale),
              child: Center(
                child: SizedBox(
                  width: 280,
                  child: StatefulBuilder(
                    builder: (context, setState) =>
                        FoodServingDestinationPicker(
                          anchorDay: anchor,
                          mealType: meal,
                          mealLabels: locale.languageCode == 'ar'
                              ? const {
                                  'breakfast':
                                      'وجبة الفطور المخصصة لهذا الحساب',
                                  'dinner': 'عشاء الأسرة',
                                }
                              : const {
                                  'breakfast': 'First meal',
                                  'dinner': 'Custom evening',
                                },
                          selectedDays: dates,
                          lastSelectableDay: lastDay,
                          onMealChanged: (value) {
                            setState(() => meal = value);
                            mealChanged?.call(value);
                          },
                          onDaysChanged: (value) {
                            setState(() => dates = value);
                            daysChanged?.call(value);
                          },
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('passes the real meal key and an ordered nonempty day set', (
    tester,
  ) async {
    final mealChanges = <String>[];
    final dayChanges = <Set<DateTime>>[];
    await show(
      tester,
      mealChanged: mealChanges.add,
      daysChanged: dayChanges.add,
    );
    final picker = find.byKey(const Key('food-serving-meal-picker'));
    expect(find.text('First meal'), findsOneWidget);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom evening').last);
    await tester.pumpAndSettle();
    expect(mealChanges, ['dinner']);
    expect(find.text('Custom evening'), findsOneWidget);

    expect(semantics(tester, 0).selected, isTrue);
    await tester.tap(day(0));
    await tester.pumpAndSettle();
    expect(dayChanges, isEmpty);
    expect(foodServingDestinationDays(anchor).last, DateTime(2027, 1, 4));
    await tester.ensureVisible(day(3));
    await tester.tap(day(3));
    await tester.pumpAndSettle();
    expect(dayChanges.single.toList(), [
      DateTime(2026, 12, 29),
      DateTime(2027),
    ]);
    expect(semantics(tester, 3).selected, isTrue);
    await tester.ensureVisible(day(0));
    await tester.tap(day(0));
    await tester.pumpAndSettle();
    expect(dayChanges.last, {DateTime(2027)});
    await tester.ensureVisible(day(3));
    await tester.tap(day(3));
    await tester.pumpAndSettle();
    expect(dayChanges, hasLength(2));
  });

  testWidgets('RTL enlarged controls keep the day and full date accessible', (
    tester,
  ) async {
    await show(
      tester,
      locale: const Locale('ar'),
      scale: TextScaler.linear(2),
      lastDay: DateTime(2026, 12, 30),
    );
    final context = tester.element(day(0));
    final localizations = MaterialLocalizations.of(context);
    expect(Directionality.of(context), TextDirection.rtl);
    expect(
      tester.getCenter(day(0)).dx,
      greaterThan(tester.getCenter(day(1)).dx),
    );
    expect(semantics(tester, 0).label, localizations.formatFullDate(anchor));
    expect(
      find.descendant(
        of: day(0),
        matching: find.text(localizations.formatDecimal(29)),
      ),
      findsOneWidget,
    );
    expect(semantics(tester, 2).enabled, isFalse);
    await tester.ensureVisible(day(6));
    await tester.pumpAndSettle();
    expect(day(6).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
