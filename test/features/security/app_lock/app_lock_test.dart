import 'dart:async';

import 'package:body_intelligence_log/app/localization/bil_locale_policy.dart';
import 'package:body_intelligence_log/features/profile/providers/profile_auth_identity_provider.dart';
import 'package:body_intelligence_log/features/security/app_lock/app_lock_controller.dart';
import 'package:body_intelligence_log/features/security/app_lock/app_lock_copy.dart';
import 'package:body_intelligence_log/features/security/app_lock/app_lock_scope.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _prompt = AppLockPrompt(
  title: 'Unlock BIL',
  reason: 'Open this app',
  credentialLabel: 'Use device passcode',
);

class _Platform implements AppLockPlatform {
  @override
  bool supported = true;
  bool enrolled = true;
  bool separateActivity = false;
  bool provesCredentialActivity = false;
  final authCalls = <AppLockPrompt>[];
  final recents = <bool>[];
  Future<bool> Function() result = () async => true;

  @override
  Future<bool> available() async => enrolled;

  @override
  Future<bool> credentialUsesSeparateActivity() async => separateActivity;

  @override
  Future<AppLockProof> authenticate(AppLockPrompt prompt) async {
    authCalls.add(prompt);
    final approved = await result();
    return (
      approved: approved,
      separateCredentialActivity: approved && provesCredentialActivity,
    );
  }

  @override
  Future<void> setRecentsPrivacy(bool enabled) async => recents.add(enabled);
}

class _Store implements AppLockStore {
  _Store({this.readError = false});

  AppLockPreferences saved = const (enabled: true, hideRecents: true);
  bool readError;
  int writes = 0;

  @override
  Future<AppLockPreferences> read() async {
    if (readError) throw StateError('store temporarily inaccessible');
    return saved;
  }

  @override
  Future<void> write(AppLockPreferences preferences) async {
    writes++;
    saved = preferences;
  }
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _Platform phone;
  late _Store store;
  late AppLockController lock;

  setUp(() {
    phone = _Platform();
    store = _Store();
    lock = AppLockController(phone, store);
    lock.setOwner(known: true, owner: 'owner-a');
  });

  tearDown(() => lock.dispose());

  test(
    'stored opt-in never opens during cold hydration or after cancellation',
    () async {
      expect(lock.blocksContent, isTrue);
      await _settle();
      expect(lock.blocksContent, isTrue);
      phone.result = () async => false;
      await lock.unlock(_prompt);
      expect(lock.blocksContent, isTrue);
      expect(lock.notice, AppLockNotice.denied);
      expect(store.writes, 0);
      phone.result = () async => true;
      await lock.unlock(_prompt);
      expect(lock.blocksContent, isFalse);
      expect(phone.authCalls, [_prompt, _prompt]);
    },
  );

  test('the OS prompt inactive state preserves an ordinary visit, a true '
      'background immediately requires a fresh proof', () async {
    await _settle();
    await lock.unlock(_prompt);
    lock.lifecycle(AppLifecycleState.inactive);
    lock.lifecycle(AppLifecycleState.resumed);
    expect(lock.blocksContent, isFalse);
    lock.lifecycle(AppLifecycleState.hidden);
    expect(lock.blocksContent, isTrue);
    lock.lifecycle(AppLifecycleState.paused);
    lock.lifecycle(AppLifecycleState.resumed);
    expect(lock.blocksContent, isTrue);
    phone.enrolled = false;
    await lock.unlock(_prompt);
    expect(lock.notice, AppLockNotice.unavailable);
    expect(phone.authCalls, [_prompt]);
    phone.enrolled = true;
    await lock.unlock(_prompt);
    expect(lock.blocksContent, isFalse);
  });

  test(
    'a first opted-in setting and disable both require genuine OS success',
    () async {
      store.saved = defaultAppLockPreferences;
      final fresh = AppLockController(phone, store);
      addTearDown(fresh.dispose);
      fresh.setOwner(known: true);
      await _settle();
      expect(fresh.blocksContent, isFalse);
      phone.result = () async => false;
      await fresh.setEnabled(true, _prompt);
      expect(store.saved.enabled, isFalse);
      expect(store.writes, 0);
      phone.result = () async => true;
      await fresh.setEnabled(true, _prompt);
      expect(store.saved.enabled, isTrue);
      phone.result = () async => false;
      await fresh.setEnabled(false, _prompt);
      expect(store.saved.enabled, isTrue);
      phone.result = () async => true;
      await fresh.setEnabled(false, _prompt);
      expect(store.saved.enabled, isFalse);
      expect(store.writes, 2);
    },
  );

