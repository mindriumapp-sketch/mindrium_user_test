import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/api/api_client.dart';
import 'package:gad_app_team/data/api/diaries_api.dart';
import 'package:gad_app_team/data/apply_solve_provider.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';
import 'package:gad_app_team/data/today_task_draft_progress.dart';
import 'package:gad_app_team/data/today_task_local_state_store.dart';
import 'package:gad_app_team/data/today_task_progress_sync.dart';
import 'package:gad_app_team/data/today_task_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DraftApi extends DiariesApi {
  DraftApi()
    : super(ApiClient(tokens: TokenStorage(), baseUrl: 'https://example.test'));
  final drafts = <String>{'old-draft'};
  final deleted = <String>[];
  int? failureStatus;
  Completer<void>? deleteGate;

  @override
  Future<void> deleteTodayTaskDraft(String diaryId) async {
    deleted.add(diaryId);
    if (deleteGate != null) await deleteGate!.future;
    if (failureStatus != null || !drafts.contains(diaryId)) {
      final request = RequestOptions(path: '/diaries/$diaryId/draft');
      throw DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: failureStatus ?? 404,
        ),
      );
    }
    drafts.remove(diaryId);
  }
}

// 홈 진행 상태를 초기화하는 호출을 기록하고 네이티브 알림 초기화는 생략한다.
class HomeTasks extends TodayTaskProvider {
  bool completed = false;
  @override
  bool get diaryGroupDone => completed;

  final updates = <({bool? diaryDone, int? progress, bool? relaxationDone})>[];
  @override
  void setTodayTaskLocally({
    bool? diaryDone,
    int? diaryDraftProgress,
    bool? relaxationDone,
  }) {
    updates.add((
      diaryDone: diaryDone,
      progress: diaryDraftProgress,
      relaxationDone: relaxationDone,
    ));
  }
}

