import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/api/api_client.dart';
import 'package:gad_app_team/data/api/diaries_api.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';
import 'package:gad_app_team/features/auth/system_use_notice.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FixtureAdapter implements HttpClientAdapter {
  FixtureAdapter(this.respond);
  final ResponseBody Function(RequestOptions) respond;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody reply(int status, String body) => ResponseBody.fromString(
  body, status, headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('IA08-01–06 first, same version, restart, new version, other account, reopen',
      (tester) async {
    Future<void> mount(SystemUseNotice notice, String id) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Builder(builder: (context) => Column(children: [
          TextButton(onPressed: () => notice.showIfNeeded(context, id),
              child: const Text('인증 후 진입')),
          TextButton(onPressed: () => notice.reopen(context),
              child: const Text('설정에서 다시 보기')),
        ]))),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> enter({required bool shown}) async {
      await tester.tap(find.text('인증 후 진입'));
      await tester.pumpAndSettle();
      expect(find.text('시스템 사용 고지'), shown ? findsOneWidget : findsNothing);
      if (shown) {
        await tester.tap(find.text('확인'));
        await tester.pumpAndSettle();
        expect(find.text('시스템 사용 고지'), findsNothing);
      }
    }

    await mount(const SystemUseNotice(), 'fixture-A');
    await enter(shown: true);
    await enter(shown: false);
    await tester.pumpWidget(const SizedBox.shrink());
    await mount(const SystemUseNotice(), 'fixture-A');
    await enter(shown: false);
    await mount(const SystemUseNotice(version: 'draft-2'), 'fixture-A');
    await enter(shown: true);
    await mount(const SystemUseNotice(version: 'draft-2'), 'fixture-B');
    await enter(shown: true);
    await mount(const SystemUseNotice(version: 'draft-2'), 'fixture-A');
    await enter(shown: false);
    await tester.tap(find.text('설정에서 다시 보기'));
    await tester.pumpAndSettle();
    expect(find.textContaining(SystemUseNotice.message), findsOneWidget);
    await tester.tap(find.text('닫기'));
    await tester.pumpAndSettle();
    await enter(shown: false);
  });

  test('SI06-A01 refresh/replay, transient failure, confirmed expiry', () async {
    final tokens = TokenStorage();
    await tokens.save('fixture-access', 'fixture-refresh');
    final client = ApiClient(tokens: tokens, baseUrl: 'http://127.0.0.1:1');
    addTearDown(() => client.dio.close());
    var status = 200;
    var calls = 0;
    client.dio.httpClientAdapter = FixtureAdapter((request) {
      if (request.path == '/auth/refresh') {
        calls++;
        return reply(status, '{"access_token":"fixture-new","refresh_token":"fixture-rotated"}');
      }
      if (status == 200 && request.headers['Authorization'] == 'Bearer fixture-new') {
        return reply(200, 'null');
      }
      return reply(401, '{"detail":"fixture-internal"}');
    });
    final diaries = DiariesApi(client);
    expect(await diaries.getLatestTodayTaskDraft(), isNull);
    expect(calls, 1);
    expect(await tokens.refresh, 'fixture-rotated');
    status = 503;
    await expectLater(diaries.getLatestTodayTaskDraft(), throwsA(isA<DioException>()));
    expect(await tokens.access, 'fixture-new');
    status = 401;
    await expectLater(diaries.getLatestTodayTaskDraft(), throwsA(isA<DioException>()));
    expect(await tokens.access, isNull);
    expect(await tokens.refresh, isNull);
  });

  test('SI06-A02 draft lookup 404/500 is not normal 200/null', () async {
    final client = ApiClient(tokens: TokenStorage(), baseUrl: 'http://127.0.0.1:1');
    addTearDown(() => client.dio.close());
    var status = 200;
    client.dio.httpClientAdapter = FixtureAdapter((_) => reply(status, 'null'));
    final diaries = DiariesApi(client);
    expect(await diaries.getLatestTodayTaskDraft(), isNull);
    for (final failure in [404, 500]) {
      status = failure;
      await expectLater(diaries.getLatestTodayTaskDraft(), throwsA(
        isA<DioException>().having((e) => e.response?.statusCode, 'HTTP', failure),
      ));
    }
  });

  test('SI06-A03 draft save failure surfaces and explicit retry can succeed', () async {
    final client = ApiClient(tokens: TokenStorage(), baseUrl: 'http://127.0.0.1:1');
    addTearDown(() => client.dio.close());
    var status = 503;
    var attempts = 0;
    client.dio.httpClientAdapter = FixtureAdapter((request) {
      expect(request.method, 'PUT');
      expect(request.path, '/diaries/fixture');
      attempts++;
      return reply(status, '{"diary_id":"fixture"}');
    });
    final diaries = DiariesApi(client);
    final draft = {'draft_progress': 2};
    await expectLater(diaries.updateDiary('fixture', draft), throwsA(isA<DioException>()));
    expect(attempts, 1);
    status = 200;
    expect((await diaries.updateDiary('fixture', draft))['diary_id'], 'fixture');
    expect(attempts, 2);
  });
}
