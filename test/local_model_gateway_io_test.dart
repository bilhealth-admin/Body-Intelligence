import 'dart:convert';
import 'dart:io';

import 'package:body_intelligence_log/app/localization/runtime_copy_reference_delta.dart';
import 'package:body_intelligence_log/features/intelligence_center/domain/coach_context_snapshot.dart';
import 'package:body_intelligence_log/features/intelligence_center/services/local_model_gateway.dart';
import 'package:body_intelligence_log/features/intelligence_center/services/local_model_gateway_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('default build skips nonexistent emulator model without delay', () {
    expect(const LlamaCppLocalGateway().endpoint, isEmpty);
  });

  test('loopback local model works without a network bearer secret', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      expect(request.uri.path, '/v1/chat/completions');
      expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      expect(body['messages'], isA<List>());
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'choices': [
            {
              'message': {
                'content': jsonEncode({
                  'answer': 'Grounded local answer',
                  'action': null,
                }),
              },
            },
          ],
        }),
      );
      await request.response.close();
    });

    final gateway = LlamaCppLocalGateway(
      endpoint: 'http://127.0.0.1:${server.port}',
    );
    final result = await gateway.answer(
      question: 'How am I doing?',
      locale: 'en',
      context: _emptyContext(),
    );

    expect(result.answer?.text, 'Grounded local answer');
    expect(result.answer?.action, isNull);
  });

  test('remote model without a strong secret fails closed', () async {
    const gateway = LlamaCppLocalGateway(endpoint: 'https://example.com');
    final result = await gateway.answer(
      question: 'test',
      locale: 'en',
      context: _emptyContext(),
    );
    expect(result.answer, isNull);
  });

  test(
    'Edge Function error codes are extracted without alias normalization',
    () {
      expect(
        functionErrorCodeFromDetails(const {'error': 'ai_usage_exhausted'}),
        'ai_usage_exhausted',
      );
      expect(
        functionErrorCodeFromDetails('{"error":"ai_usage_exhausted"}'),
        'ai_usage_exhausted',
      );
      expect(
        functionErrorCodeFromDetails(const {'error': 'ai_usage_exhausted '}),
        'ai_usage_exhausted ',
      );
      expect(
        functionErrorCodeFromDetails('{"error":" ai_usage_exhausted"}'),
        ' ai_usage_exhausted',
      );
      expect(functionErrorCodeFromDetails(const {'error': 402}), isNull);
      expect(functionErrorCodeFromDetails('{"error":402}'), isNull);
      expect(functionErrorCodeFromDetails('not-json'), isNull);
    },
  );

  group('legacy Coach starter recovery', () {
    const cases = [
      (
        ReferenceDeltaRuntimeCopy.reviewDayStarter,
        'Your shared activity record for 2026-09-05 shows 7800 steps. Open today’s diary to review the entries for that day.',
        'يظهر سجل النشاط الذي شاركته 7800 خطوة بتاريخ 2026-09-05. افتح يومية اليوم لمراجعة السجلات الخاصة به.',
        'activityHistory.steps',
      ),
      (
        ReferenceDeltaRuntimeCopy.reviewNutritionStarter,
        'Your shared meal history includes an entry for 2026-09-03. Open today’s meals to check which foods are recorded.',
        'يتضمن سجل الوجبات الذي شاركته وجبة بتاريخ 2026-09-03. افتح وجبات اليوم لمراجعة الأطعمة المسجّلة.',
        'nutritionHistory',
      ),
      (
        ReferenceDeltaRuntimeCopy.explainSleepStarter,
        'Your shared sleep record for 2026-09-04 shows 7.5 hours. Compare your dated sleep entries in BIL to look for a pattern.',
        'يظهر سجل النوم الذي شاركته 7.5 ساعات بتاريخ 2026-09-04. قارن سجلات النوم المؤرخة في BIL للبحث عن نمط.',
        'activityHistory.sleepHours',
      ),
      (
        ReferenceDeltaRuntimeCopy.nextFocusStarter,
        'Your shared activity record for 2026-09-05 shows 7800 steps. Which part of your day would you like to focus on first?',
        'يظهر سجل النشاط الذي شاركته 7800 خطوة بتاريخ 2026-09-05. أي جانب من يومك ترغب في التركيز عليه أولًا؟',
        'activityHistory.steps',
      ),
    ];
    for (final (english, englishReply, arabicReply, evidence) in cases) {
      for (final arabic in [false, true]) {
        test(
          'uses authorized dated evidence for $english ar=$arabic',
          () async {
            final prompt = arabic
                ? ReferenceDeltaRuntimeCopy.resolve(english, 'ar')!
                : english.replaceAll('’', "'");
            final cloud = _LegacyCoachCloud(_legacyRecordReply(arabic: arabic));
            final result = await LlamaCppLocalGateway(cloudAccess: cloud)
                .answer(
                  question: prompt,
                  locale: arabic ? 'ar' : 'en',
                  context: _starterContext(),
                );

            expect(cloud.consentReads, 1);
            final request = cloud.requests.single;
            expect((request['messages'] as List).last['content'], prompt);
            final disclosure = request['context_disclosure'] as Map;
            expect(
              disclosure['included_context_fields'],
              contains(evidence.split('.').first),
            );
            final answer = result.answer!;
            expect(answer.text, arabic ? arabicReply : englishReply);
            expect(answer.spokenText, answer.text);
            expect(answer.evidence, [evidence]);
            expect(answer.action, isNull);
            expect(answer.citationIds, isEmpty);
            expect(answer.reason, 'Retained server reason');
            expect(answer.confidence, 1);
            expect(answer.responseId, 'legacy-recovery-fixture');
            expect(answer.missingData, ['verified_nutrition_water_records']);
            expect(answer.processedOnDevice, isFalse);
          },
        );
      }
    }

    test(
      'same-day evidence keeps the server’s first eligible source',
      () async {
        final cloud = _LegacyCoachCloud(_legacyRecordReply(arabic: false));
        final result =
            await LlamaCppLocalGateway(
              cloudAccess: cloud,
              cloudContextProjector: const _FixedProjection(
                CoachCloudContextProjection(
                  context: {
                    'nutritionHistory': [
                      {
                        'day': '2026-09-04',
                        'meals': [
                          {
                            'items': [
                              {'itemId': 42},
                            ],
                          },
                        ],
                      },
                    ],
                    'activityHistory': [
                      {
                        'day': '2026-09-04',
                        'sleepHours': 7,
                        'sleepSource': 'connected_health',
                        'steps': 123,
                      },
                    ],
                  },
                  disclosure: {
                    'schema': 'bil.coach-context-disclosure.v1',
                    'categories': [
                      'nutrition_water',
                      'sleep_habits',
                      'training_activity',
                    ],
                    'included_context_fields': [
                      'nutritionHistory',
                      'activityHistory',
                    ],
                  },
                ),
              ),
            ).answer(
              question: ReferenceDeltaRuntimeCopy.reviewDayStarter,
              locale: 'en',
              context: _emptyContext(),
            );
        expect(cloud.requests, hasLength(1));
        expect(result.answer?.evidence, ['nutritionHistory']);
        expect(result.answer?.text, startsWith('Your shared meal history'));
      },
    );

    test(
      'distinguishes withheld from selected but unread without extra context',
      () async {
        final prompt = ReferenceDeltaRuntimeCopy.explainSleepStarter;
        for (final (categories, fields, expected) in [
          (
            <String>[],
            ['activityHistory'],
            'Sleep wasn’t shared in this request.',
          ),
          (
            ['sleep_habits'],
            <String>[],
            'I can’t verify a sleep trend from the records shared here.',
          ),
        ]) {
          final cloud = _LegacyCoachCloud(_legacyRecordReply(arabic: false));
          final projection = CoachCloudContextProjection(
            context: const {
              'activityHistory': [
                {'day': '2026-09-04', 'sleepHours': 7, 'sleepSource': 'manual'},
              ],
            },
            disclosure: {
              'schema': 'bil.coach-context-disclosure.v1',
              'categories': categories,
              'included_context_fields': fields,
            },
          );
          final result = await LlamaCppLocalGateway(
            cloudAccess: cloud,
            cloudContextProjector: _FixedProjection(projection),
          ).answer(question: prompt, locale: 'en', context: _starterContext());
          expect(cloud.requests, hasLength(1));
          expect(cloud.sessionReads, 2);
          expect(result.answer?.text, startsWith(expected));
          expect(result.answer?.text, isNot(contains('2026-09-04')));
          expect(result.answer?.evidence, isEmpty);
          expect(result.answer?.action, isNull);
        }
      },
    );

    test(
      'preserves specific recovery, other markers, custom copy and My Plan',
      () async {
        const specific =
            'Sleep wasn’t shared in this request. Compare your dated sleep entries in BIL to look for a pattern.';
        final legacy = _legacyRecordReply(arabic: false);
        for (final (prompt, response, reply) in [
          (
            ReferenceDeltaRuntimeCopy.explainSleepStarter,
            {...legacy, 'reply': specific, 'spoken_reply': specific},
            specific,
          ),
          (
            ReferenceDeltaRuntimeCopy.explainSleepStarter,
            {...legacy, 'quality_recovery': 'weight_record_truth'},
            _legacyEnglishReply,
          ),
          (
            '${ReferenceDeltaRuntimeCopy.explainSleepStarter} Use a table.',
            legacy,
            _legacyEnglishReply,
          ),
          (
            ReferenceDeltaRuntimeCopy.resolve(
              ReferenceDeltaRuntimeCopy.explainSleepStarter,
              'fr',
            )!,
            legacy,
            _legacyEnglishReply,
          ),
          ('My Plan', legacy, _legacyEnglishReply),
        ]) {
          final cloud = _LegacyCoachCloud(response);
          final result = await LlamaCppLocalGateway(
            cloudAccess: cloud,
          ).answer(question: prompt, locale: 'en', context: _starterContext());
          expect(cloud.requests, hasLength(1));
          expect(cloud.sessionReads, 1);
          expect(result.answer?.text, reply);
          expect(result.answer?.evidence, isEmpty);
          expect(result.answer?.action, isNull);
        }
      },
    );

    for (final staleOwner in [true, false]) {
      test(
        'late owner or request change cannot resurface projection owner=$staleOwner',
        () async {
          final cloud = _LegacyCoachCloud(_legacyRecordReply(arabic: false));
          var current = true;
          cloud.beforeReply = () {
            if (staleOwner) {
              cloud.authenticated = false;
            } else {
              current = false;
            }
          };
          final result =
              await LlamaCppLocalGateway(
                cloudAccess: cloud,
                cloudRequest: CoachCloudRequest(
                  requestId: 'coach-legacy-visit',
                  isCurrent: () => current,
                ),
              ).answer(
                question: ReferenceDeltaRuntimeCopy.reviewDayStarter,
                locale: 'en',
                context: _starterContext(),
              );
          expect(cloud.requests, hasLength(1));
          expect(cloud.sessionReads, 2);
          expect(result.answer?.text, _legacyEnglishReply);
          expect(result.answer?.evidence, isEmpty);
        },
      );
    }

    test(
      'denied consent sends no request and does not build recovery',
      () async {
        final cloud = _LegacyCoachCloud(_legacyRecordReply(arabic: false))
          ..consent = false;
        final result = await LlamaCppLocalGateway(cloudAccess: cloud).answer(
          question: ReferenceDeltaRuntimeCopy.reviewDayStarter,
          locale: 'en',
          context: _starterContext(),
        );
        expect(cloud.consentReads, 1);
        expect(cloud.requests, isEmpty);
        expect(result.answer, isNull);
      },
    );
  });
}

