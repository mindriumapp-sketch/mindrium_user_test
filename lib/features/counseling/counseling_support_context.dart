import 'package:gad_app_team/data/counseling/cbt_knowledge_repository.dart';
import 'package:gad_app_team/data/counseling/counseling_models.dart';

/// 사용자 사실이나 새 기법이 아닌, 현재 대화를 돕는 읽기 전용 참고 자료.
class CounselingSupportContext {
  static const boundaryId = 'common_conversation_boundaries_01';

  static List<Map<String, Object>> build({
    required CbtKnowledgeRepository knowledge,
    required int currentWeek,
    required String userMessage,
    required List<CounselingMessage> recentMessages,
  }) {
    String normalize(String text) =>
        text.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final query = normalize(
      [
        ...recentMessages
            .where((m) => m.isUser)
            .toList()
            .reversed
            .take(2)
            .map((m) => m.text),
        userMessage,
      ].join(' '),
    );
    bool eligible(CbtKnowledgeItem item) =>
        item.week <= currentWeek &&
        item.type == 'education' &&
        item.conversationalGuidanceAvailable &&
        item.tags.contains('counseling_support');
    final selected = <CbtKnowledgeItem>[];
    final boundary = knowledge.getById(boundaryId);
    if (boundary != null && eligible(boundary)) selected.add(boundary);
    final ranked = <(CbtKnowledgeItem, int)>[];
    for (var week = 0; week <= currentWeek.clamp(0, 8); week++) {
      for (final item in knowledge.getByWeek(week)) {
        if (!eligible(item) || item.id == boundaryId) continue;
        final score = item.retrievalCues
            .where((cue) => query.contains(normalize(cue)))
            .fold(0, (sum, cue) => sum + normalize(cue).length);
        if (score > 0) ranked.add((item, score));
      }
    }
    ranked.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      return byScore != 0 ? byScore : a.$1.id.compareTo(b.$1.id);
    });
    selected.addAll(ranked.take(4 - selected.length).map((entry) => entry.$1));
    return [
      for (final item in selected)
        {
          'id': item.id,
          'week': item.week,
          'title': item.title,
          'guidance':
              item.paragraphs.join('\n').length <= 900
                  ? item.paragraphs.join('\n')
                  : item.paragraphs.join('\n').substring(0, 900),
        },
    ];
  }
}