  test(
    'screen-preview preference is independent of enabling app lock',
    () async {
      await _settle();
      await lock.unlock(_prompt);
      await lock.setHideRecents(false);
      expect(store.saved, (enabled: true, hideRecents: false));
      expect(phone.recents, [true, false]);
      expect(phone.authCalls, [_prompt]);
      lock.lifecycle(AppLifecycleState.paused);
      lock.lifecycle(AppLifecycleState.resumed);
      expect(lock.blocksContent, isTrue);
    },
  );

  test(
    'account change invalidates an old OS reply, including A-to-B-to-A',
    () async {
      await _settle();
      final reply = Completer<bool>();
      phone.result = () => reply.future;
      final operation = lock.unlock(_prompt);
      await _settle();
      lock.setOwner(known: true, owner: 'owner-b');
      lock.setOwner(known: true, owner: 'owner-a');
      reply.complete(true);
      await operation;
      expect(lock.blocksContent, isTrue);
      phone.result = () async => true;
      await lock.unlock(_prompt);
      expect(lock.blocksContent, isFalse);
    },
  );

  test(
    'validated older Android credential Activity waits for its own resume',
    () async {
      await _settle();
      phone.separateActivity = true;
      phone.provesCredentialActivity = true;
      final reply = Completer<bool>();
      phone.result = () => reply.future;
      final operation = lock.unlock(_prompt);
      await _settle();
      lock.lifecycle(AppLifecycleState.hidden);
      lock.lifecycle(AppLifecycleState.paused);
      reply.complete(true);
      await _settle();
      expect(lock.blocksContent, isTrue);
      lock.lifecycle(AppLifecycleState.resumed);
      await operation;
      expect(lock.blocksContent, isFalse);
    },
  );

  test('ordinary auth loses authority on real background', () async {
    await _settle();
    final reply = Completer<bool>();
    phone.result = () => reply.future;
    final operation = lock.unlock(_prompt);
    await _settle();
    lock.lifecycle(AppLifecycleState.paused);
    lock.lifecycle(AppLifecycleState.resumed);
    reply.complete(true);
    await operation;
    expect(lock.blocksContent, isTrue);
  });

  test(
    'legacy Android biometric approval cannot inherit the PIN round trip',
    () async {
      await _settle();
      phone.separateActivity = true;
      final reply = Completer<bool>();
      phone.result = () => reply.future;
      final destinations = <String>[];
      lock.openExternalContent(() => destinations.add('private invoice'));
      final operation = lock.unlock(_prompt);
      await _settle();
      lock.lifecycle(AppLifecycleState.paused);
      lock.lifecycle(AppLifecycleState.resumed);
      reply.complete(true);
      await operation;
      await _settle();
      expect(lock.blocksContent, isTrue);
      expect(destinations, isEmpty);

      // An ordinary biometric entered on the current visit remains valid.
      phone.result = () async => true;
      await lock.unlock(_prompt);
      await _settle();
      expect(lock.blocksContent, isFalse);
      expect(destinations, ['private invoice']);
    },
  );

  test(
    'a second true pause invalidates a credential Activity response',
    () async {
      await _settle();
      phone.separateActivity = true;
      phone.provesCredentialActivity = true;
      final reply = Completer<bool>();
      phone.result = () => reply.future;
      final operation = lock.unlock(_prompt);
      await _settle();
      lock.lifecycle(AppLifecycleState.paused);
      lock.lifecycle(AppLifecycleState.resumed);
      lock.lifecycle(AppLifecycleState.paused);
      lock.lifecycle(AppLifecycleState.resumed);
      reply.complete(true);
      await operation;
      expect(lock.blocksContent, isTrue);
    },
  );