CoachContextSnapshot _emptyContext() => CoachContextSnapshot(
  generatedAt: DateTime.utc(2026, 8, 10),
  profile: const <String, Object?>{},
  weights: const <CoachWeightPoint>[],
  nutritionDays: const <CoachNutritionDay>[],
  waterHistory: const <Map<String, Object?>>[],
  computedHealth: const <String, Object?>{},
);

const _legacyEnglishReply =
    'An empty diary was not verified for this request. Missing or unshared data does not mean that records are absent. You can review your saved history in BIL.';
const _legacyArabicReply =
    'لم يتم التحقق من أن هذه السجلات فارغة في هذا الطلب. البيانات غير المشاركة أو غير المتاحة لا تعني عدم وجود سجلات. يمكنك مراجعة السجل المحفوظ داخل BIL.';

Map<String, Object?> _legacyRecordReply({required bool arabic}) {
  final reply = arabic ? _legacyArabicReply : _legacyEnglishReply;
  return {
    'reply': reply,
    'spoken_reply': reply,
    'quality_recovery': 'record_availability',
    'evidence': const <String>[],
    'citations': const <String>[],
    'proposed_actions': const <Object?>[],
    'requires_health_citation': false,
    'missing_data': const ['verified_nutrition_water_records'],
    'reason': 'Retained server reason',
    'confidence': 1,
    'response_id': 'legacy-recovery-fixture',
  };
}

