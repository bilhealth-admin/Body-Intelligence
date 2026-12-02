import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:body_intelligence_log/features/specialist/specialist_share_page.dart';
import 'package:body_intelligence_log/features/specialist/specialist_share_repository.dart';
import 'package:body_intelligence_log/features/specialist/specialist_share_settings_tile.dart';
import 'specialist_share_contract.dart' as fixtures;

class _ProposalGateway implements SpecialistShareGateway {
  final _owners = StreamController<String?>.broadcast(sync: true);
  final requested = <int>[];
  String? _owner = fixtures.owner;
  Completer<void>? holdNextPage;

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

Future<void> _open(WidgetTester tester, _ProposalGateway gateway) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(splashFactory: InkRipple.splashFactory),
      home: SpecialistSharePage(
        gateway: gateway,
        loadSnapshot: (_, _, _, _) async => throw StateError(
          'Viewing proposals must not request a local health snapshot',
        ),
      ),
    ),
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
