import 'package:gad_app_team/utils/text_line_material.dart';
import 'package:gad_app_team/features/session_start.dart';
import 'package:gad_app_team/features/7th_treatment/week7_add_display_screen.dart';
import 'package:gad_app_team/data/api/api_client.dart';
import 'package:gad_app_team/data/api/week7_api.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';

class Week7Screen extends StatefulWidget {
  final String? sessionId;
  final bool isReviewMode;
  final Week7Api? week7Api;
  const Week7Screen({
    super.key,
    this.sessionId,
    this.isReviewMode = false,
    this.week7Api,
  });

  @override
  State<Week7Screen> createState() => _Week7ScreenState();
}

class _Week7ScreenState extends State<Week7Screen> {
  String? _sessionId;
  late final Week7Api _week7Api;

  @override
  void initState() {
    super.initState();
    _sessionId = widget.sessionId?.trim();
    _week7Api = widget.week7Api ?? Week7Api(ApiClient(tokens: TokenStorage()));
  }

  Future<void> _prepareSession() async {
    if (_sessionId != null && _sessionId!.isNotEmpty) return;

    // 처음 진행할 때와 복습할 때 모두 계획을 저장할 세션을 준비한 뒤 이동한다.
    final existing = await _week7Api.fetchWeek7Session();
    final existingId = existing?['session_id']?.toString().trim();
    if (existingId != null && existingId.isNotEmpty) {
      _sessionId = existingId;
      return;
    }

    final created = await _week7Api.createWeek7Session(
      totalScreens: 10,
      lastScreenIndex: 1,
      completed: false,
      startTime: DateTime.now(),
    );
    final createdId = created['session_id']?.toString().trim();
    if (createdId == null || createdId.isEmpty) {
      throw const FormatException('Missing week 7 session ID');
    }
    _sessionId = createdId;
  }

  @override
  Widget build(BuildContext context) {
    final weekDescription =
        widget.isReviewMode
            ? '7주차에서는 일상생활에서 불안을 관리할 수 있는 생활 습관을 배웠어요.\n이번에는 그 내용을 다시 복습해보겠습니다.'
            : '이번 주차에서는 일상생활에서 불안을 관리할 수 있는 생활 습관을 개선해보겠습니다.';

    return SessionStartScreen(
      weekNumber: 7,
      isReviewMode: widget.isReviewMode,
      weekTitle: '생활 습관을 개선해보겠습니다.',
      weekDescription: weekDescription,
      prepareNext: _prepareSession,
      nextPageBuilder: () => Week7AddDisplayScreen(sessionId: _sessionId),
    );
  }
}
