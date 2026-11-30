import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/api/api_client.dart';
import 'package:gad_app_team/data/api/edu_sessions_api.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';
import 'package:gad_app_team/data/today_task_provider.dart';
import 'package:gad_app_team/data/user_provider.dart';
import 'package:gad_app_team/features/2nd_treatment/week2_final_screen.dart';
import 'package:gad_app_team/features/4th_treatment/week4_abc_screen.dart';
import 'package:gad_app_team/features/4th_treatment/week4_final_screen.dart';
import 'package:gad_app_team/features/4th_treatment/week4_screen.dart';
import 'package:gad_app_team/features/6th_treatment/week6_abc_screen.dart';
import 'package:gad_app_team/features/6th_treatment/week6_screen.dart';
import 'package:gad_app_team/features/session_start.dart';
import 'package:gad_app_team/utils/text_line.dart';
import 'package:provider/provider.dart';

class CompletionUser extends UserProvider {
  CompletionUser(this.week);
  final int week;
  bool saved = false;
  @override
  int get currentWeek => week;
  @override
  bool get mainCbtCompleted => saved;
  @override
  bool get mainRelaxCompleted => false;
  @override
  Future<void> refreshProgress() async {}
  @override
  void markMainCbtCompletedLocally({required int weekNumber}) {
    saved = true;
  }
}

class CompletionApi extends EduSessionsApi {
  CompletionApi()
    : super(ApiClient(tokens: TokenStorage(), baseUrl: 'https://example.test'));
  bool fail = true;
  int saves = 0;
  int creates = 0;
  String? savedId;
  Completer<void>? gate;
  @override
  Future<void> completeWeekSession({
    required int weekNumber,
    required int totalStages,
    String? sessionId,
    List<String>? negativeItems,
    List<String>? positiveItems,
  }) async {
    saves++;
    savedId = sessionId;
    if (gate != null) await gate!.future;
    if (fail) throw StateError('test save failure');
  }

  @override
  Future<Map<String, dynamic>> createCommonSession({
    required int weekNumber,
    String? diaryId,
    required int totalStages,
    required int lastStageIndex,
    required bool completed,
    required DateTime startTime,
    DateTime? endTime,
  }) async {
    creates++;
    return {'session_id': 'created-$weekNumber'};
  }
}

void main() {
  Finder label(String value) =>
      find.byWidgetPredicate((w) => w is TextLine && w.data == value);
  void largeView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  for (final week in [2, 4]) {
    testWidgets('week $week stays on failure and permits completion retry', (
      tester,
    ) async {
      largeView(tester);
      final api = CompletionApi();
      final user = CompletionUser(week);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<UserProvider>.value(value: user),
            ChangeNotifierProvider(create: (_) => TodayTaskProvider()),
          ],
          child: MaterialApp(
            home:
                week == 2
                    ? Week2FinalScreen(
                      sessionId: 'edu-$week',
                      eduSessionsApi: api,
                    )
                    : Week4FinalScreen(
                      sessionId: 'edu-$week',
                      eduSessionsApi: api,
                    ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(label('완료'));
      await tester.pumpAndSettle();
      expect(api.saves, 1);
      expect(user.saved, isFalse);
      expect(find.byType(Dialog), findsNothing);
      expect(find.textContaining('교육 완료 기록을 저장하지 못했어요.'), findsOneWidget);
      api.fail = false;
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      await tester.tap(label('완료'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(api.saves, 2);
      expect(api.savedId, 'edu-$week');
      expect(user.saved, isTrue);
      expect(find.byType(Dialog), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final week in [4, 6]) {
    testWidgets(
      'week $week prepares one session and passes it into the diary flow',
      (tester) async {
        largeView(tester);
        final api = CompletionApi();
        await tester.pumpWidget(
          MaterialApp(
            home:
                week == 4
                    ? Week4Screen(eduSessionsApi: api)
                    : Week6Screen(eduSessionsApi: api),
          ),
        );
        await tester.pumpAndSettle();
        final start = tester.widget<SessionStartScreen>(
          find.byType(SessionStartScreen),
        );
        await start.prepareNext!();
        final page = start.nextPageBuilder();
        final id =
            week == 4
                ? (page as Week4AbcScreen).sessionId
                : (page as Week6AbcScreen).sessionId;
        expect(id, 'created-$week');
        await start.prepareNext!();
        expect(api.creates, 1);
      },
    );
  }

  testWidgets(
    'session preparation failure stays put and retries before navigation',
    (tester) async {
      largeView(tester);
      var attempts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SessionStartScreen(
            weekNumber: 4,
            weekTitle: 'test',
            weekDescription: 'test',
            prepareNext: () async {
              if (++attempts == 1) throw StateError('test');
            },
            nextPageBuilder: () => const Scaffold(body: Text('SESSION_READY')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final next = label('다 음');
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('SESSION_READY'), findsNothing);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('SESSION_READY'), findsOneWidget);
      expect(attempts, 2);
    },
  );
}
