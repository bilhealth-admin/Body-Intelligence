import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/app/localization/cloud_custom_diary_conflict_copy.dart';
import 'package:body_intelligence_log/features/cloud_platform/presentation/cloud_custom_diary_conflict_details.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_nutrition_snapshot_codec.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

CloudNutritionSnapshot _snapshot(
  String type,
  Map<String, Object?> data, {
  bool deleted = false,
}) => CloudNutritionSnapshot(
  scope: 'nutrition',
  type: type,
  id: 'private-record-id',
  deleted: deleted,
  data: data,
);

Future<void> _pump(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  CloudNutritionSnapshot? local,
  required CloudNutritionSnapshot remote,
  bool canUseCloud = true,
}) => tester.pumpWidget(
  MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(
      body: CloudCustomDiaryConflictDetails(
        local: local,
        remote: remote,
        canUseCloud: canUseCloud,
      ),
    ),
  ),
);

void main() {
  testWidgets('shows each version in saved order with archived slots', (
    tester,
  ) async {
    await _pump(
      tester,
      local: _snapshot('slot_layout', {
        'slots': [
          {'name': 'Training snack', 'archived': false},
          {'name': 'Late meal', 'archived': true},
        ],
      }),
      remote: _snapshot('slot_layout', {
        'slots': [
          {'name': 'Late meal', 'archived': false},
          {'name': 'Training snack', 'archived': true},
          {'name': 'Night shift', 'archived': false},
        ],
      }),
    );
    expect(find.text('Meal slots'), findsOneWidget);
    expect(find.text('Training snack\nLate meal · Archived'), findsOneWidget);
    expect(
      find.text('Late meal\nTraining snack · Archived\nNight shift'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Slots found on only one device are kept.'),
      findsOneWidget,
    );
    expect(find.textContaining('private-record-id'), findsNothing);
  });

  testWidgets(
    'shows the meal day, actual slot and unavailable cloud in French',
    (tester) async {
      await _pump(
        tester,
        locale: const Locale('fr'),
        local: _snapshot('slot_meal', {
          'meal': {
            'name': 'Soupe',
            'dayKey': '2026-12-04',
            'slotName': 'Dîner tardif',
            'slotArchived': false,
          },
        }),
        remote: _snapshot('slot_meal', {
          'meal': {
            'name': 'Soupe de lentilles',
            'dayKey': '2026-12-05',
            'slotName': 'Repas du soir',
            'slotArchived': true,
          },
        }),
        canUseCloud: false,
      );
      expect(find.text('Cet appareil'), findsOneWidget);
      expect(find.text('Soupe\n2026-12-04\nDîner tardif'), findsOneWidget);
      expect(
        find.text('Soupe de lentilles\n2026-12-05\nRepas du soir · Archivé'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Vérifiez vos créneaux de repas'),
        findsOneWidget,
      );
      expect(find.textContaining('Nutrition goals'), findsNothing);
    },
  );

  testWidgets(
    'shows absence truthfully for already deleted or missing versions',
    (tester) async {
      await _pump(tester, remote: _snapshot('slot_meal', {}, deleted: true));
      expect(find.text('No saved record'), findsNWidgets(2));
    },
  );

  test('all production locales have dedicated conflict copy', () {
    final english = cloudCustomDiaryConflictCopy(const Locale('en'));
    for (final tag in BilLocalePolicy.productionTags.where(
      (tag) => tag != 'en',
    )) {
      final copy = cloudCustomDiaryConflictCopy(
        BilLocalePolicy.localeFromTag(tag),
      );
      expect(copy.layoutChoice, isNot(english.layoutChoice), reason: tag);
      expect(copy.unavailable, isNot(english.unavailable), reason: tag);
    }
  });
}
