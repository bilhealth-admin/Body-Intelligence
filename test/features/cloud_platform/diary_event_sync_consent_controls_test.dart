import 'dart:async';

import 'package:body_intelligence_log/app/localization/app_localizations.dart';
import 'package:body_intelligence_log/app/localization/runtime_copy_diary_event_sync.dart';
import 'package:body_intelligence_log/features/cloud_platform/presentation/diary_event_sync_consent_controls.dart';
import 'package:body_intelligence_log/features/cloud_platform/providers/diary_event_sync_provider.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_codec.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_engine.dart';
import 'package:body_intelligence_log/features/cloud_platform/services/diary_event_sync_runtime.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';

const _water = DiaryEventSyncScope.waterEvidence;
const _exercise = DiaryEventSyncScope.exerciseHistory;
const _section = PageStorageKey('diary-event-sync-consent-section');
const _waterTile = Key('diary-event-consent-water_evidence');
const _exerciseTile = Key('diary-event-consent-exercise_history');
const _confirm = Key('diary-event-consent-confirm');
const _cancel = Key('diary-event-consent-cancel');
const _sync = Key('diary-event-exercise-sync');
final _runtime = StateProvider<DiaryEventSyncRuntime?>((_) => null);

void main() {
  test('every supported locale resolves each diary consent phrase', () {
    final base = {
      for (final key in DiaryEventSyncText.values)
        key: DiaryEventSyncCopy.text(const Locale('en'), key),
    };
    expect(AppLocalizations.supportedLocales, hasLength(25));
    for (final locale in AppLocalizations.supportedLocales) {
      for (final key in DiaryEventSyncText.values) {
        final value = DiaryEventSyncCopy.text(locale, key);
        expect(
          value.trim(),
          isNotEmpty,
          reason: '${locale.toLanguageTag()} $key',
        );
        if (locale.languageCode != 'en') {
          expect(
            value,
            isNot(base[key]),
            reason: '${locale.toLanguageTag()} $key',
          );
        }
      }
    }
    expect(
      DiaryEventSyncCopy.text(
        const Locale('pt', 'BR'),
        DiaryEventSyncText.water,
      ),
      isNot(
        DiaryEventSyncCopy.text(
          const Locale('pt', 'PT'),
          DiaryEventSyncText.water,
        ),
      ),
    );
  });

  testWidgets('no runtime or unverified scopes leave existing Settings intact', (
    tester,
  ) async {
    final container = await _mount(tester, null);
    expect(find.byKey(_section), findsNothing);
    expect(find.text('Existing Progress backup'), findsOneWidget);

    final adapter = _ConsentAdapter();
    container.read(_runtime.notifier).state = adapter;
    await tester.pumpAndSettle();
    expect(find.byKey(_section), findsNothing);
    adapter.statuses[_exercise] = (granted: false, revision: 7, canGrant: true);

    // A new authenticated visit rechecks the capabilities and can expose one scope.
    container.read(_runtime.notifier).state = null;
    await tester.pumpAndSettle();
    container.read(_runtime.notifier).state = adapter;
    await tester.pumpAndSettle();
    await _expand(tester);
    expect(find.byKey(_waterTile), findsNothing);
    expect(find.byKey(_exerciseTile), findsOneWidget);
    expect(adapter.writes, isEmpty);
  });

  testWidgets('independent consent waits for revision-confirmed server state', (
    tester,
  ) async {
    final adapter = _ConsentAdapter()
      ..statuses.addAll({
        _water: (granted: false, revision: 2, canGrant: false),
        _exercise: (granted: false, revision: 7, canGrant: true),
      });
    await _mount(tester, adapter);
    await _expand(tester);
    expect(_switch(tester, _waterTile).onChanged, isNull);
    expect(find.text('Enable Progress backup first.'), findsOneWidget);
    expect(_switch(tester, _exerciseTile).value, isFalse);

    await _tap(tester, _exerciseTile);
    await _tap(tester, _cancel);
    expect(adapter.writes, isEmpty);
    expect(_switch(tester, _exerciseTile).value, isFalse);

    final pending = Completer<DiaryEventSyncStatus>();
    adapter.pending = pending;
    await _tap(tester, _exerciseTile);
    await _tap(tester, _confirm);
    expect(adapter.writes, [(_exercise, true, 7)]);
    expect(_switch(tester, _exerciseTile).value, isFalse);
    expect(_switch(tester, _exerciseTile).onChanged, isNull);
    pending.complete((granted: true, revision: 8, canGrant: true));
    await tester.pumpAndSettle();
    expect(_switch(tester, _exerciseTile).value, isTrue);
    expect(_switch(tester, _waterTile).value, isFalse);
    expect(adapter.syncedScopes, isEmpty);
  });

  testWidgets('revocation is explicit and leaves the other scope on', (
    tester,
  ) async {
    final adapter = _ConsentAdapter()
      ..statuses.addAll({
        _water: (granted: true, revision: 6, canGrant: false),
        _exercise: (granted: true, revision: 2, canGrant: true),
      });
    await _mount(tester, adapter, locale: const Locale('ar'), scale: 1.6);
    await _expand(tester);
    await _tap(tester, _waterTile);
    expect(
      find.text(
        DiaryEventSyncCopy.text(
          const Locale('ar'),
          DiaryEventSyncText.revokeDetails,
        ),
      ),
      findsOneWidget,
    );
    await _tap(tester, _confirm);
    expect(adapter.writes, [(_water, false, 6)]);
    expect(_switch(tester, _waterTile).value, isFalse);
    expect(_switch(tester, _exerciseTile).value, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'only exercise has its own sync and incomplete results stay visible',
    (tester) async {
      final adapter = _ConsentAdapter()
        ..statuses.addAll({
          _water: (granted: true, revision: 2, canGrant: true),
          _exercise: (granted: true, revision: 7, canGrant: true),
        });
      await _mount(tester, adapter);
      await _expand(tester);
      await _tap(tester, _sync);
      expect(adapter.syncedScopes, [_exercise]);
      expect(find.text('Could not confirm sync. Try again.'), findsOneWidget);
      expect(find.text('Diary sync complete.'), findsNothing);

      adapter.caughtUp = true;
      await _tap(tester, _sync);
      expect(adapter.syncedScopes, [_exercise, _exercise]);
      expect(find.text('Diary sync complete.'), findsOneWidget);
    },
  );

  testWidgets('discarded runtime cannot receive a confirmation', (
    tester,
  ) async {
    final first = _ConsentAdapter()
      ..statuses[_exercise] = (granted: false, revision: 3, canGrant: true);
    final second = _ConsentAdapter()
      ..statuses[_exercise] = (granted: false, revision: 9, canGrant: true);
    final container = await _mount(tester, first);
    await _expand(tester);
    await _tap(tester, _exerciseTile);
    expect(find.byKey(_confirm), findsOneWidget);
    container.read(_runtime.notifier).state = second;
    await tester.pumpAndSettle();
    await _tap(tester, _confirm);
    expect(first.writes, isEmpty);
    expect(second.writes, isEmpty);
  });

  testWidgets('failed changes retain only the confirmed state', (tester) async {
    final adapter = _ConsentAdapter()
      ..statuses[_exercise] = (granted: false, revision: 3, canGrant: true)
      ..rejectChanges = true;
    await _mount(tester, adapter);
    await _expand(tester);
    await _tap(tester, _exerciseTile);
    await _tap(tester, _confirm);
    expect(adapter.writes, [(_exercise, true, 3)]);
    expect(_switch(tester, _exerciseTile).value, isFalse);
    expect(
      find.text('Could not confirm the change. Try again.'),
      findsOneWidget,
    );
    expect(find.text('fixture private exception'), findsNothing);
  });
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  DiaryEventSyncRuntime? adapter, {
  Locale locale = const Locale('en'),
  double scale = 1,
}) async {
  final container = ProviderContainer(
    overrides: [
      _runtime.overrideWith((_) => adapter),
      diaryEventSyncRuntimeProvider.overrideWith((ref) => ref.watch(_runtime)),
    ],
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(
            children: const [
              ListTile(title: Text('Existing Progress backup')),
              DiaryEventSyncConsentControls(),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _expand(WidgetTester tester) => _tap(tester, _section);

Future<void> _tap(WidgetTester tester, Key key) async {
  final target = find.byKey(key);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

SwitchListTile _switch(WidgetTester tester, Key key) =>
    tester.widget<SwitchListTile>(find.byKey(key));

final class _ConsentAdapter implements DiaryEventSyncRuntime {
  final statuses = <DiaryEventSyncScope, DiaryEventSyncStatus>{};
  final writes = <(DiaryEventSyncScope, bool, int)>[];
  final syncedScopes = <DiaryEventSyncScope>[];
  Completer<DiaryEventSyncStatus>? pending;
  bool caughtUp = false;
  bool rejectChanges = false;

  @override
  Future<DiaryEventSyncStatus?> readStatus(DiaryEventSyncScope scope) async =>
      statuses[scope];

  @override
  Future<DiaryEventSyncStatus> setConsent(
    DiaryEventSyncScope scope, {
    required bool granted,
    required int expectedRevision,
  }) async {
    writes.add((scope, granted, expectedRevision));
    if (rejectChanges) throw StateError('fixture private exception');
    final next =
        await (pending?.future ??
            Future.value((
              granted: granted,
              revision: expectedRevision + 1,
              canGrant: statuses[scope]!.canGrant,
            )));
    return statuses[scope] = next;
  }

  @override
  Future<DiaryEventSyncResult?> syncScope(DiaryEventSyncScope scope) async {
    syncedScopes.add(scope);
    return (
      consented: true,
      caughtUp: caughtUp,
      pages: 1,
      uploaded: 0,
      downloaded: 0,
    );
  }
}
