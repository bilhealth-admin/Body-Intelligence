import 'dart:async';

import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/cloud_platform_ports.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_day_policy_backup.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/daily_log/domain/diary_day_policy.dart';
import 'package:body_intelligence_log/features/daily_log/providers/diary_day_policy_provider.dart';
import 'package:body_intelligence_log/features/profile/providers/user_profile_provider.dart';
import 'package:body_intelligence_log/features/settings/diary_day_settings_page.dart';
import 'package:body_intelligence_log/features/settings/diary_day_backup_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

const _calendar = Key('diary-day-mode-calendar');
const _custom = Key('diary-day-mode-custom');
const _wake = Key('diary-day-mode-recorded-wake');
const _time = Key('diary-day-time');
const _zone = Key('diary-day-zone');
const _search = Key('diary-day-zone-search');
const _save = Key('diary-day-save');
const _reload = Key('diary-day-reload');
const _backupCheck = Key('diary-backup-check');
const _backupRestore = Key('diary-backup-restore');
const _backupConsent = Key('diary-backup-consent');

final _locations = tz.LocationDatabase()
  ..add(tz.UTC)
  ..add(
    tz.Location('Asia/Amman', [], [], [
      const tz.TimeZone(Duration(hours: 3), isDst: false, abbreviation: '+03'),
    ]),
  );

