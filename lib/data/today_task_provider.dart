import 'package:gad_app_team/common/feature_access.dart';
import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:gad_app_team/data/api/api_client.dart';
import 'package:gad_app_team/data/api/diaries_api.dart';
import 'package:gad_app_team/data/today_task_draft_progress.dart';
import 'package:gad_app_team/data/today_task_local_state_store.dart';
import 'package:gad_app_team/data/api/user_data_api.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';
import 'package:gad_app_team/features/alarm/alarm_notification_service.dart';
import 'package:gad_app_team/utils/server_datetime.dart';

/// 홈 화면 '오늘의 할 일' 전용 Provider.
///
/// 백엔드: GET /users/me/todaytask
///
class TodayTaskProvider extends ChangeNotifier {
  // ───────────────────── 내부 클라이언트 ─────────────────────
  final TokenStorage _tokens = TokenStorage();
  late final ApiClient _client = ApiClient(tokens: _tokens);
  late final UserDataApi _userDataApi = UserDataApi(_client);
  late final DiariesApi _diariesApi = DiariesApi(_client);

  // ───────────────────── 상태 필드 ─────────────────────
  DateTime? _date; // 서버가 내려준 "오늘" 날짜 (KST 기준 string 을 parse)
  DateTime? get date => _date;

  bool _diaryDone = false;
  bool get diaryDone => _diaryDone;

  int _diaryDraftProgress = TodayTaskDraftProgress.none;
  int get diaryDraftProgress => _effectiveDiaryProgress;
  bool get diaryAnxietyDone =>
      _effectiveDiaryProgress >= TodayTaskDraftProgress.anxietyEvaluated;
  bool get diaryAbcDone =>
      _effectiveDiaryProgress >= TodayTaskDraftProgress.diaryWritten;
  bool get diaryLocTimeDone =>
      _effectiveDiaryProgress >= TodayTaskDraftProgress.locTimeRecorded;
  bool get diaryGroupDone =>
      _effectiveDiaryProgress >= TodayTaskDraftProgress.groupCompleted;

  bool _relaxationDone = false;
  bool get relaxationDone => _relaxationDone;
  String _relaxationEntryModeToday = 'review';
  String get relaxationEntryModeToday => _relaxationEntryModeToday;
  bool get relaxationLearningToday => _relaxationEntryModeToday == 'learning';
  int? _relaxationWeekNoToday;
  int? get relaxationWeekNoToday => _relaxationWeekNoToday;
  bool get dailyTasksAvailable =>
      featureLocksDisabled || (_relaxationWeekNoToday ?? 1) >= 2;

  bool _treatmentReviewFlow = false;
  int? _treatmentReviewWeekNo;
  bool get treatmentReviewFlow => _treatmentReviewFlow;
  int? get treatmentReviewWeekNo => _treatmentReviewWeekNo;
  bool isTreatmentReviewFlowForWeek(int weekNo) =>
      _treatmentReviewFlow && _treatmentReviewWeekNo == weekNo;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  Object? _lastError;
  Object? get lastError => _lastError;

  bool get hasError => _lastError != null;
  int _requestId = 0;
  bool _notifyScheduled = false;

  bool get isLoaded => _date != null;

  @override
  void notifyListeners() => _notifyListenersSafely();

