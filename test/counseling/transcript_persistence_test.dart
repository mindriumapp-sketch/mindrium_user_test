import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gad_app_team/data/api/api_client.dart';
import 'package:gad_app_team/data/api/counseling_transcript_api.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';
import 'package:gad_app_team/data/counseling/counseling_models.dart';
import 'package:gad_app_team/data/counseling/local_cbt_knowledge_repository.dart';
import 'package:gad_app_team/features/counseling/counseling_harness.dart';
import 'package:gad_app_team/features/counseling/counseling_provider.dart';
import 'package:gad_app_team/features/counseling/mock_llm_service.dart';
import 'package:gad_app_team/features/counseling/safety_gate.dart';

class Tokens extends TokenStorage {
  String owner = 'user-a';
  @override
  Future<String?> get access async =>
      'header.${base64Url.encode(utf8.encode(jsonEncode({'sub': '${owner}_mongo'})))}.signature';
}

class Adapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  bool fail = false;
  Completer<void>? gate;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    if (options.path == '/counseling-sessions/memory/search') {
      return ResponseBody.fromString('{"sessions":[],"transcripts":[]}', 200,
        headers: {Headers.contentTypeHeader: ['application/json']});
    }
    if (options.path == '/counseling-sessions/transcripts') {
      return ResponseBody.fromString('[]', 200,
        headers: {Headers.contentTypeHeader: ['application/json']});
    }
    if (options.path == '/users/me') {
      final token =
          (options.headers['Authorization'] as String).split(' ').last;
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[1]))),
      );
      final owner = (payload['sub'] as String).replaceFirst('_mongo', '');
      return ResponseBody.fromString(
        jsonEncode({'user_id': owner}),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    requests.add(options);
    if (gate != null) await gate!.future;
    if (fail) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    return ResponseBody.fromString(
      '{"accepted":1}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

CounselingMessage message(String id, String role) => CounselingMessage(
  id: id,
  role: role,
  text: '$role 원문',
  createdAt: DateTime.utc(2026, 11, 30),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Tokens tokens;
  late Adapter adapter;
  late ApiClient client;
  late CounselingTranscriptApi api;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tokens = Tokens();
    adapter = Adapter();
    client = ApiClient(tokens: tokens, baseUrl: 'http://127.0.0.1:8090');
    client.dio.httpClientAdapter = adapter;
    api = CounselingTranscriptApi(
      client,
      userId: 'user-a',
      retryDelay: Duration.zero,
    );
  });

  test(
    'failed upload survives a new API instance and retains session IDs',
    () async {
      adapter.fail = true;
      await api.save(
        sessionId: 'old',
        week: 4,
        messages: [message('greeting', 'assistant'), message('u1', 'user')],
      );
      expect(adapter.requests.length, 3);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('counseling_outbox:${client.baseUrl}:user-a'),
        contains('user 원문'),
      );
      adapter.fail = false;
      adapter.requests.clear();
      final reopened = CounselingTranscriptApi(client, userId: 'user-a');
      await reopened.save(
        sessionId: 'new',
        week: 4,
        messages: [message('new-user', 'user')],
      );
      expect(
        adapter.requests.map((r) => r.path),
        containsAll([
          '/counseling-sessions/old/transcript',
          '/counseling-sessions/new/transcript',
        ]),
      );
      final old = adapter.requests.first.data as Map;
      expect((old['messages'] as List).map((m) => m['role']), ['user']);
      expect(
        prefs.getString('counseling_outbox:${client.baseUrl}:user-a'),
        '{}',
      );
    },
  );

  test(
    'new text is stored locally while the preceding upload is blocked',
    () async {
      final gate = Completer<void>();
      adapter.gate = gate;
      final first = api.save(
        sessionId: 's',
        week: 4,
        messages: [message('u', 'user')],
      );
      while (adapter.requests.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      final second = api.save(
        sessionId: 's',
        week: 4,
        messages: [message('u', 'user'), message('a', 'assistant')],
      );
      final prefs = await SharedPreferences.getInstance();
      for (
        var i = 0;
        i < 20 &&
            !(prefs.getString('counseling_outbox:${client.baseUrl}:user-a') ??
                    '')
                .contains('assistant 원문');
        i++
      ) {
        await Future<void>.delayed(Duration.zero);
        if ((prefs.getString('counseling_outbox:${client.baseUrl}:user-a') ??
                '')
            .contains('assistant 원문')) {
          break;
        }
      }
      expect(
        prefs.getString('counseling_outbox:${client.baseUrl}:user-a'),
        contains('assistant 원문'),
      );
      gate.complete();
      await Future.wait([first, second]);
      expect((adapter.requests.last.data['messages'] as List).length, 2);
      expect(
        prefs.getString('counseling_outbox:${client.baseUrl}:user-a'),
        '{}',
      );
    },
  );

  test(
    'switching accounts never uploads the previous account transcript',
    () async {
      tokens.owner = 'user-b';
      await api.save(sessionId: 's', week: 4, messages: [message('u', 'user')]);
      expect(adapter.requests, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('counseling_outbox:${client.baseUrl}:user-a'),
        contains('user 원문'),
      );
    },
  );

  test(
    'provider starts on first user and accumulates multiple turns per session',
    () async {
      final repository = LocalCbtKnowledgeRepository(
        loadAsset: (path) => File(path).readAsString(),
      );
      final provider = CounselingProvider(
        knowledgeRepository: repository,
        currentWeek: 4,
        sessionId: 'original-session',
        transcriptApi: api,
        harness: CounselingHarness.deterministic(
          llm: MockLlmService(),
          safetyGate: const KeywordSafetyGate(),
          knowledgeRepository: repository,
        ),
      );
      await provider.initialize();
      await provider.finalizeIfIncomplete();
      expect(adapter.requests, isEmpty);
      await provider.sendMessage('발표 때 실수할까 봐 걱정돼요.');
      await provider.sendMessage('말이 막히면 사람들이 평가할 것 같아요.');
      await provider.finalizeIfIncomplete();
      final original =
          adapter.requests
                  .where((r) => r.path.contains('original-session'))
                  .last
                  .data
              as Map;
      final messages = original['messages'] as List;
      expect(messages.map((m) => m['role']), [
        'user',
        'assistant',
        'user',
        'assistant',
      ]);
      expect(messages.first['text'], '발표 때 실수할까 봐 걱정돼요.');
      expect(messages.map((m) => m['sequence']), [0, 1, 2, 3]);
      await provider.reset();
      await provider.finalizeIfIncomplete();
      expect(
        adapter.requests.every((r) => r.path.contains('original-session')),
        isTrue,
      );
      await provider.sendMessage('새로운 걱정이 있어요.');
      await provider.finalizeIfIncomplete();
      expect(adapter.requests.last.path, isNot(contains('original-session')));
      expect((adapter.requests.last.data['messages'] as List).length, 2);
      provider.dispose();
    },
  );
}
