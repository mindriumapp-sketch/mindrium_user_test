import 'package:gad_app_team/utils/education_completion_feedback.dart';
import 'package:gad_app_team/utils/text_line_material.dart';
import 'package:gad_app_team/widgets/tutorial_design.dart';
import 'package:gad_app_team/data/api/api_client.dart';
import 'package:gad_app_team/data/api/edu_sessions_api.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';
import 'package:gad_app_team/data/today_task_provider.dart';
import 'package:gad_app_team/data/user_provider.dart';
import 'package:provider/provider.dart';
import 'package:gad_app_team/widgets/session_transition_dialog.dart';

class Week2FinalScreen extends StatefulWidget {
  final String? sessionId;
  final EduSessionsApi? eduSessionsApi;
  const Week2FinalScreen({super.key, this.eduSessionsApi, this.sessionId});

  @override
  State<Week2FinalScreen> createState() => _Week2FinalScreenState();
}

class _Week2FinalScreenState extends State<Week2FinalScreen> {
  bool _isCompleting = false;

  bool _isReviewMode(UserProvider user) {
    return user.currentWeek > 2 ||
        (user.currentWeek == 2 && user.mainCbtCompleted);
  }

  Future<void> _onNextPressed() async {
    if (_isCompleting) return;
    setState(() => _isCompleting = true);
    try {
      await _completeAndNavigate();
    } finally {
      if (mounted) setState(() => _isCompleting = false);
    }
  }

  Future<void> _completeAndNavigate() async {
    final todayTask = context.read<TodayTaskProvider>();
    final userProvider = context.read<UserProvider>();
    final nav = Navigator.of(context);

    if (_isReviewMode(userProvider)) {
      final shouldShowRelaxLearning =
          todayTask.isTreatmentReviewFlowForWeek(2) &&
          shouldShowCbtToRelaxationTransition(
            currentWeek: userProvider.currentWeek,
            mainRelaxCompleted: userProvider.mainRelaxCompleted,
            weekNumber: 2,
          );
      if (shouldShowRelaxLearning) {
        showCbtToRelaxationDialog(
          context: context,
          weekNumber: 2,
          onMoveNow: () {
            nav.pop();
            nav.pushReplacementNamed(
              '/relaxation_start',
              arguments: {
                'sessionId': widget.sessionId,
                'taskId': 'week2_education',
                'weekNumber': 2,
                'mp3Asset': 'week2.mp3',
                'riveAsset': 'week2.riv',
                'cueSheetAsset':
                    'assets/relaxation/cue_sheets/week2_cue_sheet.json',
                'isReviewMode': false,
              },
            );
          },
          onFinish: () {
            todayTask.clearTreatmentReviewFlow();
            nav.pop();
            nav.pushNamedAndRemoveUntil('/home_edu', (_) => false);
          },
        );
        return;
      }
      final shouldShowRelaxReview =
          todayTask.isTreatmentReviewFlowForWeek(2) &&
          (userProvider.currentWeek > 2 ||
              (userProvider.currentWeek == 2 &&
                  userProvider.mainCbtCompleted &&
                  userProvider.mainRelaxCompleted));
      if (shouldShowRelaxReview) {
        showCbtReviewToRelaxationDialog(
          context: context,
          weekNumber: 2,
          onMoveNow: () {
            nav.pop();
            nav.pushReplacementNamed(
              '/relaxation_start',
              arguments: {
                'sessionId': widget.sessionId,
                'taskId': 'week2_education',
                'weekNumber': 2,
                'mp3Asset': 'week2.mp3',
                'riveAsset': 'week2.riv',
                'cueSheetAsset':
                    'assets/relaxation/cue_sheets/week2_cue_sheet.json',
                'isReviewMode': true,
              },
            );
          },
          onFinish: () {
            todayTask.clearTreatmentReviewFlow();
            nav.pop();
            nav.pushNamedAndRemoveUntil('/home_edu', (_) => false);
          },
        );
        return;
      }

      if (!mounted) return;
      todayTask.clearTreatmentReviewFlow();
      nav.pushNamedAndRemoveUntil('/home_edu', (_) => false);
      return;
    }

    final client = ApiClient(tokens: TokenStorage());
    final eduApi = widget.eduSessionsApi ?? EduSessionsApi(client);
    try {
      await eduApi.completeWeekSession(
        weekNumber: 2,
        totalStages: 15,
        sessionId: widget.sessionId,
      );
      await userProvider.refreshProgress();
      userProvider.markMainCbtCompletedLocally(weekNumber: 2);
    } catch (e) {
      debugPrint('[Week2Final] edu-session 완료 처리 실패: $e');
      if (!mounted) return;
      showEducationCompletionSaveError(context);
      return;
    }

    if (!mounted) return;
    final shouldShowTransition = shouldShowCbtToRelaxationTransition(
      currentWeek: userProvider.currentWeek,
      mainRelaxCompleted: userProvider.mainRelaxCompleted,
      weekNumber: 2,
    );
    if (!shouldShowTransition) {
      todayTask.clearTreatmentReviewFlow();
      nav.pushNamedAndRemoveUntil('/home_edu', (_) => false);
      return;
    }

    showCbtToRelaxationDialog(
      context: context,
      weekNumber: 2,
      onMoveNow: () {
        nav.pop();
        nav.pushReplacementNamed(
          '/relaxation_start',
          arguments: {
            'sessionId': widget.sessionId,
            'taskId': 'week2_education',
            'weekNumber': 2,
            'mp3Asset': 'week2.mp3',
            'riveAsset': 'week2.riv',
            'cueSheetAsset':
                'assets/relaxation/cue_sheets/week2_cue_sheet.json',
            'isReviewMode':
                userProvider.currentWeek > 2 ||
                (userProvider.currentWeek == 2 &&
                    userProvider.mainRelaxCompleted),
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ApplyDesign(
      appBarTitle: 'ABC 모델',
      cardTitle: '불안 일기 작성 완료',
      onBack: () => Navigator.pop(context),
      onNext: _isCompleting ? null : _onNextPressed,
      rightLabel: '완료',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            'assets/image/congrats.png',
            height: 160,
            filterQuality: FilterQuality.high,
          ),
          const SizedBox(height: 20),
          const Text(
            '수고하셨습니다.\n오늘의 ABC 일기를 완료했어요.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
              height: 1.5,
              fontFamily: 'Noto Sans KR',
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            '불안을 느낄 때마다 차분히 일기를 쓰며, 내 마음의 흐름을 살펴 보세요.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: Color(0xFF3D4C6C),
              height: 1.5,
              fontFamily: 'Noto Sans KR',
            ),
          ),
        ],
      ),
    );
  }
}
