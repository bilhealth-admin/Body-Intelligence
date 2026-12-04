import 'dart:async';

import 'package:body_intelligence_log/features/specialist/specialist_private_report_print.dart';
import 'package:body_intelligence_log/features/specialist/specialist_share_repository.dart';
import 'package:body_intelligence_log/features/web_diary/web_diary_print_surface.dart';

const owner = 'a1111100-0000-4000-8000-000000000001';
const recipient = 'a1111100-0000-4000-8000-000000000002';
const grantId = 'a1111100-0000-4000-8000-000000000003';
const requestId = 'a1111100-0000-4000-8000-000000000004';
const publicCode = '0123456789abcdef0123456789abcdef';
const expiry = '2027-02-07T12:30:00+00:00';

final class MockShare implements SpecialistShareGateway {
  final _events = StreamController<String?>.broadcast(sync: true);
  final calls = <(String, String, RpcFields)>[];
  String? _ownerId = owner;
  int epoch = 0;
  Object? reply;
  Future<void>? resumeBeforeSend;
  Future<void>? resumeBeforeReply;

  @override
  String? get ownerId => _ownerId;

  @override
  Stream<String?> get ownerChanges => _events.stream;

  void asAccount(String? value) {
    _ownerId = value;
    epoch++;
    _events.add(value);
  }

  SpecialistShareRepository visit() {
    final visitEpoch = epoch;
    return SpecialistShareRepository(this, ownerId!, () => epoch == visitEpoch);
  }

  @override
  Future<Object?> invoke(
    String owner,
    String operation,
    RpcFields fields,
    bool Function() isCurrent,
  ) async {
    final expectedReply = reply;
    final beforeSend = resumeBeforeSend;
    if (beforeSend != null) await beforeSend;
    if (!isCurrent() || owner != ownerId) {
      throw const SpecialistSessionChanged();
    }
    calls.add((owner, operation, fields));
    final beforeReply = resumeBeforeReply;
    if (beforeReply != null) await beforeReply;
    return expectedReply;
  }

  Future<void> dispose() => _events.close();
}

final class MockPrintSurface implements PrivateWebPrintSurface {
  final removed = Completer<void>();
  final entries = <List<String>>[];

  @override
  bool present(String title, List<String> lines, {required bool rtl}) {
    check(!removed.isCompleted, 'tried to disclose into a scrubbed surface');
    entries.add([title, ...lines]);
    return true;
  }

  @override
  void scrub() {
    if (!removed.isCompleted) removed.complete();
  }
}

SpecialistPrintContent printContent(SpecialistReport report) => (
  title: 'Synthetic report',
  lines: [for (final day in report.days) day.metrics.toString()],
  rtl: false,
);

RpcFields proposalItem(int id) => {
  'id': id,
  'kind': 'plan',
  'created_at': '2027-01-12T14:45:00Z',
  'payload': {
    'title': 'Synthetic proposal',
    'actions': ['Review the next diary period.'],
  },
};

void check(bool value, String message) {
  if (!value) throw StateError(message);
}

Future<void> rejects<E extends Object>(
  FutureOr<Object?> Function() action,
) async {
  try {
    await action();
  } on Object catch (error) {
    if (error is E) return;
    rethrow;
  }
  throw StateError('Expected rejection');
}

RpcFields grant({
  String relationship = 'recipient',
  String status = 'active',
}) => {
  'id': grantId,
  'scopes': ['nutrition'],
  'data_from': '2027-01-01',
  'data_through': '2027-01-03',
  'invite_expires_at': '2027-02-01T12:30:00+00:00',
  'access_expires_at': expiry,
  'status': status,
  'relationship': relationship,
};

RpcFields report({List<Object?>? days, String expires = expiry}) => {
  'scopes': ['nutrition'],
  'data_from': '2027-01-01',
  'data_through': '2027-01-03',
  'access_expires_at': expires,
  'days':
      days ??
      [
        {
          'day': '2027-01-01',
          'scope': 'nutrition',
          'metrics': {'energy_kcal': 121.5},
        },
        {
          'day': '2027-01-03',
          'scope': 'nutrition',
          'metrics': {'protein_g': 8},
        },
      ],
};

