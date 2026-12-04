import 'package:body_intelligence_log/app/localization/bil_locale_names.dart';
import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/features/web_diary/web_diary_app.dart';
import 'package:body_intelligence_log/features/web_diary/web_diary_copy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all 25 locales provide web-only auth, conflict and restore text', () {
    const messages = [
      ('Sign in to view your diary', 'سجّل الدخول لعرض يومياتك'),
      (
        'Your email may contain a code or a sign-in link. Open the link in the browser where you requested it.',
        'قد يحتوي البريد على رمز أو رابط دخول. افتح الرابط في المتصفح الذي طلبته منه.',
      ),
      (
        'Two changes overlap. This browser kept your edits and paused their upload.',
        'يوجد تعارض بين تعديلين. احتفظ هذا المتصفح بتعديلاتك وأوقف رفعها مؤقتًا.',
      ),
      ('Print day', 'طباعة اليوم'),
      ('Day setting restored.', 'تمت استعادة إعداد اليوم.'),
    ];
    for (final tag in BilLocalePolicy.productionTags) {
      for (final (en, ar) in messages) {
        final value = WebDiaryCopy.resolve(tag, en, ar);
        expect(value, isNotEmpty, reason: '$tag needs $en');
        if (tag == 'en') {
          expect(value, en);
        } else if (tag == 'ar') {
          expect(value, ar);
        } else {
          expect(value, isNot(en), reason: '$tag fell back for $en');
        }
      }
      final template = WebDiaryCopy.resolve(
        tag,
        '{value} g protein',
        '{value} غ بروتين',
      );
      expect(RegExp(r'\{value\}').allMatches(template), hasLength(1));
    }
  });

  testWidgets('language menu offers 25 tags and updates copy and direction', (
    tester,
  ) async {
    await tester.pumpWidget(const WebDiaryApp());
    final language = find.byKey(const Key('web-diary-language'));
    final control = tester.widget<PopupMenuButton<String>>(language);
    final items = control.itemBuilder(tester.element(language));
    expect(
      items.whereType<PopupMenuItem<String>>().map((item) => item.value),
      orderedEquals(BilLocaleNames.englishFirstAlphabeticalTags),
    );
    expect(items, hasLength(25));
    expect(find.text('Private diary unavailable'), findsOneWidget);

    await tester.tap(language);
    await tester.pumpAndSettle();
    await tester.tap(find.text('العربية').hitTestable());
    await tester.pumpAndSettle();
    final arabic = find.text('اليوميات الخاصة غير متاحة');
    expect(arabic, findsOneWidget);
    expect(Directionality.of(tester.element(arabic)), TextDirection.rtl);

    tester.widget<PopupMenuButton<String>>(language).onSelected!('de');
    await tester.pumpAndSettle();
    final german = find.text('Privates Tagebuch nicht verfügbar.');
    expect(german, findsOneWidget);
    expect(Directionality.of(tester.element(german)), TextDirection.ltr);
  });

  testWidgets('browser zh-TW uses Traditional Chinese copy', (tester) async {
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.localesTestValue = const [Locale('zh', 'TW')];
    addTearDown(dispatcher.clearLocalesTestValue);
    await tester.pumpWidget(const WebDiaryApp());
    expect(find.text('私人日誌無法使用。'), findsOneWidget);
  });

  testWidgets('unsupported browser language keeps the English fallback', (
    tester,
  ) async {
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.localesTestValue = const [Locale('sv', 'SE')];
    addTearDown(dispatcher.clearLocalesTestValue);
    await tester.pumpWidget(const WebDiaryApp());
    expect(find.text('Private diary unavailable'), findsOneWidget);
  });
}
