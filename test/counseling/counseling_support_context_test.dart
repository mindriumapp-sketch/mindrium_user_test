import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/counseling/local_cbt_knowledge_repository.dart';
import 'package:gad_app_team/features/assistant/app_guide/local_app_guide_repository.dart';
import 'package:gad_app_team/features/counseling/counseling_harness.dart';
import 'package:gad_app_team/features/counseling/counseling_support_context.dart';
import 'package:gad_app_team/features/counseling/intervention_registry.dart';
import 'package:gad_app_team/features/counseling/llm_led/llm_led_contract.dart';

void main() {
  late LocalCbtKnowledgeRepository knowledge;
  late LocalAppGuideRepository guide;
  setUpAll(() async {
    knowledge = LocalCbtKnowledgeRepository(
      loadAsset: (path) => File(path).readAsString(),
    );
    guide = LocalAppGuideRepository(
      loadAsset: (path) => File(path).readAsString(),
    );
    await knowledge.initialize();
    await guide.initialize();
  });
  List<Map<String, Object>> support(int week, String text) =>
      CounselingSupportContext.build(
        knowledge: knowledge,
        currentWeek: week,
        userMessage: text,
        recentMessages: [],
      );

  test('보충 자료도 manifest와 원문 경로를 따라 읽을 수 있다', () {
    final manifest = jsonDecode(
      File(LocalCbtKnowledgeRepository.manifestPath).readAsStringSync(),
    );
    expect(knowledge.allIds.length, manifest['total_items']);
    for (final id in knowledge.allIds) {
      final item = knowledge.getById(id)!;
      expect(
        File(item.source.split('#').first).existsSync(),
        isTrue,
        reason: id,
      );
      if (!item.tags.contains('counseling_support')) continue;
      expect(item.type, 'education');
      expect(item.retrievalCues, isNotEmpty);
    }
  });

  test('관련된 자료만 제한해서 보내며 미래 주차는 제외한다', () {
    final early = support(1, '실제로 놀렸어요. 대안 문장을 어떻게 바꿔야 할지 모르겠어요');
    expect(early.map((s) => s['id']), contains('common_stuck_response_01'));
    expect(early.every((s) => (s['week'] as int) <= 1), isTrue);
    final learned = support(4, '실제로 놀렸어요. 대안 문장을 어떻게 바꿔야 할지 모르겠어요');
    expect(
      learned.map((s) => s['id']),
      contains('week4_balanced_thought_limits_01'),
    );
    expect(learned.length, lessThanOrEqualTo(4));
    expect(
      learned.every((s) => (s['guidance'] as String).length <= 900),
      isTrue,
    );
    expect(support(7, 'zzzzqqqq').map((s) => s['id']), [
      CounselingSupportContext.boundaryId,
    ]);
    expect(support(4, '실제로 놀렸어요'), support(4, '실제로 놀렸어요'));
  });

  test('보충 설명이 기법 승인을 늘리거나 일반 검색을 밀어내지 않는다', () {
    for (final result in knowledge.search(
      query: '불안 생각 회피 계획',
      week: 7,
      limit: 100,
    )) {
      expect(result.tags, isNot(contains('counseling_support')));
    }
    final context = LlmLedContext.build(
      requestId: 'support-test',
      session: CounselingSessionState(sessionId: 's', currentWeek: 7),
      userMessage: '계속 확인해도 확실하지 않아서 걱정돼요',
      knowledge: knowledge,
      appGuide: guide,
    );
    final guidance =
        (context.body['progress'] as Map)['counseling_guidance'] as List;
    expect(guidance.map((s) => s['id']), contains('common_uncertainty_01'));
    for (final card in guidance) {
      expect(context.techniqueIds, isNot(contains(card['id'])));
      expect(context.userFactIds, isNot(contains(card['id'])));
    }
    expect(
      context.techniqueIds,
      const ApprovedInterventionRegistry()
          .policiesUpTo(7)
          .map((p) => p.requiredId)
          .toSet(),
    );
    final technique = (context.body['techniques'] as List).firstWhere(
      (t) => t['id'] == 'week7_gain_lose_01',
    );
    expect(technique['question_guide'], contains('장기적으로'));
    expect(technique['question_guide'], contains('목록에 추가'));
  });

  test('약물·신체 안전 보장과 잘못된 주차 안내를 상담 자료에서 정리한다', () {
    expect(
      knowledge.getById('week1_treatment_options_02')!.paragraphs.join(' '),
      contains('시작·중단·종류·용량을 정하지 않습니다'),
    );
    expect(
      knowledge.getById('week1_anxiety_mechanism_03')!.paragraphs.join(' '),
      isNot(contains('아무리 강한 불안 반응도')),
    );
    expect(
      knowledge.getById('week8_roadmap_01')!.paragraphs.last,
      contains('실천 점검'),
    );
    final glossary = jsonDecode(
      File('assets/counseling/glossary.json').readAsStringSync(),
    );
    final reconstruction = (glossary['terms'] as List).firstWhere(
      (t) => t['term_id'] == 'cognitive_restructuring',
    );
    expect(reconstruction['aliases'], isNot(contains('인지왜곡')));
  });
}
