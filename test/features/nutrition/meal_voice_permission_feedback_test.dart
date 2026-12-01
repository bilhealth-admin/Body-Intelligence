import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/features/nutrition/services/bil_speech_to_text.dart';
import 'package:body_intelligence_log/features/nutrition/services/meal_voice_input_service.dart';
import 'package:body_intelligence_log/shared/widgets/bil_pearl_alert_dialog.dart';
import 'package:body_intelligence_log/core/units/measurement_units.dart';
import 'package:body_intelligence_log/features/weight/services/weight_voice_input_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';

final _ios = TargetPlatformVariant({TargetPlatform.iOS});
const _permissions = MethodChannel('flutter.baseflow.com/permissions/methods');

class _SpeechSpy extends SpeechToText {
  int initializes = 0;
  int disposals = 0;

  @override
  Future<bool> initialize({
    void Function(SpeechRecognitionError error)? onError,
  }) async {
    initializes++;
    return false;
  }

  // A new voice session cancels any previous listening window before initialize.
  // The platform speech channel is outside this permission-channel fixture.
  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {
    disposals++;
  }
}

class _PermissionFixture {
  _PermissionFixture(this.current);

  final Map<Permission, PermissionStatus> current;
  final pending = <Permission, Completer<PermissionStatus>>{};
  final requested = <Permission>[];
  final checked = <Permission>[];
  final speech = _SpeechSpy();
  final typed = <String?>[];
  int settings = 0;
  late final Future<Object?> capture;

  Future<void> open(
    WidgetTester tester, {
    String language = 'en',
    bool weight = false,
  }) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_permissions, (call) async {
      switch (call.method) {
        case 'checkPermissionStatus':
          final permission = Permission.values.firstWhere(
            (permission) => permission.value == call.arguments,
          );
          checked.add(permission);
          return current[permission]!.index;
        case 'requestPermissions':
          final value = (call.arguments as List<Object?>).single;
          final permission = Permission.values.firstWhere(
            (permission) => permission.value == value,
          );
          requested.add(permission);
          final result = await pending
              .putIfAbsent(permission, Completer<PermissionStatus>.new)
              .future;
          current[permission] = result;
          return {permission.value: result.index};
        case 'openAppSettings':
          settings++;
          return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_permissions, null));

    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(language),
        theme: ThemeData(splashFactory: InkRipple.splashFactory),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    capture = weight
        ? WeightVoiceInputService(
            speech,
          ).capture(context: context, fallbackSystem: MeasurementSystem.metric)
        : MealVoiceInputService(speech).capture(
            context: context,
            localeId: language,
            arabic: language == 'ar',
            onUnavailable: typed.add,
          );
    // Advance the route and permission result. The native prompt or
    // the voice dialog's preparing indicator can still be active here.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
  }

  void finishNativePrompt(Permission permission, PermissionStatus status) {
    pending[permission]!.complete(status);
  }

  void interruptNativePrompt(Permission permission) {
    pending[permission]!.completeError(
      PlatformException(code: 'ERROR_ALREADY_REQUESTING_PERMISSIONS'),
    );
  }

  Future<void> finish(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    expect(await capture, isNull);
    expect(speech.initializes, 0);
    expect(speech.disposals, 1);
  }
}

