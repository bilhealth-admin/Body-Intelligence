import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/services/runtime_permission_policy.dart';
import 'package:body_intelligence_log/features/daily_log/presentation/food_camera_permission.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

const _launch = Key('test-start-camera');
const _feedback = Key('food-camera-permission-feedback');
const _settings = Key('food-camera-open-settings');
const _gallery = Key('food-camera-choose-gallery');

final class _CameraPolicy extends BilRuntimePermissionPolicy {
  _CameraPolicy(this.state, {this.nativeResult});

  BilRuntimePermissionState state;
  final Future<BilRuntimePermissionState>? nativeResult;
  int requests = 0;
  int settingsVisits = 0;

  @override
  Future<BilRuntimePermissionState> status(
    BilRuntimeCapability capability,
  ) async => state;

  @override
  Future<BilRuntimePermissionState> request(
    BilRuntimeCapability capability,
  ) async {
    expect(capability, BilRuntimeCapability.camera);
    requests++;
    state = await nativeResult!;
    return state;
  }

  @override
  Future<bool> openSettings() async {
    settingsVisits++;
    return true;
  }
}

Future<void> _showHost(
  WidgetTester tester,
  _CameraPolicy policy,
  ValueChanged<FoodCameraPermissionResult> onResult, {
  String? galleryLabel,
  bool Function()? isCurrent,
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(splashFactory: NoSplash.splashFactory),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            key: _launch,
            onPressed: () async => onResult(
              await requestFoodCameraPermission(
                context,
                policy: policy,
                isCurrent: isCurrent ?? () => true,
                galleryLabel: galleryLabel,
              ),
            ),
            child: const Text('Camera'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byKey(_feedback), findsNothing);
  expect(policy.requests, 0);
}

void main() {
  testWidgets('permission already granted retains the camera action', (
    tester,
  ) async {
    final policy = _CameraPolicy(BilRuntimePermissionState.granted);
    final results = <FoodCameraPermissionResult>[];
    await _showHost(tester, policy, results.add);
    await tester.tap(find.byKey(_launch));
    await tester.pumpAndSettle();
    expect(results, [FoodCameraPermissionResult.camera]);
    expect(find.byKey(_feedback), findsNothing);
    expect(policy.requests, 0);
  });

  testWidgets('native grant launches camera without app permission prompt', (
    tester,
  ) async {
    final reply = Completer<BilRuntimePermissionState>();
    final policy = _CameraPolicy(
      BilRuntimePermissionState.denied,
      nativeResult: reply.future,
    );
    final results = <FoodCameraPermissionResult>[];
    await _showHost(tester, policy, results.add);
    await tester.tap(find.byKey(_launch));
    await tester.pumpAndSettle();
    expect(find.byKey(_feedback), findsNothing);
    expect(policy.requests, 1);
    expect(results, isEmpty);
    reply.complete(BilRuntimePermissionState.granted);
    await tester.pumpAndSettle();
    expect(results, [FoodCameraPermissionResult.camera]);
    expect(find.byKey(_feedback), findsNothing);
  });

  testWidgets(
    'first refusal explains the search and manual entry alternatives',
    (tester) async {
      final policy = _CameraPolicy(
        BilRuntimePermissionState.denied,
        nativeResult: Future.value(BilRuntimePermissionState.denied),
      );
      final results = <FoodCameraPermissionResult>[];
      await _showHost(tester, policy, results.add);
      await tester.tap(find.byKey(_launch));
      await tester.pumpAndSettle();
      expect(find.byKey(_feedback), findsOneWidget);
      expect(find.textContaining('permission was not granted'), findsOneWidget);
      expect(
        find.textContaining('search for food or log it manually'),
        findsOneWidget,
      );
      expect(find.byKey(_settings), findsNothing);
      expect(find.byKey(_gallery), findsNothing);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(results, [FoodCameraPermissionResult.cancelled]);
      expect(find.byKey(_launch), findsOneWidget);
    },
  );

  testWidgets('first refusal reported as permanent still permits gallery', (
    tester,
  ) async {
    final policy = _CameraPolicy(
      BilRuntimePermissionState.denied,
      nativeResult: Future.value(BilRuntimePermissionState.permanentlyDenied),
    );
    final results = <FoodCameraPermissionResult>[];
    await _showHost(tester, policy, results.add, galleryLabel: 'Choose Photo');
    await tester.tap(find.byKey(_launch));
    await tester.pumpAndSettle();
    expect(find.byKey(_feedback), findsOneWidget);
    expect(find.byKey(_settings), findsNothing);
    expect(policy.requests, 1);
    await tester.tap(find.byKey(_gallery));
    await tester.pumpAndSettle();
    expect(results, [FoodCameraPermissionResult.gallery]);
    expect(policy.settingsVisits, 0);
    await tester.tap(find.byKey(_launch));
    await tester.pumpAndSettle();
    expect(policy.requests, 1);
    expect(policy.settingsVisits, 0);
    expect(find.byKey(_settings), findsOneWidget);
  });

  testWidgets('restricted Arabic experience names device restrictions', (
    tester,
  ) async {
    final policy = _CameraPolicy(BilRuntimePermissionState.restricted);
    final results = <FoodCameraPermissionResult>[];
    await _showHost(
      tester,
      policy,
      results.add,
      galleryLabel: 'اختر صورة',
      locale: const Locale('ar'),
    );
    await tester.tap(find.byKey(_launch));
    await tester.pumpAndSettle();
    expect(find.text('استخدام الكاميرا مقيّد'), findsOneWidget);
    expect(find.textContaining('تمنع قيود الجهاز'), findsOneWidget);
    expect(find.byKey(_settings), findsNothing);
    expect(policy.requests, 0);
    await tester.tap(find.byKey(_gallery));
    await tester.pumpAndSettle();
    expect(results, [FoodCameraPermissionResult.gallery]);
  });

  testWidgets('persisted denial opens Settings only on explicit choice', (
    tester,
  ) async {
    final policy = _CameraPolicy(BilRuntimePermissionState.permanentlyDenied);
    final results = <FoodCameraPermissionResult>[];
    await _showHost(tester, policy, results.add);
    await tester.tap(find.byKey(_launch));
    await tester.pumpAndSettle();
    expect(policy.settingsVisits, 0);
    expect(policy.requests, 0);
    await tester.tap(find.byKey(_settings));
    await tester.pumpAndSettle();
    expect(policy.settingsVisits, 1);
    expect(results, [FoodCameraPermissionResult.cancelled]);
  });

  testWidgets('stale owner or visit suppresses post-permission feedback', (
    tester,
  ) async {
    final reply = Completer<BilRuntimePermissionState>();
    final policy = _CameraPolicy(
      BilRuntimePermissionState.denied,
      nativeResult: reply.future,
    );
    final results = <FoodCameraPermissionResult>[];
    var current = true;
    await _showHost(tester, policy, results.add, isCurrent: () => current);
    await tester.tap(find.byKey(_launch));
    await tester.pumpAndSettle();
    expect(policy.requests, 1);
    current = false;
    reply.complete(BilRuntimePermissionState.denied);
    await tester.pumpAndSettle();
    expect(results, [FoodCameraPermissionResult.cancelled]);
    expect(find.byKey(_feedback), findsNothing);
  });
}
