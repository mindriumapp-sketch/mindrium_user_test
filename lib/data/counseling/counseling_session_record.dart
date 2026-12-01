import 'counseling_models.dart';
import 'counseling_session_summary.dart';
import 'episode_history.dart';
import 'user_thought_extractor.dart';

/// 원문과 메시지 메타데이터로만 만든 저장 값. AI가 새 요약 문장을 생성하지 않는다.
class CounselingSessionRecord {
  final CounselingSessionSummary summary;
  final EpisodeFacts facts;
  final String? interventionOutcome;
  final Map<String, String> evidenceMessageIds;

  const CounselingSessionRecord._({
    required this.summary,
    required this.facts,
    required this.interventionOutcome,
    required this.evidenceMessageIds,
  });

  factory CounselingSessionRecord.build({
    required CounselingSessionSummary summary,
    required List<CounselingMessage> messages,
  }) {
    final facts = EpisodeFacts.fromMessages(messages);
    final used = summary.interventionUsed;
    final integration =
        used == null
            ? null
            : messages.reversed
                .where(
                  (m) =>
                      !m.isUser &&
                      m.interventionCredited != null &&
                      m.referencedCbtIds.contains(used),
                )
                .firstOrNull;
    final prompt =
        used == null
            ? null
            : messages.reversed
                .where(
                  (m) =>
                      !m.isUser &&
                      m.interventionStep == InterventionStep.prompt &&
                      m.referencedCbtIds.contains(used),
                )
                .firstOrNull;
    final evidence = <String, String>{};
    for (final entry
        in {
          'main_concern': facts.mainConcern,
          'core_thought': facts.coreThought,
        }.entries) {
      if (entry.value == null) continue;
      final source =
          messages
              .where(
                (m) =>
                    m.isUser &&
                    (m.text.trim().contains(entry.value!) ||
                        UserThoughtExtractor.thoughtSentence(m.text.trim()) ==
                            entry.value),
              )
              .firstOrNull;
      if (source != null) evidence[entry.key] = source.id;
    }
    if (facts.alternativeThought != null) {
      for (var i = 0; i < messages.length; i++) {
        final m = messages[i];
        if (m.isUser ||
            m.interventionCredited != true ||
            !m.referencedCbtIds.contains('week4_alternative_thought_01')) {
          continue;
        }
        final answer = messages.take(i).where((m) => m.isUser).lastOrNull;
        if (answer?.text.trim() == facts.alternativeThought) {
          evidence['alternative_thought'] = answer!.id;
          evidence['alternative_thought_review'] = m.id;
          break;
        }
      }
    }
    if (prompt != null) evidence['intervention_used'] = prompt.id;
    if (integration != null) evidence['intervention_outcome'] = integration.id;
    return CounselingSessionRecord._(
      summary: summary,
      facts: facts,
      evidenceMessageIds: evidence,
      interventionOutcome:
          integration == null
              ? null
              : integration.interventionCredited!
              ? 'credited'
              : 'acknowledged',
    );
  }

  /// 일기의 그룹 이름이 아니라 이번 대화에서 사용자가 직접 말한 첫 주제다.
  String? get mainConcern => facts.mainConcern;
}
