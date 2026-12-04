import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/features/commerce/domain/free_plan.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/profile/providers/profile_auth_identity_provider.dart';
import 'package:body_intelligence_log/features/settings/reference_settings_copy.dart';
import 'package:body_intelligence_log/features/settings/reference_settings_home_page.dart';
import 'package:body_intelligence_log/features/settings/settings_page.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The pre-extraction BIL Settings widgets establish the visual authority.
/// This intentionally does not call the new shared typography resolver.
class _SettingsBeforeExtraction extends StatelessWidget {
  const _SettingsBeforeExtraction();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const CupertinoNavigationBar(
      middle: Text(
        'Baseline title',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    body: CupertinoListSection.insetGrouped(
      header: Text(
        'Baseline section',
        style: TextStyle(
          color: CupertinoColors.label
              .resolveFrom(context)
              .withValues(alpha: .82),
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      children: const [CupertinoListTile(title: Text('Baseline row'))],
    ),
  );
}

TextStyle _renderedStyle(WidgetTester tester, String label) {
  final text = find.text(label).first;
  final rich = find.descendant(of: text, matching: find.byType(RichText));
  expect(rich, findsOneWidget, reason: label);
  // Inheritance controls composition, not a rendered font/color property.
  return tester.widget<RichText>(rich).text.style!.copyWith(inherit: false);
}

void main() {
  for (final locale in const [Locale('en'), Locale('ar')]) {
    for (final brightness in Brightness.values) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'More matches unchanged Settings text ${locale.languageCode}/${brightness.name}/$scale',
          (tester) async {
            tester.view.physicalSize = const Size(430, 1000);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            final database = AppDatabase.forTesting(
              DatabaseConnection(
                NativeDatabase.memory(),
                closeStreamsSynchronously: true,
              ),
            );
            final container = ProviderContainer(
              overrides: [
                databaseProvider.overrideWithValue(database),
                verifiedSubscriptionStateProvider.overrideWithValue(
                  AsyncData(FreePlan.createState()),
                ),
                profileAuthIdentityProvider.overrideWithValue(
                  const AsyncData(ProfileAuthIdentity.local()),
                ),
              ],
            );
            Future<void> show(String name, Widget page) async {
              await tester.pumpWidget(
                UncontrolledProviderScope(
                  container: container,
                  child: MaterialApp(
                    key: ValueKey(name),
                    theme: ThemeData(
                      platform: TargetPlatform.iOS,
                      brightness: brightness,
                      cupertinoOverrideTheme: scale == 2
                          ? const CupertinoThemeData(
                              textTheme: CupertinoTextThemeData(
                                textStyle: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: -.2,
                                  color: Color(0xFF785A81),
                                ),
                              ),
                            )
                          : null,
                    ),
                    builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: TextScaler.linear(scale)),
                      child: child!,
                    ),
                    locale: locale,
                    supportedLocales: AppLocalizations.supportedLocales,
                    localizationsDelegates: const [
                      AppLocalizations.delegate,
                      GlobalMaterialLocalizations.delegate,
                      GlobalWidgetsLocalizations.delegate,
                      GlobalCupertinoLocalizations.delegate,
                    ],
                    home: page,
                  ),
                ),
              );
              await tester.pumpAndSettle();
            }

            try {
              await show('baseline', const _SettingsBeforeExtraction());
              final originalTitle = _renderedStyle(tester, 'Baseline title');
              final originalSection = _renderedStyle(
                tester,
                'Baseline section',
              );
              final originalRow = _renderedStyle(tester, 'Baseline row');

              await show('settings', const ReferenceSettingsHomePage());
              final settingsContext = tester.element(
                find.byType(ReferenceSettingsHomePage),
              );
              final copy = ReferenceSettingsCopy.of(settingsContext);
              expect(_renderedStyle(tester, copy('Settings')), originalTitle);
              expect(
                _renderedStyle(tester, copy('Account & profile')),
                originalSection,
              );
              expect(_renderedStyle(tester, copy('Profile')), originalRow);

              await show('more', const SettingsPage());
              final moreContext = tester.element(find.byType(SettingsPage));
              final moreCopy = ReferenceSettingsCopy.of(moreContext);
              expect(_renderedStyle(tester, moreCopy('More')), originalTitle);
              final section = find.text(moreCopy('Account & profile'));
              await tester.scrollUntilVisible(section, 200);
              expect(
                _renderedStyle(tester, moreCopy('Account & profile')),
                originalSection,
              );
              final profile = find.text(moreCopy('My Profile'));
              await tester.scrollUntilVisible(profile, 150);
              expect(
                _renderedStyle(tester, moreCopy('My Profile')),
                originalRow,
              );
              expect(
                Directionality.of(tester.element(profile)),
                locale.languageCode == 'ar'
                    ? TextDirection.rtl
                    : TextDirection.ltr,
              );
              expect(tester.takeException(), isNull);
            } finally {
              await tester.pumpWidget(const SizedBox.shrink());
              container.dispose();
              await tester.pump(const Duration(milliseconds: 50));
              await tester.runAsync(database.close);
            }
          },
        );
      }
    }
  }
}