void main() {
  testWidgets(
    'backup is explicit, restore is reviewed, revoke keeps local settings',
    (tester) async {
      final prefs = _Preferences();
      final cloud = _DiaryBackupFixture();
      final container = _scope(prefs, backup: cloud.open);
      addTearDown(container.dispose);
      await tester.pumpWidget(_editor(container));
      await tester.pumpAndSettle();
      expect(cloud.calls, isEmpty);
      expect(prefs.writes, 0);

      await tester.ensureVisible(find.byKey(_backupCheck));
      await tester.tap(find.byKey(_backupCheck));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(_backupRestore));
      await tester.tap(find.byKey(_backupRestore));
      await _pumpBackupReview(tester);
      expect(find.textContaining('Asia/Amman'), findsOneWidget);
      expect(prefs.writes, 0);
      await tester.tap(find.text('Restore on this device'));
      await tester.pumpAndSettle();
      final restored = prefs.values[diaryDayPolicyPreferenceKey];
      expect(
        DiaryDayPolicy.decode(
          restored,
          locationForId: _locations.get,
        ).cutoffMinutes,
        270,
      );
      expect(prefs.writes, 1);

      final consent = find.byKey(_backupConsent).hitTestable();
      await tester.scrollUntilVisible(
        consent,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(consent);
      await _pumpBackupReview(tester);
      expect(cloud.granted, isTrue);
      await tester.tap(find.text('Remove backup'));
      await tester.pumpAndSettle();
      expect(cloud.granted, isFalse);
      expect(prefs.values[diaryDayPolicyPreferenceKey], restored);
      expect(prefs.writes, 1);
      expect(find.byKey(_backupRestore), findsNothing);
    },
  );

  testWidgets('backup review cannot overwrite a newer local policy', (
    tester,
  ) async {
    final prefs = _Preferences();
    final cloud = _DiaryBackupFixture();
    final container = _scope(prefs, backup: cloud.open);
    addTearDown(container.dispose);
    await tester.pumpWidget(_editor(container));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(_backupCheck));
    await tester.tap(find.byKey(_backupCheck));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(_backupRestore));
    await tester.tap(find.byKey(_backupRestore));
    await _pumpBackupReview(tester);
    final changed = const DiaryDayPolicy.calendar().encode();
    prefs.values[diaryDayPolicyPreferenceKey] = changed;
    await tester.tap(find.text('Restore on this device'));
    await tester.pumpAndSettle();
    expect(prefs.values[diaryDayPolicyPreferenceKey], changed);
    expect(prefs.writes, 0);
    expect(find.byKey(_reload), findsOneWidget);
  });

  test(
    'draft accepts midnight calendar and validates named zones and cutoffs',
    () {
      final calendar = const DiaryDaySettingsDraft.deviceCalendar().toPolicy();
      expect(calendar.usesDeviceCalendar, isTrue);
      final customized = const DiaryDaySettingsDraft.custom(
        zoneId: 'Asia/Amman',
        cutoffMinutes: 1439,
      ).toPolicy(locations: _locations);
      expect(customized.zoneId, 'Asia/Amman');
      expect(customized.cutoffMinutes, 1439);
      expect(
        DiaryDaySettingsDraft.fromPolicy(customized).matches(
          const DiaryDaySettingsDraft.custom(
            zoneId: 'Asia/Amman',
            cutoffMinutes: 1439,
          ),
        ),
        isTrue,
      );
      expect(
        () => const DiaryDaySettingsDraft.custom(
          cutoffMinutes: 0,
        ).toPolicy(locations: _locations),
        throwsFormatException,
      );
      expect(
        () => const DiaryDaySettingsDraft.custom(
          zoneId: 'Unknown/City',
          cutoffMinutes: 1,
        ).toPolicy(locations: _locations),
        throwsA(isA<tz.LocationNotFoundException>()),
      );
      expect(
        () => const DiaryDaySettingsDraft.custom(
          zoneId: 'Asia/Amman',
          cutoffMinutes: 1440,
        ).toPolicy(locations: _locations),
        throwsRangeError,
      );
    },
  );

  testWidgets('calendar stays local and untouched without a timezone lookup', (
    tester,
  ) async {
    final prefs = _Preferences();
    var zoneReads = 0;
    final container = _scope(
      prefs,
      zones: () async {
        zoneReads++;
        return _locations;
      },
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(_editor(container));
    await tester.pumpAndSettle();

    expect(find.text('Device calendar'), findsOneWidget);
    expect(find.textContaining('on this device'), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);
    expect(zoneReads, 0);
    expect(prefs.writes, 0);
    expect(prefs.values[diaryDayPolicyPreferenceKey], isNull);
  });

  testWidgets(
    'custom requires a zone and saves selected time, then can return to calendar',
    (tester) async {
      final prefs = _Preferences({'timezoneName': 'Unrecognized/DeviceZone'});
      final container = _scope(prefs);
      addTearDown(container.dispose);
      await tester.pumpWidget(_editor(container));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(_custom));
      await tester.pumpAndSettle();
      expect(_saveButton(tester).onPressed, isNull);
      await tester.tap(find.byKey(_zone));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_search), 'Amman');
      await tester.pump();
      await tester.tap(find.text('Asia/Amman'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(_time));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '4');
      await tester.enterText(fields.at(1), '30');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(prefs.writes, 0);

      await tester.tap(find.byKey(_save));
      await tester.pumpAndSettle();
      final custom = DiaryDayPolicy.decode(
        prefs.values[diaryDayPolicyPreferenceKey],
        locationForId: _locations.get,
      );
      expect(custom.zoneId, 'Asia/Amman');
      expect(custom.cutoffMinutes, 270);
      expect(prefs.values['timezoneName'], 'Unrecognized/DeviceZone');
      expect(prefs.writes, 1);

      await tester.tap(find.byKey(_calendar));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_save));
      await tester.pumpAndSettle();
      expect(
        DiaryDayPolicy.decode(
          prefs.values[diaryDayPolicyPreferenceKey],
        ).usesDeviceCalendar,
        isTrue,
      );
      expect(prefs.writes, 2);
    },
  );

  testWidgets('same-owner concurrent preference edits are not overwritten', (
    tester,
  ) async {
    final prefs = _Preferences({
      diaryDayPolicyPreferenceKey: _customValue(240),
    });
    final container = _scope(prefs);
    addTearDown(container.dispose);
    await tester.pumpWidget(_editor(container));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(_calendar));
    await tester.pumpAndSettle();
    prefs.values[diaryDayPolicyPreferenceKey] = _customValue(480);
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();

    expect(prefs.values[diaryDayPolicyPreferenceKey], _customValue(480));
    expect(prefs.writes, 0);
    expect(find.byKey(_reload), findsOneWidget);
    await tester.tap(find.byKey(_reload));
    await tester.pumpAndSettle();
    expect(find.text('Asia/Amman'), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);
  });

  testWidgets(
    'records the explicit wake mode with the chosen fallback on reopen',
    (tester) async {
      final prefs = _Preferences({
        diaryDayPolicyPreferenceKey: _customValue(270),
      });
      final container = _scope(prefs);
      addTearDown(container.dispose);
      await tester.pumpWidget(_editor(container));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_wake));
      await tester.pumpAndSettle();
      expect(find.text('Manual start time'), findsOneWidget);
      expect(prefs.writes, 0);
      await tester.ensureVisible(find.byKey(_save));
      await tester.tap(find.byKey(_save));
      await tester.pumpAndSettle();
      final policy = DiaryDayPolicy.decode(
        prefs.values[diaryDayPolicyPreferenceKey],
        locationForId: _locations.get,
      );
      expect(policy.followsRecordedWake, isTrue);
      expect(policy.cutoffMinutes, 270);
      expect(policy.zoneId, 'Asia/Amman');
      expect(prefs.writes, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_editor(container));
      await tester.pumpAndSettle();
      expect(find.text('Manual start time'), findsOneWidget);
      expect(_saveButton(tester).onPressed, isNull);
    },
  );

  testWidgets('A to B to A retires the original pending save', (tester) async {
    final prefs = _Preferences({
      diaryDayPolicyPreferenceKey: _customValue(240),
    });
    final hold = Completer<void>();
    prefs.pauseBeforeMutation = hold.future;
    final owners = StreamController<String?>.broadcast(sync: true);
    final container = _scope(prefs, owners: owners.stream);
    addTearDown(owners.close);
    addTearDown(container.dispose);
    await tester.pumpWidget(_editor(container));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(_calendar));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_save));
    await tester.pump();
    expect(prefs.entered.isCompleted, isTrue);

    owners.add('owner-b');
    owners.add('owner-a');
    await tester.pump();
    hold.complete();
    await tester.pumpAndSettle();
    expect(prefs.values[diaryDayPolicyPreferenceKey], _customValue(240));
    expect(prefs.writes, 0);
    expect(
      find.text('Account changed. Reopen Diary settings.'),
      findsOneWidget,
    );
  });
}

