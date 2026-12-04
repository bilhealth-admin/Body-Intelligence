import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/features/dashboard/today_home_widget.dart';
import 'package:body_intelligence_log/features/settings/today_home_widget_privacy_copy.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the settings choice and failure messages exist in all 25 BIL locales',
    () {
      expect(
        todayWidgetPrivacyStrings.keys.toSet(),
        BilLocalePolicy.productionTags,
      );
      final en = todayWidgetPrivacyCopy(const Locale('en'));
      for (final tag in BilLocalePolicy.productionTags) {
        final locale = BilLocalePolicy.localeFromTag(tag);
        final copy = todayWidgetPrivacyCopy(locale);
        expect(copy.title, isNotEmpty, reason: tag);
        expect(copy.description, isNotEmpty, reason: tag);
        expect(copy.saveError, isNotEmpty, reason: tag);
        if (tag != 'en') {
          expect(copy.title, isNot(en.title), reason: tag);
          expect(copy.description, isNot(en.description), reason: tag);
          expect(copy.saveError, isNot(en.saveError), reason: tag);
        }
      }

      for (final (first, second) in [
        ('pt-BR', 'pt-PT'),
        ('zh-Hans', 'zh-Hant'),
      ]) {
        expect(
          todayWidgetPrivacyCopy(BilLocalePolicy.localeFromTag(first)).title,
          isNot(
            todayWidgetPrivacyCopy(BilLocalePolicy.localeFromTag(second)).title,
          ),
        );
      }
      expect(
        BilLocalePolicy.productionTags.where(BilLocalePolicy.isRtlTag),
        unorderedEquals(['ar', 'fa', 'ur']),
      );
    },
  );

  test(
    'the widget can receive language before any health data is shared',
    () async {
      final messages = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(todayWidgetChannel, (call) async {
        messages.add(call);
        return true;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(todayWidgetChannel, null),
      );

      for (final tag in BilLocalePolicy.productionTags) {
        expect(
          await setTodayHomeWidgetLocale(BilLocalePolicy.localeFromTag(tag)),
          isTrue,
        );
      }
      expect(await setTodayHomeWidgetLocale(const Locale('xx')), isFalse);
      expect(messages.map((call) => call.method).toSet(), {'setLocale'});
      expect(
        messages.map((call) => call.arguments),
        unorderedEquals(BilLocalePolicy.productionTags),
      );
    },
  );
}
