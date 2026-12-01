import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/counseling/counseling_models.dart';
import 'package:gad_app_team/data/counseling/counseling_session_summary.dart';
import 'package:gad_app_team/data/counseling/counseling_session_record.dart';
import 'package:gad_app_team/data/counseling/previous_session.dart';
import 'package:gad_app_team/data/counseling/user_thought_extractor.dart';

CounselingMessage user(String id, String text) => CounselingMessage(
  id: id,
  role: 'user',
  text: text,
  createdAt: DateTime(2026),
);
CounselingMessage assistant(
  String id,
  String text,
  String technique,
  InterventionStep step, {
  bool? credited,
}) => CounselingMessage(
  id: id,
  role: 'assistant',
  text: text,
  createdAt: DateTime(2026),
  referencedCbtIds: [technique],
  interventionStep: step,
  interventionCredited: credited,
);

void main() {
  const balanced = 'week4_alternative_thought_01';
  const later = 'week7_gain_lose_01';
  const worry = '외출한 뒤 문이 열려 있으면 모두 제 잘못일 것 같아요.';
  test('발표 상담에서 마지막 동의가 핵심 생각을 덮어쓰지 않는다', () {
    final messages = [
      user('u1', '내일 발표가 있는데 실수할까봐 걱정돼요'),
      user('u3', '말을 더듬어서 놀림감이 될 것 같아요'),
      user('u5', '어렸을때, 발표하다가 말을 더듬은적이 있었는데 친구들이 놀렸어요'),
      user('u7', '네 맞아요. 또 실수하면 어떡하죠?'),
      assistant('p3', '균형 있는 문장을 만들어 볼까요?', balanced, InterventionStep.prompt),
      user('u9', '잘 모르겠어요'),
      assistant('p4', '덜 단정적으로 표현한다면요?', balanced, InterventionStep.prompt),
      user('u11', '말을 더듬고 발표를 잘 못해고 친구들이 놀리지 않을 수도 있어'),
      assistant(
        'r5',
        '가능성을 열어 두셨네요.',
        balanced,
        InterventionStep.integration,
        credited: true,
      ),
      user('u13', '그런것같아요'),
      user('u15', '정리해주세요'),
    ];
    final record = CounselingSessionRecord.build(
      summary: const CounselingSessionSummary(
        sessionId: 's',
        interventionUsed: balanced,
      ),
      messages: messages,
    );
    expect(record.facts.coreThought, '말을 더듬어서 놀림감이 될 것 같아요');
    expect(record.evidenceMessageIds['core_thought'], 'u3');
    expect(record.evidenceMessageIds['alternative_thought'], 'u11');
    expect(record.evidenceMessageIds['alternative_thought_review'], 'r5');
    // 기법 답 자체가 생각의 형태여도 최초 걱정과 섞이지 않는다.
    final revised = [
      ...messages.take(8),
      user('alternative', '이번에는 괜찮을 것 같아요'),
    ];
    expect(
      UserThoughtExtractor.storedWorryThought(revised),
      '말을 더듬어서 놀림감이 될 것 같아요',
    );
  });

  test('동의만 있으면 핵심 생각을 만들지 않고 실제 걱정이 있으면 보존한다', () {
    for (final agreement in [
      '그런것같아요',
      '그런 것 같아요',
      '네, 그런 것 같아요',
      '그럴 것 같습니다',
      '그렇게 생각해요',
    ]) {
      expect(
        UserThoughtExtractor.storedWorryThought([user('u', agreement)]),
        isNull,
        reason: agreement,
      );
    }
    const explicit = '그런 것 같아요. 그래도 사람들이 나를 싫어할 것 같아요';
    expect(
      UserThoughtExtractor.storedWorryThought([user('u', explicit)]),
      '그래도 사람들이 나를 싫어할 것 같아요',
    );
  });

  test('상황만 말한 뒤 대안을 만들었더라도 핵심 생각은 추측하지 않는다', () {
    final record = CounselingSessionRecord.build(
      summary: const CounselingSessionSummary(
        sessionId: 's',
        interventionUsed: balanced,
      ),
      messages: [
        user('u0', '내일 회의가 있어요'),
        assistant('p', '다른 관점으로 보면요?', balanced, InterventionStep.prompt),
        user('u1', '잘 해낼 것 같아요'),
        assistant(
          'r',
          '직접 정리하셨네요.',
          balanced,
          InterventionStep.integration,
          credited: true,
        ),
      ],
    );
    expect(record.facts.coreThought, isNull);
    expect(record.evidenceMessageIds.containsKey('core_thought'), isFalse);
    expect(record.facts.alternativeThought, '잘 해낼 것 같아요');
  });

  test(
    'stored topic comes from this user conversation rather than an unrelated diary group',
    () {
      final record = CounselingSessionRecord.build(
        summary: const CounselingSessionSummary(
          sessionId: 's',
          concern: '다른 일기의 걱정 그룹',
        ),
        messages: [user('u0', worry)],
      );
      expect(record.mainConcern, worry);
      expect(record.evidenceMessageIds['main_concern'], 'u0');
      expect(record.evidenceMessageIds['core_thought'], 'u0');
    },
  );

  test(
    'alternative and latest technique outcome retain their distinct evidence in a multiturn session',
    () {
      final record = CounselingSessionRecord.build(
        summary: const CounselingSessionSummary(
          sessionId: 's',
          interventionUsed: later,
        ),
        messages: [
          user('u0', worry),
          assistant('p4', '다른 관점은 어떤가요?', balanced, InterventionStep.prompt),
          user('u4', '불안하지만 문을 잠근 기억이 있고 실제 위험과 같지는 않아요.'),
          assistant(
            'r4',
            '직접 다른 생각을 정리하셨네요.',
            balanced,
            InterventionStep.integration,
            credited: true,
          ),
          assistant(
            'p7',
            '이 행동에서 얻는 점은 무엇인가요?',
            later,
            InterventionStep.prompt,
          ),
          user('u7', '잘 모르겠어요.'),
          assistant(
            'r7',
            '지금은 잘 떠오르지 않는군요.',
            later,
            InterventionStep.integration,
            credited: false,
          ),
        ],
      );
      expect(record.interventionOutcome, 'acknowledged');
      expect(record.facts.alternativeThought, contains('문을 잠근 기억'));
      expect(record.evidenceMessageIds['alternative_thought'], 'u4');
      expect(record.evidenceMessageIds['alternative_thought_review'], 'r4');
      expect(record.evidenceMessageIds['intervention_used'], 'p7');
      expect(record.evidenceMessageIds['intervention_outcome'], 'r7');
      final previous = PreviousSession.fromJson({
        'session_id': 's',
        'week': 7,
        'completion_status': 'completed',
        'alternative_thought': record.facts.alternativeThought,
        'intervention_used': later,
        'intervention_outcome': record.interventionOutcome,
        'evidence_message_ids': record.evidenceMessageIds,
      });
      expect(previous.hasGroundedAlternative, isTrue);
    },
  );

  test(
    'neutral agreement is not stored as an alternative and an unanswered prompt has no outcome',
    () {
      final pending = CounselingSessionRecord.build(
        summary: const CounselingSessionSummary(
          sessionId: 's',
          interventionUsed: balanced,
        ),
        messages: [
          user('u0', worry),
          assistant('p4', '다른 관점은 어떤가요?', balanced, InterventionStep.prompt),
        ],
      );
      expect(pending.interventionOutcome, isNull);
      final neutral = CounselingSessionRecord.build(
        summary: const CounselingSessionSummary(
          sessionId: 's',
          interventionUsed: balanced,
        ),
        messages: [
          user('u0', worry),
          assistant('p4', '다른 관점은 어떤가요?', balanced, InterventionStep.prompt),
          user('u4', '네'),
          assistant(
            'r4',
            '말씀을 들었어요.',
            balanced,
            InterventionStep.integration,
            credited: false,
          ),
        ],
      );
      expect(neutral.facts.alternativeThought, isNull);
      expect(
        neutral.evidenceMessageIds.containsKey('alternative_thought'),
        isFalse,
      );
      final legacy = PreviousSession.fromJson({
        'session_id': 's',
        'alternative_thought': '네',
        'evidence_message_ids': {'alternative_thought': 'u4'},
      });
      expect(legacy.hasGroundedAlternative, isFalse);
    },
  );
}
