import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:gad_app_team/data/api/diaries_api.dart';
import 'package:gad_app_team/data/apply_solve_provider.dart';
import 'package:gad_app_team/data/today_task_draft_progress.dart';
import 'package:gad_app_team/data/today_task_provider.dart';
import 'package:gad_app_team/data/today_task_local_state_store.dart';
import 'package:gad_app_team/data/user_provider.dart';
import 'package:provider/provider.dart';

Future<int> syncTodayTaskDraftState(
  BuildContext context, {
  required int progress,
  DiariesApi? diariesApi,
  String? diaryId,
  bool allowLower = false,
  bool? diaryDone,
  bool syncHomeTodayTaskState = true,
}) async {
  final effective = await syncTodayTaskDraftProgress(
    context,
    progress: progress,
    diariesApi: diariesApi,
    diaryId: diaryId,
    allowLower: allowLower,
  );

  if (!context.mounted) {
    return effective;
  }

  final resolvedDiaryDone =
      diaryDone ?? TodayTaskDraftProgress.isCompleted(effective);
  final todayTaskProvider =
      syncHomeTodayTaskState ? context.read<TodayTaskProvider>() : null;
  if (resolvedDiaryDone) {
    await context.read<UserProvider>().refreshProgress();
  }

  if (todayTaskProvider != null) {
    todayTaskProvider.setTodayTaskLocally(
      diaryDone: resolvedDiaryDone,
      diaryDraftProgress: effective,
    );
  }
  return effective;
}

/// 작성 중인 일기를 지우고 새 일기를 준비하되, 오늘 이미 완료했다면 완료 표시는 유지한다.
/// 삭제 실패 시 기존 진행 상태를 유지하고 호출자가 오류를 안내한다.
Future<void> restartTodayTaskDiary(
  BuildContext context, {
  required DiariesApi diariesApi,
  String? diaryId,
}) async {
  final trimmedDiaryId = diaryId?.trim();
  if (trimmedDiaryId != null && trimmedDiaryId.isNotEmpty) {
    try {
      await diariesApi.deleteTodayTaskDraft(trimmedDiaryId);
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
    }
  }

  await TodayTaskDraftProgressStore.clear();
  if (!context.mounted) return;

  final alreadyCompleted = context.read<TodayTaskProvider>().diaryGroupDone;
  if (!alreadyCompleted) {
    await TodayTaskLocalStateStore.clearDiaryProgress();
  }
  if (!context.mounted) return;

  prepareTodayTaskDiaryFlow(context.read<ApplyOrSolveFlow>());
  await syncTodayTaskDraftState(
    context,
    progress: TodayTaskDraftProgress.none,
    allowLower: true,
    diaryDone: false,
    syncHomeTodayTaskState: !alreadyCompleted,
  );
}
