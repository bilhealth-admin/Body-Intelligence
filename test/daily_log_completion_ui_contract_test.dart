import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('diary exposes explicit complete and reopen lifecycle actions', () {
    final page = [
      'lib/features/daily_log/daily_log_page.dart',
      'lib/features/daily_log/daily_log_page_layout.dart',
      'lib/features/daily_log/daily_log_diary_status.dart',
    ].map((path) => File(path).readAsStringSync()).join('\n');
    final actions = File(
      'lib/features/daily_log/daily_log_page_actions.dart',
    ).readAsStringSync();
    final navigation = File(
      'lib/features/daily_log/daily_log_navigation_actions.dart',
    ).readAsStringSync();

    expect(page, contains("Key('daily-log-lifecycle-card')"));
    expect(page, contains("'daily-log-complete-day'"));
    expect(page, contains("'daily-log-reopen-day'"));
    expect(actions, contains('repository.closeDay(date)'));
    expect(actions, contains('reopenDay(date)'));
    expect(actions, contains('_ensureDiaryOpen()'));
    expect(navigation, contains("case 'quick-macros':"));
    expect(navigation, contains('await _quickAddMacros();'));
    expect(page, contains('(type, title) => _quickAddMacros('));
    expect(
      actions,
      contains('_quickAddMacros({String? meal, String? mealLabel})'),
    );
    expect(actions, contains('final committedMealType = meal ?? mealType;'));
    expect(actions, contains('addQuickMacroEntry'));
  });
}
