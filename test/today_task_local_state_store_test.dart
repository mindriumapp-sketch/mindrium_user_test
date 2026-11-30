import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/today_task_draft_progress.dart';
import 'package:gad_app_team/data/today_task_local_state_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const yesterday = '2026-11-25';
  const today = '2026-11-26';

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'auth_uid': 'test-user'});
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'today anxiety assessment does not revive yesterday relaxation',
    () async {
      await TodayTaskLocalStateStore.saveRelaxationDone(
        dateKey: yesterday,
        done: true,
      );
      await TodayTaskLocalStateStore.saveDiaryProgress(
        dateKey: today,
        progress: TodayTaskDraftProgress.anxietyEvaluated,
      );
      expect(
        await TodayTaskLocalStateStore.readRelaxationDone(dateKey: today),
        isFalse,
      );
      expect(
        await TodayTaskLocalStateStore.readRelaxationDone(dateKey: yesterday),
        isTrue,
      );
      expect(
        await TodayTaskLocalStateStore.readDiaryProgress(dateKey: today),
        TodayTaskDraftProgress.anxietyEvaluated,
      );
    },
  );

  test('today relaxation does not revive yesterday completed diary', () async {
    await TodayTaskLocalStateStore.saveDiaryProgress(
      dateKey: yesterday,
      progress: TodayTaskDraftProgress.groupCompleted,
    );
    await TodayTaskLocalStateStore.saveRelaxationDone(
      dateKey: today,
      done: true,
    );
    expect(
      await TodayTaskLocalStateStore.readDiaryProgress(dateKey: today),
      TodayTaskDraftProgress.none,
    );
    expect(
      await TodayTaskLocalStateStore.readDiaryProgress(dateKey: yesterday),
      TodayTaskDraftProgress.groupCompleted,
    );
    expect(
      await TodayTaskLocalStateStore.readRelaxationDone(dateKey: today),
      isTrue,
    );
  });

  test(
    'saving both activities concurrently preserves their own dates',
    () async {
      await Future.wait([
        TodayTaskLocalStateStore.saveDiaryProgress(
          dateKey: today,
          progress: TodayTaskDraftProgress.diaryWritten,
        ),
        TodayTaskLocalStateStore.saveRelaxationDone(
          dateKey: yesterday,
          done: true,
        ),
      ]);
      expect(
        await TodayTaskLocalStateStore.readDiaryProgress(dateKey: today),
        TodayTaskDraftProgress.diaryWritten,
      );
      expect(
        await TodayTaskLocalStateStore.readRelaxationDone(dateKey: today),
        isFalse,
      );
      expect(
        await TodayTaskLocalStateStore.readRelaxationDone(dateKey: yesterday),
        isTrue,
      );
    },
  );

  test('same day activity updates do not erase each other', () async {
    await TodayTaskLocalStateStore.saveRelaxationDone(
      dateKey: today,
      done: true,
    );
    await TodayTaskLocalStateStore.saveDiaryProgress(
      dateKey: today,
      progress: TodayTaskDraftProgress.anxietyEvaluated,
    );
    expect(
      await TodayTaskLocalStateStore.readRelaxationDone(dateKey: today),
      isTrue,
    );
    await TodayTaskLocalStateStore.saveRelaxationDone(
      dateKey: today,
      done: false,
    );
    expect(
      await TodayTaskLocalStateStore.readDiaryProgress(dateKey: today),
      TodayTaskDraftProgress.anxietyEvaluated,
    );
    expect(
      await TodayTaskLocalStateStore.readRelaxationDone(dateKey: today),
      isFalse,
    );
  });

  test('legacy shared date cannot establish either activity date', () async {
    SharedPreferences.setMockInitialValues({
      'today_task.local_state.test-user.date': today,
      'today_task.local_state.test-user.diary_progress': 100,
      'today_task.local_state.test-user.relaxation_done': true,
    });
    expect(
      await TodayTaskLocalStateStore.readRelaxationDone(dateKey: today),
      isFalse,
    );
    expect(
      await TodayTaskLocalStateStore.readDiaryProgress(dateKey: today),
      TodayTaskDraftProgress.none,
    );
    await TodayTaskLocalStateStore.saveDiaryProgress(
      dateKey: today,
      progress: TodayTaskDraftProgress.anxietyEvaluated,
    );
    expect(
      await TodayTaskLocalStateStore.readRelaxationDone(dateKey: today),
      isFalse,
    );
    expect(
      await TodayTaskLocalStateStore.readDiaryProgress(dateKey: today),
      TodayTaskDraftProgress.anxietyEvaluated,
    );
  });

  test('completion is isolated by account', () async {
    await TodayTaskLocalStateStore.saveRelaxationDone(
      dateKey: today,
      done: true,
    );
    await TodayTaskLocalStateStore.saveDiaryProgress(
      dateKey: today,
      progress: TodayTaskDraftProgress.groupCompleted,
    );
    const storage = FlutterSecureStorage();
    await storage.write(key: 'auth_uid', value: 'other-user');
    expect(
      await TodayTaskLocalStateStore.readRelaxationDone(dateKey: today),
      isFalse,
    );
    expect(
      await TodayTaskLocalStateStore.readDiaryProgress(dateKey: today),
      TodayTaskDraftProgress.none,
    );
    await storage.write(key: 'auth_uid', value: 'test-user');
    expect(
      await TodayTaskLocalStateStore.readRelaxationDone(dateKey: today),
      isTrue,
    );
    expect(
      await TodayTaskLocalStateStore.readDiaryProgress(dateKey: today),
      TodayTaskDraftProgress.groupCompleted,
    );
  });
}
