// Episodic personalization (2026-10-02): past session summaries change the
// next counseling action, inside the approved/week/gate limits.
//   D1 technique order: credited-before first, tried-but-never-credited last.
//   D2 recall: a similar past worry's own alternative thought is recalled
//      before the balanced-thought question.
//   Outcome: each integration records whether the answer earned the
//      technique's outcome (saved as the episode's intervention_outcome).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/counseling/counseling_models.dart';
import 'package:gad_app_team/data/counseling/episode_history.dart';
import 'package:gad_app_team/data/counseling/local_cbt_knowledge_repository.dart';
import 'package:gad_app_team/data/counseling/previous_session.dart';
import 'package:gad_app_team/features/counseling/counseling_harness.dart';
import 'package:gad_app_team/features/counseling/intervention_registry.dart';
import 'package:gad_app_team/features/counseling/mock_llm_service.dart';
import 'package:gad_app_team/features/counseling/policy/intervention_eligibility_predicates.dart';
import 'package:gad_app_team/features/counseling/response_realizer.dart';
import 'package:gad_app_team/features/counseling/safety_gate.dart';

PreviousSession _episode(
  String id, {
  String? intervention,
  String? outcome,
  String? thought,
  String? alternative,
  String status = 'completed',
  int daysAgo = 1,
}) => PreviousSession(
  sessionId: id,
  week: 6,
  completionStatus: status,
  coreThought: thought,
  alternativeThought: alternative,
  interventionUsed: intervention,
  interventionOutcome: outcome,
  endedAt: DateTime(2026, 9, 30).subtract(Duration(days: daysAgo)),
);

const _w4 = 'week4_alternative_thought_01';
const _w5 = 'week5_confront_avoid_01';
const _w6 = 'week6_short_long_term_01';

