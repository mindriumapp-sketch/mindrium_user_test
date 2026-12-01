import 'episode_history.dart';
import 'user_thought_extractor.dart';

class PastTranscriptMessage {
  final int sequence;
  final String role;
  final String text;

  const PastTranscriptMessage({
    required this.sequence,
    required this.role,
    required this.text,
  });

  factory PastTranscriptMessage.fromJson(Map<String, dynamic> json) =>
      PastTranscriptMessage(
        sequence: (json['sequence'] as num).toInt(),
        role: json['role'] as String,
        text: json['text'] as String,
      );
}

class PreviousTranscript {
  final String sessionId;
  final String completionStatus;
  final DateTime? lastMessageAt;
  final List<PastTranscriptMessage> messages;

  const PreviousTranscript({
    required this.sessionId,
    this.completionStatus = 'unknown',
    this.lastMessageAt,
    required this.messages,
  });

  factory PreviousTranscript.fromJson(Map<String, dynamic> json) =>
      PreviousTranscript(
        sessionId: json['session_id'] as String,
        completionStatus: json['completion_status'] as String? ?? 'unknown',
        lastMessageAt: DateTime.tryParse('${json['last_message_at']}'),
        messages:
            (json['messages'] as List)
                .map(
                  (m) => PastTranscriptMessage.fromJson(
                    Map<String, dynamic>.from(m as Map),
                  ),
                )
                .toList(),
      );
}

/// 사용자 원문과 바로 다음 챗봇 응답. 챗봇의 제안을 사용자 사실로 승격하지 않는다.
class TranscriptExcerpt {
  final PreviousTranscript transcript;
  final PastTranscriptMessage userMessage;
  final String? assistantText;
  final int score;
  const TranscriptExcerpt({
    required this.transcript,
    required this.userMessage,
    this.assistantText,
    required this.score,
  });
  String get factId =>
      'transcript:${transcript.sessionId}:${userMessage.sequence}';

  String get factText {
    String clip(String text, int n) =>
        text.length <= n ? text : text.substring(0, n);
    return '이전 세션(${transcript.completionStatus}) 사용자 발화: ${clip(userMessage.text, 500)}'
        '${assistantText == null ? '' : ' / 당시 챗봇 응답(사용자 사실 아님): ${clip(assistantText!, 280)}'}';
  }
}

class TranscriptHistory {
  final List<PreviousTranscript> transcripts;
  const TranscriptHistory(this.transcripts);
  static const empty = TranscriptHistory([]);
  bool get isEmpty => transcripts.isEmpty;

  static final pastCue = RegExp(
    r'예전|지난번|저번|이전|그때|전에도|전에\s*(했던|말한|한|했)|지난\s*(상담|대화)|기억',
  );
  static const _genericTopics = {
    '상담',
    '대화',
    '기억',
    '말했',
    '이야',
    '내용',
    '우리',
    '무슨',
    '어떤',
    '했었',
    '저번',
    '지난',
    '언제',
    '말한',
    '이전',
    '그때',
    '했던',
    '뭐라',
    '말씀',
    '나눈',
    '다뤘',
  };

  static Set<String> queryTopics(String query) =>
      EpisodeHistory.topicKeys(query).difference(_genericTopics);

  TranscriptHistory merge(List<PreviousTranscript> incoming) {
    final records = {
      for (final record in transcripts) record.sessionId: record,
    };
    for (final record in incoming) {
      final old = records[record.sessionId];
      final messages = {
        for (final message in old?.messages ?? const <PastTranscriptMessage>[])
          message.sequence: message,
      };
      for (final message in record.messages) {
        messages[message.sequence] = message;
      }
      final sorted =
          messages.values.toList()
            ..sort((a, b) => a.sequence.compareTo(b.sequence));
      records[record.sessionId] = PreviousTranscript(
        sessionId: record.sessionId,
        completionStatus:
            record.completionStatus == 'unknown'
                ? old?.completionStatus ?? 'unknown'
                : record.completionStatus,
        lastMessageAt: record.lastMessageAt ?? old?.lastMessageAt,
        messages: sorted,
      );
    }
    final order = {
      ...incoming.map((record) => record.sessionId),
      ...transcripts.map((record) => record.sessionId),
    };
    return TranscriptHistory(order.take(50).map((id) => records[id]!).toList());
  }

  List<TranscriptExcerpt> relevant(String query, {int limit = 3}) {
    final topics = queryTopics(query);
    final recallAny = pastCue.hasMatch(query) && topics.isEmpty;
    final candidates = <TranscriptExcerpt>[];
    for (final transcript in transcripts) {
      final messages = transcript.messages;
      for (var i = 0; i < messages.length; i++) {
        final m = messages[i];
        if (m.role != 'user' ||
            !UserThoughtExtractor.isContentfulContribution(m.text)) {
          continue;
        }
        final overlap =
            topics.intersection(EpisodeHistory.topicKeys(m.text)).length;
        if (overlap == 0 && !recallAny) continue;
        candidates.add(
          TranscriptExcerpt(
            transcript: transcript,
            userMessage: m,
            assistantText:
                i + 1 < messages.length &&
                        messages[i + 1].sequence == m.sequence + 1 &&
                        messages[i + 1].role == 'assistant'
                    ? messages[i + 1].text
                    : null,
            score: overlap,
          ),
        );
      }
    }
    candidates.sort((a, b) {
      final score = b.score.compareTo(a.score);
      if (score != 0) return score;
      final date = (b.transcript.lastMessageAt ?? DateTime(1970)).compareTo(
        a.transcript.lastMessageAt ?? DateTime(1970),
      );
      if (date != 0) return date;
      return a.userMessage.sequence.compareTo(b.userMessage.sequence);
    });
    return candidates.take(limit).toList();
  }
}
