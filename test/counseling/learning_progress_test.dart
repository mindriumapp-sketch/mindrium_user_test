import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/counseling/counseling_models.dart';
import 'package:gad_app_team/data/counseling/local_cbt_knowledge_repository.dart';
import 'package:gad_app_team/features/assistant/app_guide/local_app_guide_repository.dart';
import 'package:gad_app_team/features/counseling/counseling_harness.dart';
import 'package:gad_app_team/features/counseling/intervention_registry.dart';
import 'package:gad_app_team/features/counseling/llm_led/llm_led_contract.dart';

CounselingMessage u(String text) => CounselingMessage(
  id: 'u-$text',
  role: 'user',
  text: text,
  createdAt: DateTime(2026),
);
CounselingMessage a(
  String text, {
  String? goal,
  String? cbt,
  InterventionStep? step,
  InteractionRepairReason? repair,
}) => CounselingMessage(
  id: 'a-$text',
  role: 'assistant',
  text: text,
  createdAt: DateTime(2026),
  dialogueGoalId: goal,
  referencedCbtIds: cbt == null ? [] : [cbt],
  interventionStep: step,
  interactionRepairReason: repair,
);

void main() {
  late LocalCbtKnowledgeRepository knowledge;
  late LocalAppGuideRepository guide;
  setUpAll(() async {
    Future<String> load(String path) => File(path).readAsString();
    knowledge = LocalCbtKnowledgeRepository(loadAsset: load);
    guide = LocalAppGuideRepository(loadAsset: load);
    await knowledge.initialize();
    await guide.initialize();
  });
  LlmLedContext ctx(int week, List<CounselingMessage> messages, String query) =>
      LlmLedContext.build(
        requestId: 'test',
        session: CounselingSessionState(
          sessionId: 'test',
          currentWeek: week,
          messages: messages,
        ),
        userMessage: query,
        knowledge: knowledge,
        appGuide: guide,
      );
  LlmLedOutput prompt(String id, {String step = 'prompt'}) =>
      LlmLedOutput.tryParse({
        'domain': 'counseling',
        'dialogue_moves': ['intervention_question'],
        'intervention': {'id': id, 'step': step},
        'used_user_fact_ids': [],
        'used_app_fact_ids': [],
        'definition_id': null,
        'session_action': 'continue',
        'statement': '말씀하신 상황을 함께 살펴볼게요.',
        'question': '어떤 점이 떠오르시나요?',
      })!;

  test(
    'learning path includes only learned weeks and never targets current week by default',
    () {
      for (var week = 1; week <= 8; week++) {
        final c = ctx(week, [], '요즘 불안해요.');
        final p = c.body['progress'] as Map;
        final path = p['learning_path'] as List;
        expect(path.map((s) => s['week']), [
          for (var i = 1; i <= week.clamp(1, 7); i++) i,
        ]);
        expect(p['next_learning_week'], 1);
        for (final step in path) {
          expect(c.appFactIds, contains(step['app_fact_id']));
        }
        for (final id in c.techniqueIds) {
          expect(
            const ApprovedInterventionRegistry().policyForItemId(id)!.week,
            lessThanOrEqualTo(week),
          );
        }
      }
    },
  );

  test(
    'known foundation is skipped and approved techniques advance in order',
    () {
      final messages = [
        u('외출했을 때 집 문을 안 잠갔을까 봐 불안해요.'),
        a('그 생각과 관련해 확인한 사실은 무엇인가요?', goal: 'evidence'),
        u('문이 열려서 문제가 생기면 모두 제 잘못일 것 같아요.'),
      ];
      var c = ctx(7, messages, '문을 잠근 기억은 있고 실제로 열린 적은 없어요.');
      var p = c.body['progress'] as Map;
      expect(
        (p['learning_path'] as List).take(3).every((s) => s['covered'] == true),
        isTrue,
      );
      expect(p['next_learning_week'], 4);
      expect(c.nextInterventionId, 'week4_alternative_thought_01');
      expect(
        LlmLedValidator.validate(prompt('week7_gain_lose_01'), c),
        contains('intervention_out_of_sequence'),
      );
      for (var week = 4; week <= 7; week++) {
        final id =
            const ApprovedInterventionRegistry()
                .policyForWeek(week)!
                .requiredId;
        messages.addAll([
          a('이 부분을 함께 살펴볼까요?', cbt: id, step: InterventionStep.prompt),
          u('다른 가능성도 있고, 불안해도 집에 계속 머물 필요는 없겠어요.'),
          a('직접 생각을 정리해 주셨네요.', cbt: id, step: InterventionStep.integration),
        ]);
        c = ctx(7, messages, '불안하면 외출을 피하고 집에만 있게 돼요.');
        p = c.body['progress'] as Map;
        if (week < 7) {
          expect(
            c.nextInterventionId,
            const ApprovedInterventionRegistry()
                .policyForWeek(week + 1)!
                .requiredId,
          );
          expect(p['next_learning_week'], week + 1);
        } else {
          expect(c.nextInterventionId, isNull);
          expect(p['intervention_available'], isFalse);
        }
      }
    },
  );

  test(
    'a pending earlier technique survives repair and cannot be replaced by a later one',
    () {
      final c = ctx(7, [
        u('집 문이 열려 있으면 큰일 날 것 같아 불안해요.'),
        a(
          '다른 생각으로 본다면 어떤 문장이 될까요?',
          cbt: 'week4_alternative_thought_01',
          step: InterventionStep.prompt,
        ),
        u('질문이 무슨 뜻인가요?'),
        a(
          '조금 쉽게 다시 말씀드릴게요.',
          repair: InteractionRepairReason.assistantNotUnderstood,
        ),
      ], '조금 이해가 됐어요.');
      expect(c.pendingInterventionId, 'week4_alternative_thought_01');
      expect(c.nextInterventionId, c.pendingInterventionId);
      expect(
        LlmLedValidator.validate(prompt('week6_short_long_term_01'), c),
        contains('intervention_out_of_sequence'),
      );
      expect(
        LlmLedValidator.validate(
          prompt('week5_confront_avoid_01', step: 'integration'),
          c,
        ),
        contains('integration_without_matching_prompt'),
      );
    },
  );
}
