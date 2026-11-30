import 'package:gad_app_team/utils/text_line_material.dart';
import 'package:gad_app_team/features/session_start.dart';
import 'package:gad_app_team/features/6th_treatment/week6_abc_screen.dart';
import 'package:gad_app_team/data/api/api_client.dart';
import 'package:gad_app_team/data/api/edu_sessions_api.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';

class Week6Screen extends StatefulWidget {
  final String? sessionId;
  final EduSessionsApi? eduSessionsApi;
  final bool isReviewMode;

  const Week6Screen({
    super.key,
    this.eduSessionsApi,
    this.sessionId,
    this.isReviewMode = false,
  });

  @override
  State<Week6Screen> createState() => _Week6ScreenState();
}

class _Week6ScreenState extends State<Week6Screen> {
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
      weekNumber: 6,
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
            ? '6주차에서는 내 행동을 점검하고 불안에 도움이 되도록 바꾸는 연습을 했어요. 작성한 걱정일기의 내용을 바탕으로 복습해보겠습니다.'
            : '이번 주차에서는 내 행동을 점검하고 불안에 도움이 되도록 바꿔보겠습니다. 작성한\n걱정일기의 내용을 살펴볼게요.';

    return SessionStartScreen(
      weekNumber: 6,
      isReviewMode: widget.isReviewMode,
      weekTitle: '걱정일기 속 행동을 점검해보겠습니다.',
      weekDescription: weekDescription,
      prepareNext: _prepareSession,
      nextPageBuilder:
          () => Week6AbcScreen(sessionId: _sessionId, abcId: abcId),
    );
  }
}
