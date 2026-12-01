import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/api/counseling_respond_api.dart';
import 'package:gad_app_team/data/api/counseling_sessions_api.dart';
import 'package:gad_app_team/data/counseling/counseling_models.dart';
import 'package:gad_app_team/data/counseling/episode_history.dart';
import 'package:gad_app_team/data/counseling/previous_session.dart';
import 'package:gad_app_team/data/counseling/transcript_history.dart';
import 'package:gad_app_team/data/counseling/counseling_memory_search.dart';
import 'package:gad_app_team/data/counseling/retrieval_summary.dart';
import 'package:gad_app_team/data/counseling/local_cbt_knowledge_repository.dart';
import 'package:gad_app_team/features/assistant/app_guide/local_app_guide_repository.dart';
import 'package:gad_app_team/features/counseling/counseling_harness.dart';
import 'package:gad_app_team/features/counseling/counseling_provider.dart';
import 'package:gad_app_team/features/counseling/llm_led/llm_led_contract.dart';
import 'package:gad_app_team/features/counseling/mock_llm_service.dart';
import 'package:gad_app_team/features/counseling/safety_gate.dart';

class Summaries implements CounselingSessionsApi {
  bool fail = false;
  final List<Map<String, dynamic>> records;
  Summaries(this.records);
  @override
  Future<List<Map<String, dynamic>>> listSessions({
    int limit = 5,
    String? completionStatus,
  }) async {
    if (fail) throw StateError('offline');
    return records;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class CaptureApi implements CounselingRespondApi {
  final bodies = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> respond(
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    bodies.add(body);
    throw StateError('use deterministic fallback');
  }
}

PreviousTranscript transcript({String id = 'past-raw'}) => PreviousTranscript(
  sessionId: id,
  lastMessageAt: DateTime.utc(2026, 11, 29),
  messages: const [
    PastTranscriptMessage(
      sequence: 0,
      role: 'user',
      text: '발표 중에 지도교수님 질문에 답하지 못할까 봐 걱정돼요.',
    ),
    PastTranscriptMessage(
      sequence: 1,
      role: 'assistant',
      text: '다음에는 비행기 여행도 연습해보면 좋겠어요.',
    ),
    PastTranscriptMessage(
      sequence: 2,
      role: 'user',
      text: '교수님 앞에서 목소리가 떨렸던 기억이 있어요.',
    ),
    PastTranscriptMessage(
      sequence: 3,
      role: 'assistant',
      text: '그때 어떤 생각이 들었는지 살펴볼까요?',
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LocalCbtKnowledgeRepository knowledge;
  late LocalAppGuideRepository guide;
  setUpAll(() async {
    Future<String> load(String path) => File(path).readAsString();
    knowledge = LocalCbtKnowledgeRepository(loadAsset: load);
    guide = LocalAppGuideRepository(loadAsset: load);
    await knowledge.initialize();
    await guide.initialize();
  });

  LlmLedContext context(
    String query, {
    EpisodeHistory episodes = EpisodeHistory.empty,
    List<CounselingMessage> messages = const [],
  }) {
    final session = CounselingSessionState(
      sessionId: 'current',
      currentWeek: 4,
    );
    session.messages.addAll(messages);
    session.userContext = MindriumCounselingContext(
      currentWeek: 4,
      episodes: episodes,
      transcripts: TranscriptHistory([transcript()]),
    );
    return LlmLedContext.build(
      requestId: 'test',
      session: session,
      userMessage: query,
      knowledge: knowledge,
      appGuide: guide,
    );
  }

  test(
    'summary and raw conversation facts are both supplied with distinct provenance',
    () {
      final result = context(
        '지난번 발표가 또 걱정돼요.',
        episodes: EpisodeHistory([
          PreviousSession(
            sessionId: 'summary',
            week: 4,
            completionStatus: 'completed',
            coreThought: '발표 평가가 걱정된다',
          ),
        ]),
      );
      final facts = (result.body['user_facts'] as List).cast<Map>();
      expect(facts.any((f) => f['id'] == 'session:summary'), isTrue);
      final raw = facts.singleWhere((f) => f['id'] == 'transcript:past-raw:0');
      expect(raw['text'], contains('지도교수님 질문'));
      expect(raw['text'], contains('사용자 발화:'));
      expect(raw['text'], contains('챗봇 응답(사용자 사실 아님)'));
      expect(raw['text'], contains('unknown'));
    },
  );

  test(
    'assistant suggestion never becomes user memory or resolved outcome',
    () {
      final history = TranscriptHistory([transcript()]);
      expect(history.relevant('비행기 여행이 걱정돼요.'), isEmpty);
      final result = context('지난번 발표 이야기를 기억해?');
      expect(result.recall!.fromTranscript, isTrue);
      expect(result.recall!.alternative, isNull);
      expect(result.recall!.sentence, contains('지도교수님 질문'));
      expect(result.recall!.sentence, isNot(contains('정리해 보셨죠')));
      expect(context('친구와 관계가 어색해요.').body['user_facts'], isEmpty);
    },
  );

  test(
    'general recall works and past-record opt-out suppresses raw context',
    () {
      expect(context('이전 상담 내용 기억나?').recall, isNotNull);
      final result = context(
        '발표가 걱정돼요.',
        messages: [
          CounselingMessage(
            id: 'opt-out',
            role: 'user',
            text: '과거 기록 언급하지 마',
            createdAt: DateTime.now(),
          ),
        ],
      );
      expect(
        (result.body['user_facts'] as List).where(
          (f) => f['kind'] == 'past_conversation',
        ),
        isEmpty,
      );
    },
  );

  test('nonadjacent messages are not paired after history truncation', () {
    final history = TranscriptHistory([
      PreviousTranscript(
        sessionId: 'gap',
        messages: const [
          PastTranscriptMessage(
            sequence: 0,
            role: 'user',
            text: '발표 때 목소리가 떨려요.',
          ),
          PastTranscriptMessage(
            sequence: 99,
            role: 'assistant',
            text: '다른 주제의 응답',
          ),
        ],
      ),
    ]);
    expect(history.relevant('발표가 걱정돼요.').single.assistantText, isNull);
  });

  test(
    'raw history loads even if summary API fails, excludes current session, and survives context refresh',
    () async {
      final summaries = Summaries([])..fail = true;
      final api = CaptureApi();
      var loads = 0;
      final provider = CounselingProvider(
        sessionId: 'current',
        currentWeek: 4,
        knowledgeRepository: knowledge,
        appGuideRepository: guide,
        sessionsApi: summaries,
        llmLedApi: api,
        loadTranscripts: () async {
          loads++;
          return [transcript(), transcript(id: 'current')];
        },
        harness: CounselingHarness.deterministic(
          llm: MockLlmService(),
          safetyGate: const KeywordSafetyGate(),
          knowledgeRepository: knowledge,
        ),
      );
      await provider.initialize();
      expect(provider.userContext!.episodes.isEmpty, isTrue);
      expect(provider.userContext!.transcripts.transcripts.length, 1);
      await provider.refreshContext();
      await provider.sendMessage('지난번 발표 질문이 또 걱정돼요.');
      expect(
        (api.bodies.last['user_facts'] as List).any(
          (f) => f['id'] == 'transcript:past-raw:0',
        ),
        isTrue,
      );
      final fallback = const RetrievalSummaryBuilder().build(
        userMessage: '발표가 걱정돼요.',
        context: provider.userContext,
      );
      expect(fallback.previousTranscriptUtterance, contains('지도교수님'));
      expect(fallback.hasPreviousSessionReference, isFalse);
      expect(fallback.provenanceIds, contains('transcript:past-raw:0'));
      await provider.sendMessage('교수님 앞에서 떨릴까 봐 걱정돼요.');
      expect(loads, 1);
      provider.dispose();
    },
  );

  test(
    'raw API failure does not discard the existing session summary',
    () async {
      final summaries = Summaries([
        {
          'session_id': 'summary',
          'week': 4,
          'completion_status': 'completed',
          'core_thought': '발표 평가가 걱정된다',
        },
      ]);
      final provider = CounselingProvider(
        currentWeek: 4,
        knowledgeRepository: knowledge,
        appGuideRepository: guide,
        sessionsApi: summaries,
        loadTranscripts: () async => throw StateError('offline'),
        harness: CounselingHarness.deterministic(
          llm: MockLlmService(),
          safetyGate: const KeywordSafetyGate(),
          knowledgeRepository: knowledge,
        ),
      );
      await provider.initialize();
      expect(provider.previousSession!.sessionId, 'summary');
      expect(provider.userContext!.transcripts.isEmpty, isTrue);
      provider.dispose();
    },
  );
  test(
    'older search matches are offered even outside the recent ten and repeated topics are cached',
    () async {
      final now = DateTime.utc(2026, 11, 30);
      final recent = [
        for (var i = 0; i < 12; i++)
          {
            'session_id': 'new-$i',
            'week': 4,
            'completion_status': 'completed',
            'core_thought': '친구 관계가 걱정돼요.',
            'ended_at': now.subtract(Duration(days: i)).toIso8601String(),
          },
      ];
      final ancient = PreviousTranscript(
        sessionId: 'ancient',
        lastMessageAt: DateTime.utc(2020),
        messages: const [
          PastTranscriptMessage(
            sequence: 30,
            role: 'user',
            text: '지도교수님이 학회에서 질문하실까 봐 걱정돼요.',
          ),
          PastTranscriptMessage(
            sequence: 31,
            role: 'assistant',
            text: '그때 어떤 생각이 떠오르나요?',
          ),
        ],
      );
      final oldSummary = PreviousSession(
        sessionId: 'old-summary',
        week: 1,
        completionStatus: 'completed',
        coreThought: '지도교수님이 학회에서 평가하실 것 같아요.',
        endedAt: DateTime.utc(2020),
      );
      var searches = 0;
      final api = CaptureApi();
      final provider = CounselingProvider(
        sessionId: 'current',
        currentWeek: 4,
        knowledgeRepository: knowledge,
        appGuideRepository: guide,
        sessionsApi: Summaries(recent),
        llmLedApi: api,
        loadTranscripts: () async => [],
        searchMemory: (query) async {
          searches++;
          return CounselingMemorySearchResult(
            sessions: [oldSummary],
            transcripts: [ancient, transcript(id: 'current')],
          );
        },
        harness: CounselingHarness.deterministic(
          llm: MockLlmService(),
          safetyGate: const KeywordSafetyGate(),
          knowledgeRepository: knowledge,
        ),
      );
      await provider.initialize();
      await provider.sendMessage('지도교수님 학회가 걱정돼요.');
      final offered =
          (api.bodies.last['user_facts'] as List).map((f) => f['id']).toSet();
      expect(offered, contains('session:old-summary'));
      expect(offered, contains('transcript:ancient:30'));
      expect(
        provider.userContext!.transcripts.transcripts.any(
          (r) => r.sessionId == 'current',
        ),
        isFalse,
      );
      await provider.sendMessage('지도교수님 학회가 걱정돼요.');
      expect(searches, 1);
      await provider.sendMessage('작성한 일기를 어떻게 확인해?');
      expect(searches, 1);
      provider.dispose();
    },
  );

  test(
    'failed searches retain recent memory and are retried on the next turn',
    () async {
      var calls = 0;
      final provider = CounselingProvider(
        currentWeek: 4,
        knowledgeRepository: knowledge,
        appGuideRepository: guide,
        loadTranscripts: () async => [transcript()],
        searchMemory: (query) async {
          calls++;
          throw StateError('offline');
        },
        harness: CounselingHarness.deterministic(
          llm: MockLlmService(),
          safetyGate: const KeywordSafetyGate(),
          knowledgeRepository: knowledge,
        ),
      );
      await provider.initialize();
      await provider.sendMessage('발표가 걱정돼요.');
      expect(
        provider.userContext!.transcripts.transcripts.single.sessionId,
        'past-raw',
      );
      await provider.sendMessage('발표가 걱정돼요.');
      expect(calls, 2);
      await provider.sendMessage('과거 기록 언급하지 마');
      await provider.sendMessage('발표가 걱정돼요.');
      expect(calls, 2);
      provider.dispose();
    },
  );

  test(
    'search excerpts merge without losing existing messages or known completion status',
    () {
      final original = transcript();
      final merged = TranscriptHistory([original]).merge([
        PreviousTranscript(
          sessionId: original.sessionId,
          messages: [original.messages[0], original.messages[1]],
        ),
      ]);
      expect(merged.transcripts.single.messages.length, 4);
      expect(
        merged.relevant('교수님 앞에서 떨려요.').any((e) => e.userMessage.sequence == 2),
        isTrue,
      );
    },
  );

  test('recalled older credited summary remains in the offered fact IDs', () {
    final result = context(
      '지난번 발표가 걱정돼요.',
      episodes: EpisodeHistory([
        for (var i = 0; i < 6; i++)
          PreviousSession(
            sessionId: 'recent-$i',
            week: 4,
            completionStatus: 'completed',
            coreThought: '발표가 걱정돼요.',
            endedAt: DateTime.utc(2026, 11, 30 - i),
          ),
        PreviousSession(
          sessionId: 'old-credited',
          week: 4,
          completionStatus: 'completed',
          coreThought: '발표가 걱정돼요.',
          alternativeThought: '완벽하지 않아도 괜찮아요.',
          interventionOutcome: 'credited',
          endedAt: DateTime.utc(2020),
        ),
      ]),
    );
    expect(result.recall!.factId, 'session:old-credited');
    expect(result.userFactIds, contains(result.recall!.factId));
  });
}
