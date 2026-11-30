import 'package:gad_app_team/data/api/api_client.dart';
import 'package:gad_app_team/data/api/edu_sessions_api.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';
import 'package:gad_app_team/utils/text_line_material.dart';
import 'package:gad_app_team/features/session_start.dart';
import 'package:gad_app_team/features/4th_treatment/week4_abc_screen.dart';

class Week4Screen extends StatefulWidget {
  final String? sessionId;
  final EduSessionsApi? eduSessionsApi;
  final int loopCount;
  final bool isReviewMode;

  const Week4Screen({
    this.sessionId,
    super.key,
    this.eduSessionsApi,
    this.loopCount = 1,
    this.isReviewMode = false,
  });

  @override
  State<Week4Screen> createState() => _Week4ScreenState();
}

class _Week4ScreenState extends State<Week4Screen> {
  String? _sessionId;

  @override
  void initState() {
    super.initState();
    _sessionId = widget.sessionId;
  }

  Future<void> _prepareSession() async {
    if (widget.isReviewMode || (_sessionId?.trim().isNotEmpty ?? false)) return;
    final api =
        widget.eduSessionsApi ??
        EduSessionsApi(ApiClient(tokens: TokenStorage()));
    final created = await api.createCommonSession(
      weekNumber: 4,
      totalStages: 12,
      lastStageIndex: 1,
      completed: false,
      startTime: DateTime.now(),
    );
    final id = created['session_id']?.toString().trim();
    if (id == null || id.isEmpty) {
      throw const FormatException('Missing session ID');
    }
    _sessionId = id;
  }

  @override
  Widget build(BuildContext context) {
    final args = ModalRoute.of(context)?.settings.arguments as Map? ?? {};
    final String? abcId = args['abcId'] as String?;
    final weekDescription =
        widget.isReviewMode
            ? '4주차에서는 내 생각을 점검하고 불안에 도움이 되도록 바꾸는 연습을 했어요. 작성한 걱정일기의 내용을 바탕으로 복습해보겠습니다.'
            : '이번 주차에서는 내 생각을 점검하고 불안에 도움이 되도록 바꿔보겠습니다. 작성하신\n걱정일기의 내용을 살펴볼게요.';

    return SessionStartScreen(
      weekNumber: 4,
      isReviewMode: widget.isReviewMode,
      weekTitle: '걱정일기 속 생각을 점검해보겠습니다.',
      weekDescription: weekDescription,
      prepareNext: _prepareSession,
      nextPageBuilder:
          () => Week4AbcScreen(
            sessionId: _sessionId,
            abcId: abcId,
            loopCount: widget.loopCount,
          ),
    );
  }
}
