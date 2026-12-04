import 'dart:io';

import 'package:body_intelligence_log/app/router/app_router.dart';

import 'package:body_intelligence_log/app/localization/runtime_copy_extended.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the app router resolves the diary day editor', () {
    final route = AppRouter.router.configuration.findMatch(
      Uri.parse('/settings/diary/day-start'),
    );
    expect(route.isError, isFalse);
  });

  test('reference diary settings expose persisted functional subpages', () {
    final page = [
      'lib/features/settings/reference_preferences_pages.dart',
      'lib/features/settings/reference_preferences_diary_search_tab.dart',
      'lib/features/settings/reference_preferences_controls.dart',
      'lib/features/settings/reference_preferences_numeric.dart',
      'lib/features/settings/reference_preferences_macros.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');
    final router = [
      File('lib/app/router/app_router.dart').readAsStringSync(),
      File('lib/app/router/app_community_routes.dart').readAsStringSync(),
    ].join('\n');
    for (final route in const [
      '/settings/diary/day-start',
      '/settings/diary/search-tab',
      '/settings/diary/sharing',
      '/settings/diary/meal-names',
    ]) {
      expect(router, contains(route));
      expect(page, contains(route));
    }
    for (final locale in const ["'ar'", "'en'", "'fr'", "'es'", "'tr'"]) {
      expect(page, contains(locale));
    }
    expect(page, contains('diary.defaultSearchTab'));
    expect(page, contains('diary.sharingKeySha256'));
    expect(page, contains('sha256.convert'));
    expect(page, contains('DiarySharingSupportRepository'));
    expect(page, contains('setDiarySharing('));
    expect(page, contains("'diary-sharing-\$option'"));
    expect(
      page,
      isNot(
        contains("for (final option in const ['public', 'friends', 'locked'])"),
      ),
    );
    final editor = page.split('class _MealNamesState ').last;
    expect(
      editor,
      contains(r"String _keyFor(int index) => 'diary.mealName.$index'"),
    );
    expect(editor, contains('widget.repository.get(_keyFor(i))'));
    expect(editor, contains('final key = _keyFor(entry.key)'));
    expect(editor, contains('expected[key] = saved[entry.key]'));
    expect(
      editor,
      matches(
        RegExp(
          r'widget\.repository\.mutateIfUnchanged\(\s*expected: expected,\s*set: set,\s*remove: remove,\s*isCurrent:',
        ),
      ),
    );
  });

  test('new diary truth copy has direct extended-locale entries', () {
    for (final key in const [
      'If you share your diary, your weight and eating habits may be visible to the people you choose.',
      'Customize the four supported meal names. Empty slots are hidden from the diary.',
    ]) {
      final values = ExtendedRuntimeCopy.values[key];
      expect(values, isNotNull, reason: key);
      for (final locale in ExtendedRuntimeCopy.supported) {
        final value = values![locale]?.trim();
        expect(value, isNotNull, reason: '$key [$locale]');
        expect(value, isNotEmpty, reason: '$key [$locale]');
        expect(value, isNot(key), reason: '$key [$locale]');
      }
    }
  });
}
