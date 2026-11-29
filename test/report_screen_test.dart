import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/api/api_client.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';
import 'package:gad_app_team/features/menu/report/report_screen.dart';
import 'package:gad_app_team/utils/text_line.dart';

class ReportAdapter implements HttpClientAdapter {
  ReportAdapter(this.scores);
  final List<num?> scores;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final data =
        options.path == '/diaries/summaries'
            ? [
              for (final score in scores)
                {
                  'created_at': DateTime.now().toUtc().toIso8601String(),
                  'latest_sud': score,
                },
            ]
            : [];
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<void> showReport(WidgetTester tester, List<num?> scores) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = ApiClient(
      tokens: TokenStorage(),
      baseUrl: 'https://example.test',
    );
    client.dio.httpClientAdapter = ReportAdapter(scores);
    addTearDown(() => client.dio.close(force: true));
    await tester.pumpWidget(MaterialApp(home: ReportScreen(apiClient: client)));
    await tester.pumpAndSettle();
  }

  Finder text(String value) => find.byWidgetPredicate(
    (widget) => widget is TextLine && widget.data == value,
  );

  testWidgets('a recorded zero is shown as a score in the report and chart', (
    tester,
  ) async {
    await showReport(tester, [0]);
    expect(text('선택하신 날의 불안 점수는 0.0점이에요.'), findsOneWidget);
    expect(text('0.0'), findsOneWidget);
    expect(text('선택하신 날에 불안 점수 기록이 없어요.'), findsNothing);
    expect(text('-'), findsNWidgets(6));
  });

  testWidgets('no diary score stays missing', (tester) async {
    await showReport(tester, []);
    expect(text('선택하신 날에 불안 점수 기록이 없어요.'), findsOneWidget);
    expect(text('0.0'), findsNothing);
    expect(text('-'), findsNWidgets(7));
  });

  testWidgets('a diary without a score stays missing', (tester) async {
    await showReport(tester, [null]);
    expect(text('선택하신 날에 불안 점수 기록이 없어요.'), findsOneWidget);
    expect(text('0.0'), findsNothing);
  });

  testWidgets('daily average includes zero and excludes missing scores', (
    tester,
  ) async {
    await showReport(tester, [0, 8, null]);
    expect(text('선택하신 날의 불안 점수는 4.0점이에요.'), findsOneWidget);
    expect(text('4.0'), findsOneWidget);
  });
}