void main() {
  const today = '2026-11-30';
  late ApplyOrSolveFlow flow;
  late HomeTasks homeTasks;
  late DraftApi api;
  late BuildContext context;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'auth_uid': 'restart-user'});
    SharedPreferences.setMockInitialValues({});
    flow = ApplyOrSolveFlow();
    homeTasks = HomeTasks();
    api = DraftApi();
  });

  Future<void> prepare(WidgetTester tester, int progress) async {
    prepareTodayTaskDiaryFlow(flow);
    flow.setDiaryId('old-draft');
    flow.setDraftProgress(progress);
    flow.setBeforeSud(7);
    flow.setSudId('old-sud');
    await TodayTaskDraftProgressStore.save(
      progress: progress,
      diaryId: 'old-draft',
    );
    await TodayTaskLocalStateStore.saveDiaryProgress(
      dateKey: today,
      progress: progress,
    );
    await TodayTaskLocalStateStore.saveRelaxationDone(
      dateKey: today,
      done: true,
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ApplyOrSolveFlow>.value(value: flow),
          ChangeNotifierProvider<TodayTaskProvider>.value(value: homeTasks),
        ],
        child: Builder(
          builder: (value) {
            context = value;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  Future<void> expectReset() async {
    expect(flow.diaryId, isNull);
    expect(flow.sudId, isNull);
    expect(flow.beforeSud, isNull);
    expect(flow.draftProgress, TodayTaskDraftProgress.none);
    expect(flow.origin, 'daily');
    expect(flow.diaryRoute, todayTaskDiaryRoute);
    expect(await TodayTaskDraftProgressStore.readDiaryId(), isNull);
    expect(
      await TodayTaskDraftProgressStore.readProgress(),
      TodayTaskDraftProgress.none,
    );
    expect(
      await TodayTaskLocalStateStore.readDiaryProgress(dateKey: today),
      TodayTaskDraftProgress.none,
    );
    expect(
      await TodayTaskLocalStateStore.readRelaxationDone(dateKey: today),
      isTrue,
    );
    expect(homeTasks.updates, [
      (diaryDone: false, progress: 0, relaxationDone: null),
    ]);
  }

  for (final stage in [25, 50, 75]) {
    testWidgets('restart deletes draft and resets progress from stage $stage', (
      tester,
    ) async {
      await prepare(tester, stage);
      await restartTodayTaskDiary(
        context,
        diariesApi: api,
        diaryId: 'old-draft',
      );
      expect(api.deleted, ['old-draft']);
      expect(api.drafts, isEmpty);
      await expectReset();
    });
  }

  testWidgets('delete failure preserves draft and both local progress stores', (
    tester,
  ) async {
    await prepare(tester, 75);
    api.failureStatus = 500;
    await expectLater(
      restartTodayTaskDiary(context, diariesApi: api, diaryId: 'old-draft'),
      throwsA(isA<DioException>()),
    );
    expect(api.drafts, contains('old-draft'));
    expect(flow.diaryId, 'old-draft');
    expect(flow.draftProgress, 75);
    expect(await TodayTaskDraftProgressStore.readProgress(), 75);
    expect(await TodayTaskDraftProgressStore.readDiaryId(), 'old-draft');
    expect(
      await TodayTaskLocalStateStore.readDiaryProgress(dateKey: today),
      75,
    );
    expect(homeTasks.updates, isEmpty);
  });

  testWidgets('already deleted draft still clears stale local progress', (
    tester,
  ) async {
    await prepare(tester, 50);
    api.drafts.clear();
    await restartTodayTaskDiary(context, diariesApi: api, diaryId: 'old-draft');
    await expectReset();
  });

  testWidgets('starting without a draft clears old progress without a delete', (
    tester,
  ) async {
    await prepare(tester, 100);
    await restartTodayTaskDiary(context, diariesApi: api);
    expect(api.deleted, isEmpty);
    await expectReset();
  });

  for (final discardDraft in [false, true]) {
    testWidgets(
      'completed diary stays completed on restart: discard=$discardDraft',
      (tester) async {
        await prepare(tester, 100);
        homeTasks.completed = true;
        await restartTodayTaskDiary(
          context,
          diariesApi: api,
          diaryId: discardDraft ? 'old-draft' : null,
        );
        expect(api.deleted, discardDraft ? ['old-draft'] : isEmpty);
        expect(flow.diaryId, isNull);
        expect(flow.draftProgress, TodayTaskDraftProgress.none);
        expect(await TodayTaskDraftProgressStore.readDiaryId(), isNull);
        expect(await TodayTaskDraftProgressStore.readProgress(), 0);
        expect(
          await TodayTaskLocalStateStore.readDiaryProgress(dateKey: today),
          100,
        );
        expect(
          await TodayTaskLocalStateStore.readRelaxationDone(dateKey: today),
          isTrue,
        );
        expect(homeTasks.updates, isEmpty);
        expect(
          await TodayTaskLocalStateStore.readDiaryProgress(
            dateKey: '2026-12-01',
          ),
          0,
        );
      },
    );
  }

  testWidgets('repeat diary stages do not clear completed home tasks', (
    tester,
  ) async {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    const notifications = MethodChannel(
      'dexterous.com/flutter/local_notifications',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(notifications, (call) async {
          if (call.method == 'getNotificationAppLaunchDetails') {
            return {'notificationLaunchedApp': false};
          }
          return true;
        });
    final tasks = TodayTaskProvider();
    tasks.setTodayTaskLocally(diaryDone: true, relaxationDone: true);
    for (final stage in [0, 25, 50, 75]) {
      tasks.setTodayTaskLocally(diaryDone: false, diaryDraftProgress: stage);
      expect(tasks.diaryDone, isTrue);
      expect(tasks.diaryDraftProgress, 100);
      expect(tasks.diaryAnxietyDone, isTrue);
      expect(tasks.diaryAbcDone, isTrue);
      expect(tasks.diaryLocTimeDone, isTrue);
      expect(tasks.diaryGroupDone, isTrue);
      expect(tasks.relaxationDone, isTrue);
    }
    await tester.pumpAndSettle();
    tasks.reset();
    expect(tasks.diaryDone, isFalse);
    expect(tasks.diaryDraftProgress, 0);
    tasks.dispose();
    await tester.pumpAndSettle();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(notifications, null);
  });

  testWidgets('local state is not reset until database deletion succeeds', (
    tester,
  ) async {
    await prepare(tester, 75);
    api.deleteGate = Completer<void>();
    final restart = restartTodayTaskDiary(
      context,
      diariesApi: api,
      diaryId: 'old-draft',
    );
    await tester.pump();
    expect(homeTasks.updates, isEmpty);
    expect(flow.diaryId, 'old-draft');
    expect(
      await TodayTaskLocalStateStore.readDiaryProgress(dateKey: today),
      75,
    );
    api.deleteGate!.complete();
    await restart;
    await expectReset();
  });
}
