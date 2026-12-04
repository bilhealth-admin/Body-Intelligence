import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:body_intelligence_log/data/database/app_database.dart';
import 'package:body_intelligence_log/data/database/database_provider.dart';
import 'package:body_intelligence_log/features/commerce/domain/commerce_plan.dart';
import 'package:body_intelligence_log/features/commerce/domain/subscription_state.dart';
import 'package:body_intelligence_log/features/commerce/providers/commerce_providers.dart';
import 'package:body_intelligence_log/features/meal_planner/presentation/meal_planner_page.dart';
import 'package:body_intelligence_log/features/specialist/specialist_plan_review.dart';
import 'package:body_intelligence_log/data/repositories/preferences_repository.dart';
import 'package:body_intelligence_log/features/specialist/specialist_proposal_draft_store.dart';
import 'package:body_intelligence_log/features/specialist/specialist_share_page.dart';
import 'package:body_intelligence_log/features/specialist/specialist_share_repository.dart';
import 'package:body_intelligence_log/features/specialist/specialist_share_settings_tile.dart';
import 'specialist_share_contract.dart' as fixtures;

class _ProposalGateway implements SpecialistShareGateway {
  final _owners = StreamController<String?>.broadcast(sync: true);
  final requested = <int>[];
  String? _owner = fixtures.owner;
  Completer<void>? holdNextPage;
  bool denyNextProposalRead = false;

  @override
  String? get ownerId => _owner;

  @override
  Stream<String?> get ownerChanges => _owners.stream;

  @override
  Future<Object?> invoke(
    String owner,
    String operation,
    RpcFields fields,
    bool Function() isCurrent,
  ) async {
    expect(owner, fixtures.owner);
    expect(isCurrent(), isTrue);
    if (operation == 'bil_specialist_grants_v1') {
      final now = DateTime.now().toUtc();
      return [
        {
          ...fixtures.grant(relationship: 'owner'),
          'invite_expires_at': now
              .add(const Duration(days: 1))
              .toIso8601String(),
          'access_expires_at': now
              .add(const Duration(days: 2))
              .toIso8601String(),
        },
      ];
    }
    expect(operation, 'bil_specialist_proposals_v1');
    final after = fields['p_after']! as int;
    requested.add(after);
    if (denyNextProposalRead) throw StateError('access revoked');
    if (after == 50) await holdNextPage?.future;
    if (after == 0) {
      return [for (var index = 1; index <= 50; index++) _proposal(index)];
    }
    expect(after, 50);
    return [_proposal(51), _proposal(52)];
  }

  RpcFields _proposal(int id) => {
    ...fixtures.proposalItem(id),
    'payload': {
      'title': 'Synthetic proposal $id',
      'actions': ['Review the next diary period.'],
    },
  };

  void signOut() {
    _owner = null;
    _owners.add(null);
  }

  Future<void> dispose() => _owners.close();
}

const _next = Key('specialist-proposals-next');
const _previous = Key('specialist-proposals-previous');

Future<void> _open(
  WidgetTester tester,
  _ProposalGateway gateway, {
  SpecialistDraftStoreLoader? loadDraftStore,
  SpecialistPlanDraftOpener? openPlanDraft,
  ProviderContainer? container,
}) async {
  final app = MaterialApp(
    theme: ThemeData(splashFactory: InkRipple.splashFactory),
    home: SpecialistSharePage(
      gateway: gateway,
      loadDraftStore: loadDraftStore,
      openPlanDraft: openPlanDraft,
      loadSnapshot: (_, _, _, _) async => throw StateError(
        'Viewing proposals must not request a local health snapshot',
      ),
    ),
  );
  await tester.pumpWidget(
    container == null
        ? app
        : UncontrolledProviderScope(container: container, child: app),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('View proposals'));
  await tester.pumpAndSettle();
  expect(gateway.requested, [0]);
}

Future<void> _tap(WidgetTester tester, Key key) async {
  final button = find.byKey(key);
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await tester.pump();
}

const _saveDraft = ValueKey('specialist-approve-proposal-1');
const _confirmDraft = Key('specialist-confirm-proposal-draft');

