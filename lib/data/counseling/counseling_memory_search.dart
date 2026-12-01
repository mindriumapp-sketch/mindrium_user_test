import 'previous_session.dart';
import 'transcript_history.dart';

class CounselingMemorySearchResult {
  final List<PreviousSession> sessions;
  final List<PreviousTranscript> transcripts;
  const CounselingMemorySearchResult({
    this.sessions = const [],
    this.transcripts = const [],
  });

  factory CounselingMemorySearchResult.fromJson(
    Map<String, dynamic> json,
  ) => CounselingMemorySearchResult(
    sessions:
        (json['sessions'] as List)
            .map(
              (item) => PreviousSession.fromJson(
                Map<String, dynamic>.from(item as Map),
              ),
            )
            .toList(),
    transcripts:
        (json['transcripts'] as List)
            .map(
              (item) => PreviousTranscript.fromJson(
                Map<String, dynamic>.from(item as Map),
              ),
            )
            .toList(),
  );
}
