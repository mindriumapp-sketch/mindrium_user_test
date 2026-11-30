import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/api/api_client.dart';
import 'package:gad_app_team/data/api/edu_sessions_api.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';

class EducationAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final sessions = <String, Map<String, dynamic>>{};
  bool failCreate = false;
  bool failNextCompletion = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    dynamic data;
    var status = 200;
    if (options.method == 'GET') {
      data = sessions.values.toList();
    } else if (options.method == 'POST') {
      if (failCreate) {
        status = 503;
        data = {'detail': 'unavailable'};
      } else {
        final id = 'edu-${sessions.length + 1}';
        data = <String, dynamic>{
          ...Map<String, dynamic>.from(options.data as Map),
          'session_id': id,
        };
        sessions[id] = Map<String, dynamic>.from(data);
        status = 201;
      }
    } else if (options.method == 'PUT') {
      if (failNextCompletion) {
        failNextCompletion = false;
        status = 503;
        data = {'detail': 'unavailable'};
      } else {
        final id = options.path.split('/').last;
        data = <String, dynamic>{
          ...sessions[id]!,
          ...Map<String, dynamic>.from(options.data as Map),
        };
        sessions[id] = Map<String, dynamic>.from(data);
      }
    }
    return ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late EducationAdapter adapter;
  late EduSessionsApi api;
  late ApiClient client;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    client = ApiClient(tokens: TokenStorage(), baseUrl: 'https://example.test');
    adapter = EducationAdapter();
    client.dio.httpClientAdapter = adapter;
    api = EduSessionsApi(client);
  });
  tearDown(() => client.dio.close(force: true));

  for (final week in [1, 2, 3, 4, 5, 6]) {
    test(
      'week $week creates an incomplete session then completes it with PUT',
      () async {
        await api.completeWeekSession(weekNumber: week, totalStages: 12);
        expect(adapter.requests.map((r) => r.method), ['GET', 'POST', 'PUT']);
        expect(adapter.requests[1].data['completed'], isFalse);
        expect(adapter.requests[1].data.containsKey('end_time'), isFalse);
        expect(adapter.requests[2].path, '/edu-sessions/edu-1');
        expect(adapter.requests[2].data['completed'], isTrue);
        expect(adapter.sessions['edu-1']!['completed'], isTrue);
        expect(adapter.sessions['edu-1']!['last_stage_idx'], 12);
      },
    );
  }

  test(
    'explicit session ID prevents completing a different latest session',
    () async {
      adapter.sessions['edu-target'] = {
        'session_id': 'edu-target',
        'completed': false,
      };
      adapter.sessions['edu-other'] = {
        'session_id': 'edu-other',
        'completed': false,
      };
      await api.completeWeekSession(
        weekNumber: 4,
        totalStages: 12,
        sessionId: 'edu-target',
      );
      expect(adapter.requests.map((r) => r.method), ['PUT']);
      expect(adapter.sessions['edu-target']!['completed'], isTrue);
      expect(adapter.sessions['edu-other']!['completed'], isFalse);
    },
  );

  test('failed creation does not attempt a completion PUT', () async {
    adapter.failCreate = true;
    await expectLater(
      api.completeWeekSession(weekNumber: 1, totalStages: 6),
      throwsA(isA<DioException>()),
    );
    expect(adapter.requests.map((r) => r.method), ['GET', 'POST']);
    expect(adapter.sessions, isEmpty);
  });

  test(
    'failed completion can retry the created session without creating another',
    () async {
      adapter.failNextCompletion = true;
      await expectLater(
        api.completeWeekSession(weekNumber: 2, totalStages: 15),
        throwsA(isA<DioException>()),
      );
      expect(adapter.sessions['edu-1']!['completed'], isFalse);
      await api.completeWeekSession(weekNumber: 2, totalStages: 15);
      expect(adapter.sessions.length, 1);
      expect(adapter.requests.where((r) => r.method == 'POST').length, 1);
      expect(adapter.sessions['edu-1']!['completed'], isTrue);
    },
  );

  test('classification results and completion are saved together', () async {
    await api.completeWeekSession(
      weekNumber: 3,
      totalStages: 12,
      negativeItems: ['걱정'],
      positiveItems: ['도움이 되는 생각'],
    );
    final completion = adapter.requests.last.data as Map;
    expect(completion['negative_items'], ['걱정']);
    expect(completion['positive_items'], ['도움이 되는 생각']);
    expect(completion['completed'], isTrue);
  });
}