String _customValue(int cutoffMinutes) => DiaryDayPolicy.custom(
  zoneId: 'Asia/Amman',
  cutoffMinutes: cutoffMinutes,
  locationForId: _locations.get,
).encode();

FilledButton _saveButton(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byKey(_save));

Future<void> _pumpBackupReview(WidgetTester tester) async {
  // The operation stays busy, including its indicator, during modal review.
  // Advance the dialog's entrance instead of waiting for that indicator.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

ProviderContainer _scope(
  _Preferences preferences, {
  Future<tz.LocationDatabase> Function()? zones,
  Stream<String?>? owners,
  DiaryDayBackupClientFactory? backup,
}) => ProviderContainer(
  overrides: [
    preferencesRepositoryProvider.overrideWithValue(preferences),
    diaryDayTimeZonesProvider.overrideWith(
      (ref) => zones?.call() ?? Future.value(_locations),
    ),
    verifiedEntitlementOwnerSeedProvider.overrideWithValue('owner-a'),
    verifiedEntitlementOwnerProvider.overrideWith(
      (ref) => owners ?? Stream.value('owner-a'),
    ),
    mobileDiaryDayBackupFactoryProvider.overrideWithValue(backup),
  ],
);

final class _DiaryBackupFixture implements CloudPayloadCipher {
  static const owner = '25cc0000-0000-4000-8000-000000000001';
  static const epoch = '25cc0000-0000-4000-8000-000000000101';
  final calls = <String>[];
  var granted = true;

  Future<DiaryDayPolicyBackupClient> open(bool Function() isCurrent) async =>
      DiaryDayPolicyBackupClient(
        ownerId: owner,
        withOwner: _whileCurrent(isCurrent),
        resolveCipher: () async => this,
        locationForId: _locations.get,
        rpc: (name, params) async {
          calls.add(name);
          if (name == 'bil_record_diary_day_policy_consent_v1') {
            expect(params['p_granted'], isFalse);
            expect(params['p_expected_consent_revision'], 1);
            granted = false;
          } else {
            expect(name, 'bil_diary_day_policy_state_v1');
          }
          return {
            'protocol_version': 1,
            'scope': 'diary_day_policy',
            'consent_policy_version': '1',
            'granted': granted,
            'consent_revision': granted ? 1 : 2,
            'consent_epoch': granted ? epoch : null,
            'record_revision': granted ? 1 : 0,
            'payload': granted
                ? {
                    '_bil_cipher_v': 1,
                    'alg': 'A256GCM',
                    'nonce': 'ZZZZZZZZZZZZZZZZ',
                    'ciphertext': 'zzzzzzzzzzzzzzzzzzzzzzzz',
                  }
                : null,
          };
        },
      );

  DiaryDayPolicyBackupOwnerVisit _whileCurrent(bool Function() isCurrent) =>
      <T>(Future<T> Function() action) async {
        if (!isCurrent()) throw StateError('Owner visit ended');
        final result = await action();
        if (!isCurrent()) throw StateError('Owner visit ended');
        return result;
      };

  @override
  bool get isAvailable => true;

  @override
  Future<Map<String, Object?>> encrypt(Map<String, Object?> cleartext) =>
      throw StateError('Restore does not encrypt or write a backup');

  @override
  Future<Map<String, Object?>> decrypt(Map<String, Object?> ciphertext) async =>
      {
        'schema': 'bil.diary-day-policy.backup.v1',
        'owner_id': owner,
        'consent_epoch': epoch,
        'record_revision': 1,
        'policy': {
          'version': 1,
          'mode': 'customCutoff',
          'zoneId': 'Asia/Amman',
          'cutoffMinutes': 270,
        },
      };
}

Widget _editor(ProviderContainer container) => UncontrolledProviderScope(
  container: container,
  child: const MaterialApp(
    locale: Locale('en'),
    supportedLocales: [Locale('en'), Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: DiaryDaySettingsPage(),
  ),
);

final class _Preferences implements PreferencesRepository {
  _Preferences([Map<String, String> initial = const {}])
    : values = Map.of(initial);

  final Map<String, String> values;
  final entered = Completer<void>();
  Future<void>? pauseBeforeMutation;
  int writes = 0;

  @override
  Future<String?> get(String key) async => values[key];

  @override
  Future<bool> mutateIfUnchanged({
    required Map<String, String?> expected,
    Map<String, String> set = const {},
    Iterable<String> remove = const [],
    bool Function()? isCurrent,
  }) async {
    if (!entered.isCompleted) entered.complete();
    await pauseBeforeMutation;
    if (isCurrent?.call() == false) {
      throw StateError('preference_owner_changed');
    }
    for (final entry in expected.entries) {
      if (values[entry.key] != entry.value) return false;
    }
    values.addAll(set);
    writes++;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