CoachContextSnapshot _starterContext() => CoachContextSnapshot(
  generatedAt: DateTime.utc(2026, 9, 5, 21),
  profile: const {},
  weights: const [],
  nutritionDays: const [
    CoachNutritionDay(
      day: '2026-09-03',
      meals: [
        {
          'type': 'dinner',
          'items': [
            {'itemId': 42, 'food': 'Synthetic lunch'},
          ],
        },
      ],
      calories: 150,
      protein: 8,
      carbs: 10,
      fat: 2,
      sodium: 70,
    ),
  ],
  waterHistory: const [],
  computedHealth: const {},
  activityHistory: const [
    {
      'day': '2026-09-04',
      'sleepHours': 7.5,
      'sleepSource': 'manual',
      'steps': 3500,
    },
    {
      'day': '2026-09-05',
      'sleepHours': 16,
      'sleepSource': 'estimated',
      'steps': 7800,
    },
    {
      'day': '2026-09-31',
      'sleepHours': 19,
      'sleepSource': 'manual',
      'steps': 99999,
    },
  ],
);

class _LegacyCoachCloud implements CoachCloudAccess {
  _LegacyCoachCloud(this.response);
  final Map<String, Object?> response;
  final requests = <Map<String, Object?>>[];
  bool authenticated = true;
  bool consent = true;
  int consentReads = 0;
  int sessionReads = 0;
  void Function()? beforeReply;

  @override
  bool get hasAuthenticatedSession {
    sessionReads++;
    return authenticated;
  }

  @override
  Future<Object?> readRemoteAiConsent() async {
    consentReads++;
    return {'granted': consent, 'policy_version': '3'};
  }

  @override
  Future<CoachCloudFunctionResponse> invokeCoach(
    Map<String, Object?> body,
  ) async {
    requests.add(body);
    beforeReply?.call();
    return CoachCloudFunctionResponse(status: 200, data: response);
  }
}

class _FixedProjection implements CoachCloudContextProjector {
  const _FixedProjection(this.projection);
  final CoachCloudContextProjection projection;

  @override
  CoachCloudContextProjection project({
    required String question,
    required CoachContextSnapshot context,
    required List<CoachConversationTurn> conversation,
  }) => projection;
}