Future<void> main() async {
  final fake = MockShare();
  var passed = 0;
  Future<void> run(String label, Future<void> Function() action) async {
    await action();
    passed++;
    Zone.current.print('PASS $label');
  }

  try {
    final visit = fake.visit();
    SpecialistRecipient? verified;
    await run(
      'recipient is resolved by one exact public BIL code, never by a bearer share',
      () async {
        fake.reply = {
          'user_id': recipient,
          'handle': 'confirmed_person',
          'display_name': 'Synthetic contact',
        };
        verified = await visit.resolveRecipient(
          'bil://community/member/$publicCode',
        );
        final delivered = fake.calls.last;
        check(
          delivered.$1 == owner &&
              delivered.$2 == 'bil_social_resolve_public_code_v2',
          'wrong recipient lookup',
        );
        check(
          delivered.$3.length == 1 && delivered.$3['p_code'] == publicCode,
          'invalid search scope',
        );
        check(
          verified?.id == recipient && verified?.handle == 'confirmed_person',
          'contact mismatch',
        );
        await rejects<FormatException>(
          () => visit.resolveRecipient(
            'https://example.invalid/member/$publicCode',
          ),
        );
        await rejects<FormatException>(
          () => visit.resolveRecipient(
            'bil://community/member/$publicCode?token=not-a-code',
          ),
        );
        fake.reply = {
          'user_id': owner,
          'handle': 'self',
          'display_name': 'Owner',
        };
        check(await visit.resolveRecipient(publicCode) == null, 'self sharing');
      },
    );

    await run(
      'explicit invitation sends reviewed daily values; retries retain only the same request ID',
      () async {
        final period = SpecialistPeriod(
          DateTime(2027, 1),
          DateTime(2027, 1, 3),
        );
        final sentBefore = fake.calls.length;
        final draft = SpecialistInvitation(
          requestId: requestId,
          recipient: verified!,
          scopes: {SpecialistScope.nutrition},
          period: period,
          inviteExpiresAt: DateTime.parse('2027-02-01T12:30:00Z'),
          accessExpiresAt: DateTime.parse(expiry),
          days: [
            SpecialistDay(period.from, SpecialistScope.nutrition, {
              'energy_kcal': 121.5,
            }),
          ],
        );

        check(
          fake.calls.length == sentBefore,
          'review transmitted data unexpectedly',
        );
        fake.reply = grantId;
        check(await visit.invite(draft) == grantId, 'invite ID mismatch');
        final first = fake.calls.last;
        await visit.invite(draft);
        final retry = fake.calls.last;
        check(
          first.$2 == 'bil_specialist_invite_v1' && retry.$2 == first.$2,
          'wrong exact RPC',
        );
        check(
          retry.$3['p_request_id'] == requestId &&
              first.$3['p_request_id'] == requestId,
          'unstable retry',
        );
        check(
          retry.$3['p_recipient_id'] == recipient &&
              !retry.$3.containsKey('p_owner_id'),
          'identity leaked or override',
        );
        check(
          retry.$3['p_data_from'] == '2027-01-01' &&
              retry.$3['p_data_through'] == '2027-01-03',
          'bad date scope',
        );
        final days = retry.$3['p_days'] as List;
        final day = days.single as Map;
        check(
          day.keys.length == 3 &&
              (day['metrics'] as Map).keys.single == 'energy_kcal',
          'unexpected raw data',
        );
      },
    );

    await run(
      'construction rejects foreign scope, dates, and unknown metric fields',
      () async {
        await rejects<FormatException>(
          () => SpecialistDay(DateTime(2027, 1), SpecialistScope.nutrition, {
            'notes': 1,
          }),
        );
        await rejects<FormatException>(
          () => SpecialistDay(DateTime(2027, 1), SpecialistScope.nutrition, {
            'energy_kcal': -2,
          }),
        );
        await rejects<FormatException>(
          () => SpecialistPeriod(DateTime(2027, 2), DateTime(2027, 1)),
        );
        await rejects<FormatException>(
          () => SpecialistInvitation(
            requestId: requestId,
            recipient: verified!,
            scopes: {SpecialistScope.nutrition},
            period: SpecialistPeriod(DateTime(2027, 1), DateTime(2027, 1, 3)),
            inviteExpiresAt: DateTime.parse('2027-02-01T12:30:00Z'),
            accessExpiresAt: DateTime.parse(expiry),
            days: [
              SpecialistDay(DateTime(2027, 2), SpecialistScope.nutrition, {
                'energy_kcal': 1,
              }),
            ],
          ),
        );
      },
    );

    await run(
      'pending can accept, owner can revoke, and roles are not interchangeable',
      () async {
        fake.reply = [grant(status: 'pending'), grant(relationship: 'owner')];
        final listed = await visit.list();
        final pending = listed.first;
        final owned = listed.last;
        await rejects<FormatException>(() => visit.report(pending));
        await rejects<FormatException>(() => visit.accept(owned));
        await rejects<FormatException>(() => visit.revoke(pending));
        fake.reply = null;
        await visit.accept(pending);
        check(
          fake.calls.last.$2 == 'bil_specialist_accept_v1',
          'not a real accept',
        );
        await visit.revoke(owned);
        check(
          fake.calls.last.$2 == 'bil_specialist_revoke_v1',
          'not a real revoke',
        );
      },
    );

    await run(
      'report parser verifies grant time and blocks unconsented returned data',
      () async {
        fake.reply = [grant()];
        final selected = (await visit.list()).single;
        fake.reply = report();
        final allowed = await visit.report(selected);
        check(
          allowed.days.length == 2 && allowed.days.last.date.day == 3,
          'inclusive range failed',
        );
        fake.reply = report(
          days: [
            {
              'day': '2027-01-04',
              'scope': 'nutrition',
              'metrics': {'energy_kcal': 111},
            },
          ],
        );
        await rejects<FormatException>(() => visit.report(selected));
        fake.reply = report(
          days: [
            {
              'day': '2027-01-02',
              'scope': 'sleep',
              'metrics': {'sleep_minutes': 111},
            },
          ],
        );
        await rejects<FormatException>(() => visit.report(selected));
        fake.reply = report(expires: '2027-02-08T12:30:00Z');
        await rejects<FormatException>(() => visit.report(selected));
      },
    );

    await run(
      'proposal stays on the private proposal RPC with no journal or activation action',
      () async {
        fake.reply = [grant()];
        final selected = (await visit.list()).single;
        fake.reply = 123;
        final start = fake.calls.length;
        final proposal = await visit.sendProposal(
          selected,
          SpecialistProposalContent(
            kind: SpecialistProposalKind.recipe,
            title: 'Synthetic recipe',
            lines: ['Beans'],
            steps: ['Stir.'],
          ),
          requestId: requestId,
        );
        final delivery = fake.calls.last;
        check(
          proposal == 123 && fake.calls.length == start + 1,
          'unexpected write or response',
        );
        check(
          delivery.$2 == 'bil_specialist_send_proposal_v1' &&
              delivery.$3['p_request_id'] == requestId,
          'wrong proposal command',
        );
        check(
          (delivery.$3['p_payload'] as Map).keys.length == 3,
          'invalid recipe wire',
        );
      },
    );

    await run('owner proposal cursor reaches the second server page', () async {
      fake.reply = [grant(relationship: 'owner')];
      final selected = (await visit.list()).single;
      fake.reply = [
        for (var id = 1; id <= SpecialistShareRepository.proposalPageSize; id++)
          proposalItem(id),
      ];
      final first = await visit.proposals(selected);
      check(first.length == 50 && first.last.id == 50, 'first page was wrong');

      fake.reply = [proposalItem(51), proposalItem(52)];
      final next = await visit.proposals(selected, after: first.last.id);
      check(
        next.map((item) => item.id).join(',') == '51,52',
        'second page lost',
      );
      check(
        fake.calls.last.$2 == 'bil_specialist_proposals_v1' &&
            fake.calls.last.$3['p_after'] == 50,
        'server did not receive the previous page cursor',
      );
      fake.reply = [proposalItem(50), proposalItem(51)];
      await rejects<FormatException>(
        () => visit.proposals(selected, after: 50),
      );
      fake.reply = [proposalItem(52), proposalItem(51)];
      await rejects<FormatException>(
        () => visit.proposals(selected, after: 50),
      );
    });

    await run(
      'private print waits for the fresh recipient report RPC',
      () async {
        fake.reply = [grant()];
        final selected = (await visit.list()).single;
        final pending = Completer<void>();
        final surface = MockPrintSurface();
        final request = SpecialistPrivateReportPrint(
          clock: () => DateTime.utc(2027, 1, 13),
        );
        fake.reply = report(
          days: [
            {
              'day': '2027-01-03',
              'scope': 'nutrition',
              'metrics': {'energy_kcal': 999},
            },
          ],
        );
        fake.resumeBeforeReply = pending.future;
        try {
          final printed = request.present(
            surface: surface,
            authorize: () => visit.report(selected),
            isCurrent: () => visit.isCurrent,
            render: printContent,
          );
          check(surface.entries.isEmpty, 'data reached the blank frame early');
          check(
            fake.calls.last.$2 == 'bil_specialist_report_v1' &&
                fake.calls.last.$3['p_grant_id'] == selected.id,
            'print did not ask the server about the selected grant',
          );
          pending.complete();
          check(await printed, 'fresh report was not offered to print');
          check(
            surface.entries.single.join(' ').contains('999'),
            'print omitted the fresh server values',
          );
        } finally {
          fake.resumeBeforeReply = null;
          request.clear();
        }
        check(
          surface.removed.isCompleted,
          'closing left an app-owned document',
        );
      },
    );

    await run(
      'a rejected or closed report cannot reach the print frame',
      () async {
        fake.reply = [grant()];
        final selected = (await visit.list()).single;
        fake.reply = report();
        final fresh = await visit.report(selected);
        final request = SpecialistPrivateReportPrint(
          clock: () => DateTime.utc(2027, 1, 13),
        );
        final denied = MockPrintSurface();
        await rejects<StateError>(
          () => request.present(
            surface: denied,
            authorize: () async => throw StateError('synthetic revoked access'),
            isCurrent: () => true,
            render: printContent,
          ),
        );
        check(
          denied.removed.isCompleted && denied.entries.isEmpty,
          'failed authorization left a document',
        );
        final old = MockPrintSurface();
        final pending = Completer<SpecialistReport>();
        var accountCurrent = true;
        final delayed = request.present(
          surface: old,
          authorize: () => pending.future,
          isCurrent: () => accountCurrent,
          render: printContent,
        );
        request.clear();
        accountCurrent = false;
        final next = MockPrintSurface();
        try {
          check(
            await request.present(
              surface: next,
              authorize: () async => fresh,
              isCurrent: () => true,
              render: printContent,
            ),
            'next permit was blocked',
          );
          pending.complete(fresh);
          check(!await delayed, 'old permit remained usable');
          check(
            old.removed.isCompleted &&
                old.entries.isEmpty &&
                !next.removed.isCompleted,
            'stale reply either disclosed or scrubbed the new frame',
          );
        } finally {
          request.clear();
        }
      },
    );

    await run(
      'print rechecks access after rendering and automatically scrubs',
      () async {
        fake.reply = [grant()];
        final selected = (await visit.list()).single;
        fake.reply = report();
        final fresh = await visit.report(selected);
        var now = fresh.accessExpiresAt.subtract(const Duration(seconds: 1));
        final session = SpecialistPrivateReportPrint(clock: () => now);
        final expired = MockPrintSurface();
        check(
          !await session.present(
            surface: expired,
            authorize: () async => fresh,
            isCurrent: () => true,
            render: (report) {
              now = fresh.accessExpiresAt;
              return printContent(report);
            },
          ),
          'expiry during rendering was not checked',
        );
        check(
          expired.removed.isCompleted && expired.entries.isEmpty,
          'expired health data reached the frame',
        );

        now = DateTime.utc(2027, 1, 13);
        final short = SpecialistPrivateReportPrint(
          lifetime: const Duration(milliseconds: 30),
          clock: () => now,
        );
        final bounded = MockPrintSurface();
        check(
          await short.present(
            surface: bounded,
            authorize: () async => fresh,
            isCurrent: () => true,
            render: printContent,
          ),
          'timed print was never offered',
        );
        await bounded.removed.future.timeout(const Duration(seconds: 2));
        check(bounded.entries.length == 1, 'print request was repeated');
      },
    );

    await run(
      'account switch before dispatch prevents a new owner sending the old action',
      () async {
        final before = fake.calls.length;
        final pause = Completer<void>();
        fake.resumeBeforeSend = pause.future;
        final pending = visit.list();
        final expectation = rejects<SpecialistSessionChanged>(() => pending);
        fake.asAccount(recipient);
        pause.complete();
        await expectation;
        check(
          fake.calls.length == before,
          'late data request reached transport',
        );
        fake.resumeBeforeSend = null;
      },
    );

    await run(
      'a completed response after logout and return to the same account is discarded',
      () async {
        fake.asAccount(owner);
        final reopened = fake.visit();
        fake.reply = [grant()];
        final pause = Completer<void>();
        fake.resumeBeforeReply = pause.future;
        final pending = reopened.list();
        final expectation = rejects<SpecialistSessionChanged>(() => pending);
        fake.asAccount(null);
        fake.asAccount(owner);
        pause.complete();
        await expectation;
        fake.resumeBeforeReply = null;
        check(
          (await fake.visit().list()).length == 1,
          'new owner visit is not usable',
        );
      },
    );
  } finally {
    await fake.dispose();
  }
  Zone.current.print('SPECIALIST_CLIENT_MOCKS=$passed');
}