Future<void> _expandFirstProposal(WidgetTester tester) async {
  final item = find.descendant(
    of: find.byKey(const PageStorageKey<int>(1)),
    matching: find.text('Synthetic proposal 1'),
  );
  await tester.ensureVisible(item);
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('specialist settings entry respects the compile-time opt-in', (
    tester,
  ) async {
    const optedIn = bool.fromEnvironment('BIL_SPECIALIST_SHARING_V1');
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: SpecialistShareSettingsTile())),
      ),
    );
    expect(
      find.byKey(const Key('sharing-privacy-specialist-sharing')),
      optedIn ? findsOneWidget : findsNothing,
    );
  });

  testWidgets('proposal pages keep their server cursor on refresh', (
    tester,
  ) async {
    final gateway = _ProposalGateway();
    addTearDown(gateway.dispose);
    await _open(tester, gateway);
    await _tap(tester, _next);
    await tester.pumpAndSettle();
    expect(gateway.requested, [0, 50]);
    expect(find.text('Synthetic proposal 51'), findsOneWidget);
    expect(find.text('Synthetic proposal 1'), findsNothing);
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(gateway.requested, [0, 50, 50]);
    expect(find.text('Synthetic proposal 51'), findsOneWidget);

    await _tap(tester, _previous);
    await tester.pumpAndSettle();
    expect(gateway.requested, [0, 50, 50, 0]);
    expect(find.text('Synthetic proposal 1'), findsOneWidget);

    gateway.signOut();
    await tester.pumpAndSettle();
    expect(find.text('Private proposals'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'the owner explicitly approves one local draft without diary writes',
    (tester) async {
      await tester.runAsync(() async {
        final gateway = _ProposalGateway();
        final db = AppDatabase.forTesting(
          NativeDatabase.memory(),
          localOwnerId: fixtures.owner,
        );
        final local = PreferencesRepository(db);
        final store = SpecialistProposalDraftStore(local);
        addTearDown(gateway.dispose);
        addTearDown(db.close);
        Future<SpecialistProposalDraftStore> load(
          String owner,
          bool Function() current,
        ) async {
          expect(owner, fixtures.owner);
          expect(current(), isTrue);
          return store;
        }

        Future<List<SpecialistSavedProposalDraft>> drafts() =>
            store.load(fixtures.owner, () => true);
        await _open(tester, gateway, loadDraftStore: load);
        await _expandFirstProposal(tester);
        expect(await drafts(), isEmpty);

        await _tap(tester, _saveDraft);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(await drafts(), isEmpty);
        expect(gateway.requested, [0]);

        for (var attempt = 0; attempt < 2; attempt++) {
          await tester.pumpWidget(const SizedBox.shrink());
          gateway.requested.clear();
          await _open(tester, gateway, loadDraftStore: load);
          await _expandFirstProposal(tester);
          await _tap(tester, _saveDraft);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(_confirmDraft));
          await tester.pumpAndSettle();
          expect((await drafts()).single.content.lines, [
            'Review the next diary period.',
          ]);
          expect(gateway.requested, [0, 0]);
          await tester.pumpAndSettle();
        }
        expect(await db.select(db.meals).get(), isEmpty);
        expect(await db.select(db.dailyLogs).get(), isEmpty);

        await tester.pumpWidget(const SizedBox.shrink());
        gateway.requested.clear();
        await _open(tester, gateway, loadDraftStore: load);
        await tester.pumpAndSettle();
        expect(find.text('Saved proposal drafts'), findsOneWidget);
        gateway.signOut();
        await tester.pumpAndSettle();
        expect(find.text('Saved proposal drafts'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    },
  );

  testWidgets(
    'approved plan opens in the existing planner only on owner action',
    (tester) async {
      await tester.runAsync(() async {
        final gateway = _ProposalGateway();
        final db = AppDatabase.forTesting(
          NativeDatabase.memory(),
          localOwnerId: fixtures.owner,
        );
        final local = PreferencesRepository(db);
        final store = SpecialistProposalDraftStore(local);
        final access = SubscriptionState(
          plan: CommercePlan.premiumAiCoach,
          entitlements: const {},
          authority: EntitlementAuthority.verifiedServer,
          currentPeriodEndsAt: DateTime(2030),
          isPurchasable: false,
          canRestorePurchases: false,
        );
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            verifiedEntitlementOwnerIdProvider.overrideWithValue(
              fixtures.owner,
            ),
            verifiedEntitlementOwnerProvider.overrideWith(
              (ref) => Stream.value(fixtures.owner),
            ),
            verifiedSubscriptionAccessProvider.overrideWithValue(
              AsyncData(access),
            ),
            verifiedSubscriptionStateProvider.overrideWithValue(
              AsyncData(access),
            ),
          ],
        );
        addTearDown(gateway.dispose);
        addTearDown(db.close);
        addTearDown(container.dispose);

        const planKey = 'mealPlanner.week.v1';
        const openReview = ValueKey('specialist-review-plan-1');
        const referenceKey = Key('meal-planner-specialist-draft-reference');
        await _open(
          tester,
          gateway,
          container: container,
          loadDraftStore: (_, _) async => store,
          openPlanDraft: openSpecialistPlanReview,
        );
        await _expandFirstProposal(tester);
        expect(find.byKey(openReview), findsNothing);
        await _tap(tester, _saveDraft);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_confirmDraft));
        await tester.pumpAndSettle();

        expect(find.byType(MealPlannerPage), findsNothing);
        expect(await local.get(planKey), isNull);
        final record = (await store.load(fixtures.owner, () => true)).single;
        await tester.pumpAndSettle();
        final savedDraft = find.byKey(
          ValueKey((record.grantId, record.proposalId)),
        );
        await tester.scrollUntilVisible(savedDraft, -300);
        await tester.pumpAndSettle();
        await tester.tap(savedDraft);
        await tester.pumpAndSettle();
        await _tap(tester, openReview);
        await tester.pumpAndSettle();
        expect(find.byType(MealPlannerPage), findsOneWidget);
        expect(find.text('Synthetic proposal 1'), findsOneWidget);
        expect(find.text('Review the next diary period.'), findsNothing);
        await _tap(tester, referenceKey);
        await tester.pumpAndSettle();
        expect(find.text('Review the next diary period.'), findsOneWidget);

        const datePicker = Key('select-meal-plan-dates');
        final plannerBody = find
            .descendant(
              of: find.byType(MealPlannerPage),
              matching: find.byType(ListView),
            )
            .first;
        await tester.scrollUntilVisible(
          find.byKey(datePicker),
          150,
          scrollable: find
              .descendant(of: plannerBody, matching: find.byType(Scrollable))
              .first,
        );
        await _tap(tester, datePicker);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('meal-planner-date-1')),
          findsOneWidget,
        );
        await _tap(tester, const ValueKey('meal-planner-date-1'));
        await _tap(tester, const Key('confirm-meal-plan-dates'));
        await tester.pumpAndSettle();
        expect(await local.get(planKey), isNull);
        expect(await db.select(db.meals).get(), isEmpty);
        expect(await db.select(db.dailyLogs).get(), isEmpty);

        gateway.signOut();
        await tester.pumpAndSettle();
        expect(find.byType(MealPlannerPage), findsNothing);
        expect(find.text('Synthetic proposal 1'), findsNothing);
        expect(find.text('Review the next diary period.'), findsNothing);
        expect(await local.get(planKey), isNull);
        expect((await store.load(fixtures.owner, () => true)).length, 1);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    },
  );

  testWidgets('a server-revoked proposal cannot be copied after confirmation', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final gateway = _ProposalGateway();
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(),
        localOwnerId: fixtures.owner,
      );
      final store = SpecialistProposalDraftStore(PreferencesRepository(db));
      addTearDown(gateway.dispose);
      addTearDown(db.close);
      await _open(tester, gateway, loadDraftStore: (_, _) async => store);
      await _expandFirstProposal(tester);
      await _tap(tester, _saveDraft);
      await tester.pumpAndSettle();
      gateway.denyNextProposalRead = true;
      await tester.tap(find.byKey(_confirmDraft));
      await tester.pumpAndSettle();
      expect(gateway.requested, [0, 0]);
      expect(await store.load(fixtures.owner, () => true), isEmpty);
      expect(find.text('Saved proposal drafts'), findsNothing);
      expect(find.text('Private proposals'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets('a pending page cannot extend expired view authorization', (
    tester,
  ) async {
    final gateway = _ProposalGateway()..holdNextPage = Completer<void>();
    addTearDown(gateway.dispose);
    await _open(tester, gateway);
    await _tap(tester, _next);
    expect(gateway.requested, [0, 50]);
    expect(find.text('Private proposals'), findsOneWidget);

    await tester.pump(const Duration(seconds: 16));
    expect(find.text('Private proposals'), findsNothing);
    gateway.holdNextPage!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Private proposals'), findsNothing);
    expect(find.text('Synthetic proposal 51'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