  void _notifyListenersSafely() {
    if (!hasListeners) return;
    if (_notifyScheduled) return;

    _notifyScheduled = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _notifyScheduled = false;
      if (!hasListeners) return;
      super.notifyListeners();
    });

    // 혹시 프레임이 없으면 하나 예약
    SchedulerBinding.instance.scheduleFrame();
  }

  // ───────────────────── 서버 로딩 ─────────────────────

  /// 앱 시작 후, 홈 화면 진입 시 한 번 호출해주는 걸 권장.
  ///
  /// - 이미 불러온 상태면 그냥 덮어쓰기(최신 서버 기준으로 맞추기)
  Future<void> loadTodayTask() async {
    final myRequest = ++_requestId;
    _isLoading = true;
    _lastError = null;
    _notifyListenersSafely();

    try {
      await _loadFromServer(requestId: myRequest);
    } catch (e) {
      if (myRequest == _requestId) {
        _lastError = e;
        debugPrint('TodayTaskProvider.loadTodayTask 실패: $e');
      }
    } finally {
      if (myRequest == _requestId) {
        _isLoading = false;
        _notifyListenersSafely();
      }
    }
  }

  /// 명시적으로 오늘 할일만 새로고침하고 싶을 때 사용.
  ///
  /// 예: 일기 작성 완료 후 → 서버로 저장 API 호출 성공 → 그 다음에
  ///     `todayTaskProvider.refresh()` 호출해서 서버 기준으로 다시 맞추기.
  Future<void> refresh() async {
    final myRequest = ++_requestId;
    _lastError = null;

    try {
      await _loadFromServer(requestId: myRequest);
    } catch (e) {
      if (myRequest == _requestId) {
        _lastError = e;
        debugPrint('TodayTaskProvider.refresh 실패: $e');
      }
    } finally {
      if (myRequest == _requestId) {
        _notifyListenersSafely();
      }
    }
  }

  Future<void> _loadFromServer({required int requestId}) async {
    final data = await _userDataApi.getTodayTask();
    if (requestId != _requestId) return;

    // 날짜 필드 (예: "2025-12-03")
    final dateRaw = data['date'];
    if (dateRaw is String) {
      // "2025-12-03" -> DateTime(2025,12,3) 정도로만 쓰면 됨 (시간대 의미 없음)
      _date = parseServerDateOnly(dateRaw);
    } else {
      _date = null;
    }

    // todo:총괄평가용
    // 서버 has_diary_today는 교육 탭 2주차 일반 일기도 포함할 수 있어
    // 홈 '오늘의 할 일' 일기 완료에는 사용하지 않는다.
    // 오늘의 할 일 전용 완료 상태는 today_task draft_progress만 반영한다.
    _diaryDone = false;
    _diaryDraftProgress = TodayTaskDraftProgress.none;
    final todayKey = _todayTaskDateKey(_date);
    final localDiaryProgress = await TodayTaskLocalStateStore.readDiaryProgress(
      dateKey: todayKey,
    );
    final localRelaxationDone =
        await TodayTaskLocalStateStore.readRelaxationDone(dateKey: todayKey);
    if (requestId != _requestId) return;
    _diaryDraftProgress = localDiaryProgress;
    _diaryDone = TodayTaskDraftProgress.isCompleted(localDiaryProgress);

    // 오늘 이완 여부
    final relaxFlag = data['has_relaxation_today'];
    // todo:총괄평가용
    // 홈 '오늘의 할 일' 이완 완료는 서버값과 같은 날짜 로컬 완료값을 함께 본다.
    // _relaxationDone = relaxFlag == true;
    _relaxationDone = relaxFlag == true || localRelaxationDone;
    final relaxModeRaw = data['relaxation_entry_mode_today'];
    _relaxationEntryModeToday =
        relaxModeRaw == 'learning' ? 'learning' : 'review';
    final relaxWeekNoRaw = data['relaxation_week_no_today'];
    _relaxationWeekNoToday =
        relaxWeekNoRaw is int && relaxWeekNoRaw >= 1 && relaxWeekNoRaw <= 8
            ? relaxWeekNoRaw
            : null;

    await _loadDiaryDraftProgress(requestId: requestId);

    await _syncTodayTaskReminderState();
  }

  int get _effectiveDiaryProgress =>
      _diaryDone ? TodayTaskDraftProgress.groupCompleted : _diaryDraftProgress;

  Future<void> _loadDiaryDraftProgress({required int requestId}) async {
    try {
      final draft = await _diariesApi.getLatestTodayTaskDraft();
      if (requestId != _requestId) return;
      if (draft != null) {
        // 재작성 중인 초안이 있어도 같은 날짜에 완료한 기록은 유지한다.
        final serverProgress = TodayTaskDraftProgress.normalize(
          draft['draft_progress'],
        );
        // todo:총괄평가용
        // 기존 코드: 서버 draft_progress를 그대로 대입해서 홈 '오늘의 할 일'
        // 일기 진행 UI가 같은 날짜 안에서도 뒤로 돌아갈 수 있었다.
        // _diaryDraftProgress = serverProgress;
        _diaryDraftProgress = _maxDiaryProgress(serverProgress);
      } else {
        final serverProgress =
            _diaryDone
                ? TodayTaskDraftProgress.groupCompleted
                : TodayTaskDraftProgress.none;
        _diaryDraftProgress = _maxDiaryProgress(serverProgress);
      }
    } catch (e) {
      if (requestId != _requestId) return;
      final serverProgress =
          _diaryDone
              ? TodayTaskDraftProgress.groupCompleted
              : TodayTaskDraftProgress.none;
      _diaryDraftProgress = _maxDiaryProgress(serverProgress);
      debugPrint('TodayTaskProvider._loadDiaryDraftProgress 실패: $e');
    }
  }

  int _maxDiaryProgress(int serverProgress) {
    return _diaryDraftProgress >= serverProgress
        ? _diaryDraftProgress
        : serverProgress;
  }

  // ───────────────────── 로컬에서만 살짝 건드릴 때 ─────────────────────

  /// 일기/이완/교육 완료 직후, 서버에 저장은 이미 했다고 가정하고
  /// 네트워크 없이 UI만 먼저 맞추고 싶을 때 사용.
  ///
  /// 나중에 꼬린 것 같으면 `refresh()`로 서버 기준으로 리셋하면 됨.
  void setTodayTaskLocally({
    bool? diaryDone,
    int? diaryDraftProgress,
    bool? relaxationDone,
  }) {
    final normalizedDiaryProgress =
        diaryDraftProgress == null
            ? null
            : TodayTaskDraftProgress.normalize(diaryDraftProgress);

    // 오늘 완료한 뒤 다시 작성하는 중간 단계가 홈의 완료 표시를 지우지 않도록 한다.
    final alreadyCompleted = TodayTaskDraftProgress.isCompleted(
      _effectiveDiaryProgress,
    );
    if (diaryDone != null || alreadyCompleted) {
      _diaryDone = alreadyCompleted || diaryDone == true;
    }
    if (normalizedDiaryProgress != null) {
      final shouldResetDiaryProgress =
          diaryDone == false &&
          normalizedDiaryProgress == TodayTaskDraftProgress.none;
      _diaryDraftProgress =
          shouldResetDiaryProgress
              ? TodayTaskDraftProgress.none
              : (_diaryDraftProgress >= normalizedDiaryProgress
                  ? _diaryDraftProgress
                  : normalizedDiaryProgress);
    }
    if (_diaryDone) {
      _diaryDraftProgress = TodayTaskDraftProgress.groupCompleted;
    }
    if (diaryDone != null || normalizedDiaryProgress != null) {
      unawaited(
        TodayTaskLocalStateStore.saveDiaryProgress(
          progress: _diaryDraftProgress,
          dateKey: _todayTaskDateKey(_date),
        ),
      );
    }
    if (relaxationDone != null) {
      _relaxationDone = relaxationDone;
      unawaited(
        TodayTaskLocalStateStore.saveRelaxationDone(
          done: _relaxationDone,
          dateKey: _todayTaskDateKey(_date),
        ),
      );
    }
    _notifyListenersSafely();
    unawaited(_syncTodayTaskReminderState());
  }

  void setTreatmentReviewFlow({required int weekNo}) {
    _treatmentReviewFlow = true;
    _treatmentReviewWeekNo = weekNo;
    _notifyListenersSafely();
  }

  void clearTreatmentReviewFlow() {
    if (!_treatmentReviewFlow && _treatmentReviewWeekNo == null) return;
    _treatmentReviewFlow = false;
    _treatmentReviewWeekNo = null;
    _notifyListenersSafely();
  }

  /// Provider 메모리 상태 초기화.
  ///
  /// 같은 날짜의 홈 오늘의할일 일기/이완 로컬 상태는
  /// TodayTaskLocalStateStore에 남아 있고 loadTodayTask()에서 복구된다.
  void reset() {
    _requestId++;
    _date = null;
    _diaryDone = false;
    _diaryDraftProgress = TodayTaskDraftProgress.none;
    _relaxationDone = false;
    _relaxationEntryModeToday = 'review';
    _relaxationWeekNoToday = null;
    _treatmentReviewFlow = false;
    _treatmentReviewWeekNo = null;
    _isLoading = false;
    _lastError = null;
    _notifyListenersSafely();
  }

  Future<void> _syncTodayTaskReminderState() {
    return AlarmNotificationService.instance.syncTodayTaskInactivityReminder(
      todayDate: _date,
      tasksAvailable: dailyTasksAvailable,
      diaryDone: _diaryDone,
      relaxationDone: _relaxationDone,
    );
  }

  String? _todayTaskDateKey(DateTime? date) {
    if (date == null) return null;
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  // 기존 clear() 호출하는 코드가 있을 수 있으니 alias로 남겨두기
  void clear() => reset();
}
