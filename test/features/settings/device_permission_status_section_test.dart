import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/services/runtime_permission_policy.dart';
import 'package:body_intelligence_log/features/settings/device_permission_status_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

final class _PermissionPolicy extends BilRuntimePermissionPolicy {
  _PermissionPolicy(this.states);

  final Map<BilRuntimeCapability, BilRuntimePermissionState> states;
  final checked = <BilRuntimeCapability>[];
  var requests = 0;
  var settingsOpens = 0;

  @override
  Future<BilRuntimePermissionState> status(
    BilRuntimeCapability capability,
  ) async {
    checked.add(capability);
    return states[capability] ?? (throw Exception('no status'));
  }

  @override
  Future<BilRuntimePermissionState> request(
    BilRuntimeCapability capability,
  ) async {
    requests++;
    return BilRuntimePermissionState.denied;
  }

  @override
  Future<bool> openSettings() async {
    settingsOpens++;
    return true;
  }
}

Future<void> _show(
  WidgetTester tester,
  _PermissionPolicy policy, {
  required VoidCallback onHealth,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(splashFactory: NoSplash.splashFactory),
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: ListView(
          children: [
            DevicePermissionStatusSection(
              policy: policy,
              onManageHealth: onHealth,
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('device-permissions-summary')));
  await tester.pumpAndSettle();
}

Finder _rowText(BilRuntimeCapability capability, String text) =>
    find.descendant(
      of: find.byKey(ValueKey('device-permission-${capability.name}')),
      matching: find.text(text),
    );

void main() {
  testWidgets(
    'iPhone reports each permission separately and refreshes on resume',
    (tester) async {
      final policy = _PermissionPolicy({
        BilRuntimeCapability.camera: BilRuntimePermissionState.granted,
        BilRuntimeCapability.microphone: BilRuntimePermissionState.restricted,
        BilRuntimeCapability.speechRecognition:
            BilRuntimePermissionState.permanentlyDenied,
        BilRuntimeCapability.notifications: BilRuntimePermissionState.denied,
      });
      var healthOpens = 0;
      await _show(tester, policy, onHealth: () => healthOpens++);

      expect(_rowText(BilRuntimeCapability.camera, 'مسموح'), findsOneWidget);
      expect(
        _rowText(BilRuntimeCapability.microphone, 'مقيّد من النظام'),
        findsOneWidget,
      );
      expect(
        _rowText(
          BilRuntimeCapability.speechRecognition,
          'متوقف في إعدادات النظام',
        ),
        findsOneWidget,
      );
      expect(policy.requests, 0);
      expect(
        _rowText(BilRuntimeCapability.notifications, 'غير مسموح حاليًا'),
        findsOneWidget,
      );

      final settings = find.text('فتح إعدادات النظام');
      await tester.ensureVisible(settings);
      await tester.tap(settings);
      await tester.pumpAndSettle();
      expect(policy.settingsOpens, 1);

      policy.states[BilRuntimeCapability.microphone] =
          BilRuntimePermissionState.granted;
      policy.states[BilRuntimeCapability.notifications] =
          BilRuntimePermissionState.granted;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(
        _rowText(BilRuntimeCapability.microphone, 'مسموح'),
        findsOneWidget,
      );
      expect(
        _rowText(BilRuntimeCapability.notifications, 'مسموح'),
        findsOneWidget,
      );
      expect(
        policy.checked.where(
          (capability) => capability == BilRuntimeCapability.microphone,
        ),
        hasLength(2),
      );

      final watchAccess = find.text('أذونات الصحة والساعة');
      await tester.ensureVisible(watchAccess);
      await tester.tap(watchAccess);
      await tester.pumpAndSettle();
      expect(healthOpens, 1);
      expect(policy.requests, 0);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'Android shows denied and unknown without inventing a speech permission',
    (tester) async {
      final policy = _PermissionPolicy({
        BilRuntimeCapability.camera: BilRuntimePermissionState.denied,
        BilRuntimeCapability.notifications: BilRuntimePermissionState.granted,
      });
      await _show(tester, policy, onHealth: () {});

      expect(
        _rowText(BilRuntimeCapability.camera, 'غير مسموح حاليًا'),
        findsOneWidget,
      );
      expect(
        _rowText(BilRuntimeCapability.microphone, 'تعذّر قراءة حالة الإذن'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('device-permission-speechRecognition')),
        findsNothing,
      );
      expect(
        _rowText(BilRuntimeCapability.notifications, 'مسموح'),
        findsOneWidget,
      );
      expect(policy.checked, [
        BilRuntimeCapability.camera,
        BilRuntimeCapability.microphone,
        BilRuntimeCapability.notifications,
      ]);
      expect(policy.requests, 0);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