  test(
    'only an approved Android method-channel proof identifies a PIN activity',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('bil/app_lock');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(channel, null);
      });
      Object? reply = true;
      messenger.setMockMethodCallHandler(channel, (call) async => reply);
      final platform = MethodChannelAppLock();
      expect(await platform.authenticate(_prompt), (
        approved: true,
        separateCredentialActivity: false,
      ));
      reply = {'approved': false, 'separateCredentialActivity': true};
      expect(await platform.authenticate(_prompt), (
        approved: false,
        separateCredentialActivity: false,
      ));
      reply = {'approved': true, 'separateCredentialActivity': true};
      expect(await platform.authenticate(_prompt), (
        approved: true,
        separateCredentialActivity: true,
      ));
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(await platform.authenticate(_prompt), (
        approved: false,
        separateCredentialActivity: false,
      ));
    },
  );

  test('cold intents wait, canceled attempts do not run them, and an account '
      'change drops the old pending route', () async {
    await _settle();
    final destinations = <String>[];
    lock.openExternalContent(() => destinations.add('older'));
    lock.openExternalContent(() => destinations.add('owner-a'));
    phone.result = () async => false;
    await lock.unlock(_prompt);
    expect(destinations, isEmpty);
    lock.setOwner(known: true, owner: 'owner-b');
    lock.openExternalContent(() => destinations.add('owner-b'));
    phone.result = () async => true;
    await lock.unlock(_prompt);
    await _settle();
    expect(destinations, ['owner-b']);
    await lock.unlock(_prompt);
    expect(destinations, ['owner-b']);
  });

  test(
    'local store error is opaque and recoverable without clearing data',
    () async {
      final unavailable = _Store(readError: true);
      final other = AppLockController(phone, unavailable);
      addTearDown(other.dispose);
      other.setOwner(known: true);
      await _settle();
      expect(other.configurationError, isTrue);
      expect(other.blocksContent, isTrue);
      unavailable.readError = false;
      await other.unlock(_prompt);
      expect(other.configurationError, isFalse);
      expect(other.blocksContent, isTrue);
      expect(unavailable.writes, 0);
      await other.unlock(_prompt);
      expect(other.blocksContent, isFalse);
    },
  );

  test('every supported BIL locale has complete translated app-lock copy', () {
    final english = AppLockCopy.forLocale(const Locale('en'));
    expect(BilLocalePolicy.productionTags, hasLength(25));
    for (final tag in BilLocalePolicy.productionTags) {
      final localized = AppLockCopy.forLocale(
        BilLocalePolicy.localeFromTag(tag),
      );
      for (final key in AppLockText.values) {
        expect(localized.text(key), isNotEmpty, reason: '$tag ${key.name}');
        if (tag != 'en' && key != AppLockText.help) {
          expect(
            localized.text(key),
            isNot(english.text(key)),
            reason: '$tag ${key.name}',
          );
        }
      }
      if (tag != 'en') {
        expect(localized.androidRecentsNote, isNot(english.androidRecentsNote));
      }
    }
  });

  testWidgets('lock hides the complete navigator and semantics, help is safe, '
      'and a deferred push preserves the original route', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    var opened = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLockControllerProvider.overrideWithValue(lock),
          profileAuthIdentityProvider.overrideWith(
            (_) => Stream.value(
              const ProfileAuthIdentity(ownerId: 'owner-a', email: null),
            ),
          ),
        ],
        child: MaterialApp(
          home: AppLockScope(
            child: Navigator(
              key: navigator,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) =>
                    const Scaffold(body: Text('Private diary draft')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Private diary draft'), findsNothing);
    final semantics = tester.ensureSemantics();
    try {
      await tester.pump();
      expect(find.bySemanticsLabel('Private diary draft'), findsNothing);
    } finally {
      semantics.dispose();
    }
    final help = find.byKey(const Key('app-lock-help'));
    await tester.tap(help);
    await tester.pumpAndSettle();
    expect(find.text('support@bilhealth.com'), findsOneWidget);
    expect(find.text('Private diary draft'), findsNothing);
    lock.openExternalContent(() {
      opened++;
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Private linked item')),
        ),
      );
    });
    expect(opened, 0);
    await tester.tap(find.byKey(const Key('app-lock-unlock')));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.text('Private linked item'), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Private diary draft'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
