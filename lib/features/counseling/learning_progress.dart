import 'package:gad_app_team/data/counseling/cbt_knowledge_repository.dart';
import 'package:gad_app_team/data/counseling/counseling_models.dart';
import 'package:gad_app_team/data/counseling/user_thought_extractor.dart';

/// 프로그램 주차는 상한이다. 이번 대화에서 다룬 내용으로 다음 초점을 고른다.
class CounselingLearningProgress {
  final List<Map<String, Object?>> steps;
  final int? nextWeek;
  const CounselingLearningProgress(this.steps, this.nextWeek);

  static const _focus = [
    '불안이 생긴 상황과 감정·몸의 반응 이해',
    '상황, 생각, 감정·신체 반응·행동의 연결 살펴보기(ABC)',
    '불안을 키우는 생각과 도움이 되는 생각 구분',
    '자신에게 도움이 되는 대안적 생각 정리',
    '불안할 때 실제로 하는 행동과 회피 살펴보기',
    '행동이 당장과 나중에 미치는 결과 살펴보기',
    '행동으로 얻는 점과 잃는 점을 보고 다음 선택 정리',
  ];
  static const _appFacts = [
    'feature:relaxation',
    'feature:worry_record',
    'feature:treatment_program',
    'feature:relief_flow',
    'feature:treatment_program',
    'feature:treatment_program',
    'feature:treatment_program',
  ];
  static const _sources = [
    'week1_anxiety_mechanism_01',
    'week2_abc_model_01',
    'week3_overview_01',
    'week4_alternative_thought_01',
    'week5_confront_avoid_01',
    'week6_short_long_term_01',
    'week7_gain_lose_01',
  ];

  static CounselingLearningProgress build({
    required int currentWeek,
    required List<CounselingMessage> round,
    required String userMessage,
    required CbtKnowledgeRepository knowledge,
  }) {
    final users = [
      ...round.where((message) => message.isUser).map((m) => m.text),
      userMessage,
    ];
    final meaningful = users.where(UserThoughtExtractor.hasContent).toList();
    final hasSituation = meaningful.any(
      (text) =>
          RegExp(r'때|에서|하면|했|하다|가면|오면|나오|돌아|출근|퇴근').hasMatch(text) ||
          UserThoughtExtractor.voicesWorry(text),
    );
    final hasResponse = meaningful.any(
      (text) => RegExp(r'불안|걱정|두렵|무섭|긴장|답답|떨|두근|숨|피하|확인하').hasMatch(text),
    );
    final thought = UserThoughtExtractor.roundWorryThought([
      ...round,
      CounselingMessage(
        id: 'current',
        role: 'user',
        text: userMessage,
        createdAt: DateTime.now(),
      ),
    ]);
    var thoughtReviewed = false;
    for (var i = 0; i < round.length; i++) {
      final question = round[i];
      if (question.isUser ||
          !const {
            'evidence',
            'alternative',
            'probability',
          }.contains(question.dialogueGoalId)) {
        continue;
      }
      final answer =
          round.skip(i + 1).where((m) => m.isUser).firstOrNull?.text ??
          userMessage;
      if (UserThoughtExtractor.isContentfulContribution(answer)) {
        thoughtReviewed = true;
      }
    }
    final covered = <int>{
      if (hasSituation && hasResponse) 1,
      if (hasSituation && hasResponse && thought != null) 2,
      if (thought != null && thoughtReviewed) 3,
    };
    for (final message in round.where(
      (m) => !m.isUser && m.interventionStep == InterventionStep.integration,
    )) {
      for (var i = 3; i < _sources.length; i++) {
        if (message.referencedCbtIds.contains(_sources[i])) covered.add(i + 1);
      }
    }
    final steps = <Map<String, Object?>>[];
    int? next;
    for (var week = 1; week <= currentWeek.clamp(0, 7); week++) {
      final source = knowledge.getById(_sources[week - 1]);
      if (source == null) continue;
      final text = source.paragraphs.join(' ');
      steps.add({
        'week': week,
        'focus': _focus[week - 1],
        'source_id': source.id,
        'app_fact_id': _appFacts[week - 1],
        'guidance': text.length > 600 ? text.substring(0, 600) : text,
        'covered': covered.contains(week),
      });
      if (!covered.contains(week)) next ??= week;
    }
    return CounselingLearningProgress(steps, next);
  }
}