void main() {
  testWidgets(
    'restricted Speech is distinct and offers writing without Settings',
    (tester) async {
      final fixture = _PermissionFixture({
        Permission.microphone: PermissionStatus.granted,
        Permission.speech: PermissionStatus.restricted,
      });
      await fixture.open(tester, language: 'ar');

      expect(find.text('التعرّف على الكلام'), findsOneWidget);
      expect(find.text('مقيّد من النظام'), findsOneWidget);
      expect(find.text('فتح إعدادات النظام'), findsNothing);
      expect(fixture.requested, isEmpty);
      await fixture.finish(tester, 'اكتب وجبتك');
      expect(fixture.typed, [null]);
      expect(fixture.settings, 0);
    },
    variant: _ios,
  );

  testWidgets(
    'first microphone refusal offers Settings and typing on explicit choice',
    (tester) async {
      final fixture = _PermissionFixture({
        Permission.microphone: PermissionStatus.denied,
      });
      await fixture.open(tester);
      expect(fixture.requested, [Permission.microphone]);
      expect(find.byType(BilPearlAlertDialog), findsNothing);

      fixture.finishNativePrompt(
        Permission.microphone,
        PermissionStatus.permanentlyDenied,
      );
      await tester.pumpAndSettle();
      expect(find.text('Microphone'), findsOneWidget);
      expect(find.textContaining('Microphone access is off'), findsOneWidget);
      expect(fixture.checked, [Permission.microphone]);
      expect(find.text('Open system settings'), findsOneWidget);
      await fixture.finish(tester, 'Type a meal');
      expect(fixture.typed, [null]);
      expect(fixture.settings, 0);
    },
    variant: _ios,
  );

  testWidgets(
    'iOS permission bridge error offers typing without starting capture',
    (tester) async {
      final fixture = _PermissionFixture({
        Permission.microphone: PermissionStatus.denied,
      });
      await fixture.open(tester);
      expect(fixture.requested, [Permission.microphone]);

      fixture.interruptNativePrompt(Permission.microphone);
      await tester.pumpAndSettle();
      expect(find.text('Voice input unavailable'), findsOneWidget);
      expect(
        find.text('Could not start audio capture. Try again or type the meal.'),
        findsOneWidget,
      );
      expect(find.text('Open system settings'), findsNothing);
      expect(fixture.typed, isEmpty);

      await fixture.finish(tester, 'Type a meal');
      expect(fixture.typed, [null]);
      expect(fixture.checked, [Permission.microphone]);
      expect(fixture.settings, 0);
      expect(tester.takeException(), isNull);
    },
    variant: _ios,
  );

  testWidgets('native iOS flow asks for Speech only after microphone grant', (
    tester,
  ) async {
    final fixture = _PermissionFixture({
      Permission.microphone: PermissionStatus.denied,
      Permission.speech: PermissionStatus.denied,
    });
    await fixture.open(tester);
    expect(fixture.requested, [Permission.microphone]);

    fixture.finishNativePrompt(Permission.microphone, PermissionStatus.granted);
    await tester.pumpAndSettle();
    expect(fixture.requested, [Permission.microphone, Permission.speech]);
    expect(find.byType(BilPearlAlertDialog), findsNothing);
    fixture.finishNativePrompt(Permission.speech, PermissionStatus.denied);
    await tester.pumpAndSettle();
    expect(find.text('Speech recognition'), findsOneWidget);
    expect(
      find.textContaining('Speech recognition access is off'),
      findsOneWidget,
    );
    expect(find.text('Open system settings'), findsOneWidget);

    await fixture.finish(tester, 'Cancel');
    expect(fixture.typed, isEmpty);
    expect(fixture.settings, 0);
  }, variant: _ios);

  testWidgets('a microphone already off offers Settings only on user choice', (
    tester,
  ) async {
    final fixture = _PermissionFixture({
      Permission.microphone: PermissionStatus.permanentlyDenied,
    });
    await fixture.open(tester);

    expect(find.text('Microphone'), findsOneWidget);
    expect(find.textContaining('Microphone access is off'), findsOneWidget);
    expect(find.text('Type a meal'), findsOneWidget);
    expect(fixture.requested, isEmpty);
    expect(fixture.settings, 0);
    await fixture.finish(tester, 'Open system settings');
    expect(fixture.settings, 1);
    expect(fixture.typed, isEmpty);
  }, variant: _ios);

  testWidgets(
    'weight microphone refusal allows reviewed Arabic typing without Speech or Settings',
    (tester) async {
      final fixture = _PermissionFixture({
        Permission.microphone: PermissionStatus.denied,
      });
      await fixture.open(tester, weight: true, language: 'ar');
      fixture.finishNativePrompt(
        Permission.microphone,
        PermissionStatus.denied,
      );
      await tester.pumpAndSettle();
      expect(fixture.checked, [Permission.microphone]);
      expect(fixture.requested, [Permission.microphone]);
      expect(find.textContaining('إذن الميكروفون متوقف'), findsOneWidget);
      expect(find.text('فتح إعدادات النظام'), findsOneWidget);
      expect(find.text('Open system settings'), findsNothing);
      expect(fixture.settings, 0);
      await tester.tap(find.text('أدخل الوزن'));
      await tester.pumpAndSettle();
      final apply = find.widgetWithText(FilledButton, 'تطبيق');
      expect(tester.widget<FilledButton>(apply).onPressed, isNull);
      await tester.enterText(
        find.byKey(const Key('typed-weight-review-field')),
        '٨٣٫٥',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(apply);
      await tester.tap(apply);
      await tester.pumpAndSettle();
      final result = await fixture.capture as SpokenWeightCandidate;
      expect(result.kilograms, 83.5);
      expect(fixture.speech.initializes, 0);
      expect(fixture.speech.disposals, 1);
      expect(fixture.settings, 0);
    },
    variant: _ios,
  );

  testWidgets('weight speech denial opens Settings only on explicit choice', (
    tester,
  ) async {
    final fixture = _PermissionFixture({
      Permission.microphone: PermissionStatus.granted,
      Permission.speech: PermissionStatus.permanentlyDenied,
    });
    await fixture.open(tester, weight: true);
    expect(fixture.checked, [Permission.microphone, Permission.speech]);
    expect(fixture.requested, isEmpty);
    expect(fixture.settings, 0);
    expect(
      find.textContaining('Speech recognition access is off'),
      findsOneWidget,
    );
    await fixture.finish(tester, 'Open system settings');
    expect(fixture.settings, 1);
  }, variant: _ios);

  testWidgets(
    'unavailable recognizer leaves weight editable before explicit Apply',
    (tester) async {
      final fixture = _PermissionFixture({
        Permission.microphone: PermissionStatus.granted,
        Permission.speech: PermissionStatus.granted,
      });
      await fixture.open(tester, weight: true);
      expect(fixture.speech.initializes, 1);
      expect(find.textContaining('Enter weight'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('spoken-weight-review-field')),
        '72.5',
      );
      await tester.pumpAndSettle();
      final apply = find.byKey(const Key('use-spoken-weight'));
      await tester.ensureVisible(apply);
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect((await fixture.capture as SpokenWeightCandidate).kilograms, 72.5);
      expect(fixture.settings, 0);
    },
    variant: _ios,
  );
}