void main() {
  group('EpisodeHistory', () {
    final h = EpisodeHistory.fromSessions([
      _episode('a', intervention: _w4, outcome: 'credited', daysAgo: 3),
      _episode('b', intervention: _w6, outcome: 'acknowledged', daysAgo: 2),
      _episode('c', intervention: _w4, outcome: 'credited', daysAgo: 1),
      _episode('d', intervention: _w5, outcome: 'credited', daysAgo: 5),
    ]);

    test('credited techniques, most credited first', () {
      expect(h.effectiveTechniqueIds, [_w4, _w5]);
    });

    test('tried but never credited', () {
      expect(h.ineffectiveTechniqueIds, {_w6});
    });

    test('a similar completed episode with an alternative thought is found', () {
      final past = EpisodeHistory.fromSessions([
        _episode('x', thought: '발표하다가 말이 막히면 어떡하지', alternative: '막혀도 다시 이어가면 된다', outcome: 'credited'),
        _episode('y', thought: '시험을 망칠 것 같아', alternative: '준비한 만큼은 할 수 있다', outcome: 'credited', status: 'interrupted'),
      ]);
      expect(past.similarEpisodeWithAlternative('내일 발표에서 실수할까봐 걱정돼')?.sessionId, 'x');
      // interrupted episodes are not recalled; unrelated worries aren't either.
      expect(past.similarEpisodeWithAlternative('시험이 걱정돼'), isNull);
      expect(past.similarEpisodeWithAlternative('면접에서 떨어질 것 같아'), isNull);
    });
  });

  group('D1: technique order', () {
    const registry = ApprovedInterventionRegistry();
    List<String> order(EpisodeHistory h) => [
      for (final p in InterventionCandidateResolver.personalizedOrder(registry.policiesUpTo(6), h))
        p.requiredId,
    ];

    test('no history follows learning order', () {
      expect(order(EpisodeHistory.empty), [_w4, _w5, _w6]);
    });

    test('credited first, never-credited last', () {
      final h = EpisodeHistory.fromSessions([
        _episode('a', intervention: _w4, outcome: 'credited'),
        _episode('b', intervention: _w6, outcome: 'acknowledged'),
      ]);
      expect(order(h), [_w4, _w5, _w6]);
    });

    test('past success in a later week does not skip the earlier learning steps', () {
      final history = EpisodeHistory.fromSessions([
        _episode('later', intervention: _w6, outcome: 'credited'),
        _episode('earlier', intervention: _w4, outcome: 'acknowledged'),
      ]);
      expect(order(history), [_w4, _w5, _w6]);
    });

    test('never a future-week technique, whatever the history', () {
      final h = EpisodeHistory.fromSessions([
        _episode('a', intervention: 'week8_maintenance_01', outcome: 'credited'),
      ]);
      expect(order(h), isNot(contains('week8_maintenance_01')));
    });
  });

  group('in a session', () {
    late LocalCbtKnowledgeRepository repo;
    setUpAll(() async {
      repo = LocalCbtKnowledgeRepository(loadAsset: (p) => File(p).readAsString());
      await repo.initialize();
    });

    Future<List<CounselingMessage>> run(int week, EpisodeHistory h, List<String> turns, {bool appHarness = false}) async {
      final harness = appHarness
          // the app's harness: the semantic realizer renders every turn
          ? CounselingHarness.remoteGpt(
              llm: MockLlmService(),
              safetyGate: const KeywordSafetyGate(),
              knowledgeRepository: repo,
              responseRealizer: _DraftRealizer(),
            )
          : CounselingHarness.deterministic(
              llm: MockLlmService(),
              safetyGate: const KeywordSafetyGate(),
              knowledgeRepository: repo,
            );
      final s = CounselingSessionState(
        sessionId: 'pz',
        currentWeek: week,
        userContext: MindriumCounselingContext(currentWeek: week, episodes: h),
      );
      final out = <CounselingMessage>[];
      for (final (i, t) in turns.indexed) {
        final r = await harness.handleTurn(session: s, userMessage: t);
        s.messages
          ..add(CounselingMessage(id: 'u$i', role: 'user', text: t, createdAt: DateTime(2026)))
          ..add(r.assistantMessage);
        out.add(r.assistantMessage);
      }
      return out;
    }

    const turns = [
      '내일 발표가 있어서 불안해요',
      '7점이요',
      '발표하다가 말을 못 하면 어떡하지',
      '예전에 발표하다 말이 막힌 적이 있어요',
      '한 번 막혔다고 매번 그런 건 아닐 수도 있겠네요',
      '긴장해도 준비한 만큼은 할 수 있을 것 같아요',
    ];

    CounselingMessage prompt(List<CounselingMessage> r) =>
        r.firstWhere((m) => m.interventionStep == InterventionStep.prompt);

    test('week 6 without history starts from the earlier learned technique', () async {
      final r = await run(6, EpisodeHistory.empty, turns);
      expect(prompt(r).referencedCbtIds, [_w4]);
      expect(prompt(r).text.contains('지난번'), isFalse);
    });

    test('week 6 user for whom balanced thought worked before gets it, with the past alternative recalled', () async {
      final h = EpisodeHistory.fromSessions([
        _episode('past1',
            intervention: _w4,
            outcome: 'credited',
            thought: '발표 때 말이 막힐까 봐 걱정돼',
            alternative: '막혀도 잠깐 쉬고 다시 이어가면 된다'),
      ]);
      final r = await run(6, h, turns);
      final p = prompt(r);
      expect(p.referencedCbtIds, [_w4]);
      expect(p.text, contains('지난번 비슷한 걱정에서는 “막혀도 잠깐 쉬고 다시 이어가면 된다”라고 정리해 보셨어요.'));
    });

    // Dogfood 2026-10-02: the app's semantic realizer rebuilt the reflection
    // and dropped the recall sentence; the deterministic harness kept it.
    test('the app harness keeps the recalled alternative', () async {
      final h = EpisodeHistory.fromSessions([
        _episode('past1',
            intervention: _w4,
            outcome: 'credited',
            thought: '발표 때 말이 막힐까 봐 걱정돼',
            alternative: '막혀도 잠깐 쉬고 다시 이어가면 된다.'),
      ]);
      final p = prompt(await run(4, h, turns, appHarness: true));
      expect(p.text, contains('지난번 비슷한 걱정에서는 “막혀도 잠깐 쉬고 다시 이어가면 된다”라고 정리해 보셨어요.'));
      expect('?'.allMatches(p.text).length, 1);
    });

    test('an integration records whether the answer was credited', () async {
      final credited = await run(4, EpisodeHistory.empty, turns);
      expect(credited.last.interventionCredited, isTrue);
      final ack = await run(4, EpisodeHistory.empty, [...turns.take(5), '모르겠어']);
      expect(ack.last.interventionCredited, isFalse);
    });
  });

  // Dogfood 2026-10-02: the saved episode had alternative_thought "내가 언제
  // 뭐라는거야 라고 했어" (a meta reply after the technique question),
  // core_thought "내일 시험이 있어" (a situation), and a stale carried
  // unfinished issue. Episode facts now come from turn metadata.
  group('EpisodeFacts from turn metadata', () {
    CounselingMessage u(String t) => CounselingMessage(id: t, role: 'user', text: t, createdAt: DateTime(2026));
    CounselingMessage a(String t, {String? goal, InterventionStep? step, bool? credited, InteractionRepairReason? repair, List<String> cbt = const []}) =>
        CounselingMessage(
          id: 'a$t',
          role: 'assistant',
          text: t,
          createdAt: DateTime(2026),
          dialogueGoalId: goal,
          interventionStep: step,
          interventionCredited: credited,
          referencedCbtIds: cbt,
          interactionRepairReason: repair,
        );

    test('a meta reply is never the alternative thought; a situation is never the core thought', () {
      final f = EpisodeFacts.fromMessages([
        u('내일 시험이 있어'), a('지금 느끼는 불안을 0에서 10 사이로 표현하면 어느 정도인가요?'),
        u('8'), a('가장 걱정되는 순간은 언제인가요?'),
        u('시험 망치면 혼날 것 같아'), a('근거…?', goal: 'evidence'),
        u('저번에도 혼났어'), a('다른 관점…?', goal: 'alternative'),
        u('모르겠어'), a('“시험 망치면 혼날 것 같아”라는 생각… 균형 있게?', step: InterventionStep.prompt),
        u('내가 언제 뭐라는거야 라고 했어'),
        a('말씀해 주셔서 고마워요. … 정리해 볼까요?', step: InterventionStep.integration, credited: false),
      ]);
      expect(f.alternativeThought, isNull);
      expect(f.coreThought, '시험 망치면 혼날 것 같아');
      expect(f.sudStart, 8);
      expect(f.unfinishedIssue, '시험 망치면 혼날 것 같아');
    });

    test('a credited answer is the alternative thought', () {
      final f = EpisodeFacts.fromMessages([
        u('발표하다가 말이 막힐까 봐 걱정돼'), a('…근거?', goal: 'evidence'),
        u('예전에 막혔어'), a('…균형 있게?', step: InterventionStep.prompt),
        u('막혀도 잠깐 쉬고 다시 이어가면 돼'),
        a('그렇게 보면 … 정리해 볼까요?', step: InterventionStep.integration, credited: true, cbt: ['week4_alternative_thought_01']),
      ]);
      expect(f.alternativeThought, '막혀도 잠깐 쉬고 다시 이어가면 돼');
      expect(f.unfinishedIssue, isNull);
    });

    test('other credited techniques are not saved as alternative thoughts', () {
      final f = EpisodeFacts.fromMessages([
        u('발표가 걱정돼요'),
        u('잠깐 피하면 마음이 편하지만 다음에는 더 어렵겠어요'),
        a('살펴보셨군요.', step: InterventionStep.integration, credited: true, cbt: ['week6_short_long_term_01']),
      ]);
      expect(f.alternativeThought, isNull);
    });

    test('only explicit session scores are stored and end needs another score', () {
      final one = EpisodeFacts.fromMessages([u('불안이 7점이에요'), u('내일 회의는 3시에 해요')]);
      expect(one.sudStart, 7);
      expect(one.sudEnd, isNull);
      final two = EpisodeFacts.fromMessages([u('불안이 7점이에요'), u('이제 불안 정도는 4점이에요')]);
      expect(two.sudStart, 7);
      expect(two.sudEnd, 4);
      expect(EpisodeFacts.fromMessages([u('회의 3시에 가요')]).sudStart, isNull);
    });

    test('an episode is recalled only if its alternative was credited', () {
      final h = EpisodeHistory.fromSessions([
        _episode('old', thought: '발표 때 말이 막힐까 봐 걱정돼', alternative: '너가 예시를 알려줘'),
        _episode('ack', thought: '발표 때 말이 막힐까 봐', alternative: '모르겠어', outcome: 'acknowledged'),
      ]);
      expect(h.similarEpisodeWithAlternative('내일 발표에서 말이 막히면 어떡하지'), isNull);
    });
  });
}

/// Stands in for the remote GPT on the turns that may use it: the draft as is.
class _DraftRealizer implements ResponseRealizer {
  @override
  Future<RealizationResult> realize(RealizationRequest request) async => RealizationResult(
    reply: request.deterministicDraft,
    source: RealizationSource.deterministic,
    latency: Duration.zero,
    validationResult: RealizationValidationResult.valid,
    chosenAct: request.requiredAct,
  );
}
