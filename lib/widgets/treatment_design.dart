import 'package:gad_app_team/utils/text_line_material.dart';
import 'package:gad_app_team/data/today_task_provider.dart';
import 'package:gad_app_team/data/user_provider.dart';
import 'package:gad_app_team/widgets/custom_appbar.dart';
import 'package:gad_app_team/widgets/custom_popup_design.dart';
import 'package:provider/provider.dart';

Map<String, String> _relaxationCueSheetArgument(int weekNo) {
  switch (weekNo) {
    case 1:
    case 2:
    case 3:
    case 5:
    case 6:
    case 7:
    case 8:
      return {
        'cueSheetAsset':
            'assets/relaxation/cue_sheets/week${weekNo}_cue_sheet.json',
      };
    // TODO: 총괄평가
    case 4:
      return const {
        'mp3Asset': 'week4_cue.mp3',
        'cueSheetAsset': 'assets/relaxation/cue_sheets/week4_cue_sheet.json',
      };
    default:
      return const {};
  }
}

/// 🌊 Mindrium 메뉴 디자인 (의미적 색상 시스템 적용)
class TreatmentDesign extends StatelessWidget {
  final String? appBarTitle;
  final int currentWeek;
  final int? lastCompleted;
  final List<Map<String, String>> weekContents;
  final List<Widget> weekScreens;
  final List<bool> enabledList;
  final Set<int> completedWeeks;
  final Set<int> cbtCompletedWeeks;
  final Set<int> relaxationCompletedWeeks;
  final Set<int> expandedWeeks;
  final ValueChanged<int>? onToggleWeek;
  final ScrollController? scrollController;

  /// true면 모든 회차를 활성화 (미래 회차 잠금 해제)
  final bool unlockAllWeeks;

  const TreatmentDesign({
    super.key,
    this.appBarTitle,
    required this.currentWeek,
    this.lastCompleted,
    required this.weekContents,
    required this.weekScreens,
    required this.enabledList,
    this.completedWeeks = const <int>{},
    this.cbtCompletedWeeks = const <int>{},
    this.relaxationCompletedWeeks = const <int>{},
    this.expandedWeeks = const <int>{},
    this.onToggleWeek,
    this.scrollController,
    this.unlockAllWeeks = false,
  }) : assert(
         weekContents.length == weekScreens.length,
         'weekContents와 weekScreens 길이가 다릅니다.',
       ),
       assert(
         weekContents.length == enabledList.length,
         'weekContents와 enabledList 길이가 다릅니다.',
       );

  @override
  Widget build(BuildContext context) {
    final mindriumColors = _MindriumColors();
    const totalWeeks = 8;
    final doneCount = (lastCompleted ?? completedWeeks.length).clamp(
      0,
      totalWeeks,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: CustomAppBar(
        title:
            (appBarTitle?.isNotEmpty ?? false) ? appBarTitle! : '마인드리움 교육 활동',
        showBack: false,
        showHome: false,
        confirmOnBack: false,
        confirmOnHome: false,
        toolbarHeight: 70,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(70),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
            child: _buildProgressHeader(
              c: mindriumColors,
              doneCount: doneCount,
              totalWeeks: totalWeeks,
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset('assets/image/eduhome.png', fit: BoxFit.cover),
                Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xAAFFFFFF), Color(0x66FFFFFF)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ],
            ),
          ),
          ListView.builder(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 120),
            itemCount: weekContents.length,
            itemBuilder: (context, index) {
              final week = weekContents[index];
              final enabled = enabledList[index];
              final weekNo = index + 1;
              final isCurrent = weekNo == currentWeek;
              final isFuture = weekNo > currentWeek;
              final summary = week['summary'] ?? week['subtitle'] ?? '';
              final session1Name = week['session1Name'] ?? '불안에 대한 이해';
              final session1Duration = week['session1Duration'] ?? '약 10분';
              final session2Name = week['session2Name'] ?? '점진적 이완';
              final session2Duration = week['session2Duration'] ?? '약 20분';

              return _buildWeekCard(
                context,
                title: week['title']!,
                summary: summary,
                session1Name: session1Name,
                session1Duration: session1Duration,
                session2Name: session2Name,
                session2Duration: session2Duration,
                screen: weekScreens[index],
                enabled: enabled,
                c: mindriumColors,
                weekNo: weekNo,
                isCurrentWeek: isCurrent,
                isExpanded: expandedWeeks.contains(weekNo),
                isFutureWeek: unlockAllWeeks ? false : isFuture,
                appliedDone: relaxationCompletedWeeks.contains(weekNo),
                cbtDone: cbtCompletedWeeks.contains(weekNo),
                lastCompletedWeek: lastCompleted ?? completedWeeks.length,
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildWeekCard(
    BuildContext context, {
    required String title,
    required String summary,
    required String session1Name,
    required String session1Duration,
    required String session2Name,
    required String session2Duration,
    required Widget screen,
    required bool enabled,
    required _MindriumColors c,
    required int weekNo,
    required bool isCurrentWeek,
    required bool isExpanded,
    required bool isFutureWeek,
    required bool appliedDone,
    required bool cbtDone,
    required int lastCompletedWeek,
  }) {
    final todayTask = context.read<TodayTaskProvider>();
    final user = context.watch<UserProvider>();
    final canOpenWeek = !isFutureWeek;
    final canExplainLockedReason = isFutureWeek && weekNo == currentWeek + 1;
    final requiredWeek = weekNo - 1;
    final requiredWeekContent =
        requiredWeek >= 1 && requiredWeek <= weekContents.length
            ? weekContents[requiredWeek - 1]
            : null;
    final requiredCbtLabel =
        requiredWeekContent?['session1Name'] ?? '불안에 대한 이해';
    final requiredRelaxLabel = requiredWeekContent?['session2Name'] ?? '점진적 이완';
    final continueLabel =
        (!isCurrentWeek || (appliedDone && cbtDone)) ? '복습하기' : '이어하기';
    final actionLabel =
        isFutureWeek ? '$requiredWeek주차 완료 후 하기' : continueLabel;
    final isRelaxCompletedWeek = appliedDone;
    final relaxTaskId =
        isCurrentWeek && isRelaxCompletedWeek
            ? 'daily_review'
            : (isRelaxCompletedWeek
                ? 'week${weekNo}_review'
                : 'week${weekNo}_education');

    return GestureDetector(
      onTap: () => onToggleWeek?.call(weekNo),
      child: Opacity(
        opacity: enabled ? 1 : 0.8,
        child: Container(
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            color:
                isFutureWeek
                    ? const Color(0xFFEEEEEE)
                    : Colors.white.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color:
                  isFutureWeek
                      ? const Color(0xFFD1D8E0)
                      : const Color(0xFFE3F2FD),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: c.shadow.withValues(alpha: 0.08),
                blurRadius: 10,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontFamily: 'Noto Sans KR',
                              fontWeight: FontWeight.w800,
                              fontSize: 17,
                              color: c.titleText,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            summary,
                            style: TextStyle(
                              fontFamily: 'Noto Sans KR',
                              fontSize: 14,
                              color: c.textPrimary,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      isExpanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color:
                          isFutureWeek
                              ? const Color(0xFF8D98A5)
                              : const Color(0xFF5B9FD3),
                      size: 22,
                    ),
                  ],
                ),
                if (isExpanded) ...[
                  const SizedBox(height: 14),
                  GestureDetector(
                    onTap: () {
                      if (!canOpenWeek) {
                        if (canExplainLockedReason) {
                          _showLockedWeekReason(
                            context,
                            user: user,
                            cbtLabel: requiredCbtLabel,
                            relaxLabel: requiredRelaxLabel,
                          );
                        }
                        return;
                      }
                      if (cbtDone || !isCurrentWeek) {
                        todayTask.setTreatmentReviewFlow(weekNo: weekNo);
                      } else {
                        todayTask.clearTreatmentReviewFlow();
                      }
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => screen),
                      );
                    },
                    child: _buildSessionRow(
                      c: c,
                      title: session1Name,
                      duration: session1Duration,
                      done: cbtDone,
                      enabled: canOpenWeek,
                      showStatusBadge: canOpenWeek,
                    ),
                  ),
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: () {
                      if (!canOpenWeek) {
                        if (canExplainLockedReason) {
                          _showLockedWeekReason(
                            context,
                            user: user,
                            cbtLabel: requiredCbtLabel,
                            relaxLabel: requiredRelaxLabel,
                          );
                        }
                        return;
                      }
                      todayTask.clearTreatmentReviewFlow();
                      Navigator.pushNamed(
                        context,
                        '/relaxation_start',
                        arguments: {
                          'taskId': relaxTaskId,
                          'weekNumber': weekNo,
                          'mp3Asset': 'week$weekNo.mp3',
                          'riveAsset': 'week$weekNo.riv',
                          ..._relaxationCueSheetArgument(weekNo),
                          'isReviewMode': appliedDone,
                        },
                      );
                    },
                    child: _buildSessionRow(
                      c: c,
                      title: session2Name,
                      duration: session2Duration,
                      done: appliedDone,
                      enabled: canOpenWeek,
                      showStatusBadge: canOpenWeek,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        if (!canOpenWeek) {
                          if (canExplainLockedReason) {
                            _showLockedWeekReason(
                              context,
                              user: user,
                              cbtLabel: requiredCbtLabel,
                              relaxLabel: requiredRelaxLabel,
                            );
                          }
                          return;
                        }

                        if (isCurrentWeek && actionLabel == '이어하기') {
                          todayTask.clearTreatmentReviewFlow();
                          if (!cbtDone && !appliedDone) {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => screen),
                            );
                            return;
                          }
                          _showCurrentWeekEntryDialog(
                            context,
                            screen: screen,
                            weekNo: weekNo,
                            cbtDone: cbtDone,
                            appliedDone: appliedDone,
                          );
                          return;
                        }

                        if (actionLabel == '복습하기') {
                          todayTask.setTreatmentReviewFlow(weekNo: weekNo);
                        } else {
                          todayTask.clearTreatmentReviewFlow();
                        }
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => screen),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            isFutureWeek
                                ? const Color(0xFF8D98A5)
                                : const Color(0xFF5B9FD3),
                        disabledBackgroundColor: const Color(0xFF8D98A5),
                        foregroundColor: Colors.white,
                        disabledForegroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        actionLabel,
                        style: const TextStyle(
                          fontFamily: 'Noto Sans KR',
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProgressHeader({
    required _MindriumColors c,
    required int doneCount,
    required int totalWeeks,
  }) {
    final progress = totalWeeks == 0 ? 0.0 : doneCount / totalWeeks;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F8FC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD8E5F1), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 10,
              backgroundColor: const Color(0xFFDCE6EF),
              valueColor: const AlwaysStoppedAnimation<Color>(
                Color(0xFF5B9FD3),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$doneCount/$totalWeeks주 진행 중',
                  style: TextStyle(
                    fontFamily: 'Noto Sans KR',
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: c.titleText,
                  ),
                ),
              ),
              Text(
                '${(progress * 100).round()}%',
                style: TextStyle(
                  fontFamily: 'Noto Sans KR',
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSessionRow({
    required _MindriumColors c,
    required String title,
    required String duration,
    required bool done,
    required bool enabled,
    required bool showStatusBadge,
  }) {
    return Container(
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: enabled ? const Color(0xFFF7FCFF) : const Color(0xFFF2F4F7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE3F2FD), width: 1.0),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$title · $duration',
              style: TextStyle(
                fontFamily: 'Noto Sans KR',
                fontWeight: FontWeight.w600,
                fontSize: 14,
                color: enabled ? c.textPrimary : const Color(0xFF7F8895),
              ),
            ),
          ),
          if (showStatusBadge)
            _buildBadge(
              text: done ? '완료' : '미완료',
              bg:
                  done
                      ? Colors.green.withValues(alpha: 0.16)
                      : Colors.orange.withValues(alpha: 0.16),
              fg: done ? Colors.green.shade900 : Colors.orange.shade900,
            ),
        ],
      ),
    );
  }

  Widget _buildBadge({
    required String text,
    required Color bg,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Noto Sans KR',
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }

  Future<void> _showCurrentWeekEntryDialog(
    BuildContext context, {
    required Widget screen,
    required int weekNo,
    required bool cbtDone,
    required bool appliedDone,
  }) {
    final nav = Navigator.of(context);
    final String title;
    final String message;
    final String positiveText;
    final String negativeText;
    final bool positiveIsCbt;

    final week = weekContents[weekNo - 1];
    final session1Name = week['session1Name'];
    final session2Name = week['session2Name'];

    if (cbtDone && !appliedDone) {
      title = '다음으로 이어할까요?';
      message = '$session1Name은(는) 이미 마쳤어요.\n이어서 $session2Name을(를) 시작할까요?';
      negativeText = '복습하기';
      positiveText = '시작하기';
      positiveIsCbt = false;
    } else {
      title = '다음으로 이어할까요?';
      message = '$session2Name은(는) 이미 마쳤어요.\n이어서 $session1Name을(를) 진행할까요?';
      negativeText = '복습하기';
      positiveText = '시작하기';
      positiveIsCbt = true;
    }

    return showDialog(
      context: context,
      barrierDismissible: false,
      builder:
          (_) => CustomPopupDesign(
            title: title,
            message: message,
            positiveText: positiveText,
            negativeText: negativeText,
            backgroundAsset: null,
            iconAsset: null,
            onPositivePressed: () {
              nav.pop();
              if (positiveIsCbt) {
                nav.push(MaterialPageRoute(builder: (_) => screen));
                return;
              }

              nav.pushNamed(
                '/relaxation_start',
                arguments: {
                  'taskId': 'week${weekNo}_education',
                  'weekNumber': weekNo,
                  'mp3Asset': 'week$weekNo.mp3',
                  'riveAsset': 'week$weekNo.riv',
                  ..._relaxationCueSheetArgument(weekNo),
                  'isReviewMode': appliedDone,
                },
              );
            },
            onNegativePressed: () {
              nav.pop();
              if (positiveIsCbt) {
                nav.pushNamed(
                  '/relaxation_start',
                  arguments: {
                    'taskId':
                        appliedDone
                            ? 'week${weekNo}_review'
                            : 'week${weekNo}_education',
                    'weekNumber': weekNo,
                    'mp3Asset': 'week$weekNo.mp3',
                    'riveAsset': 'week$weekNo.riv',
                    ..._relaxationCueSheetArgument(weekNo),
                    'isReviewMode': appliedDone,
                  },
                );
                return;
              }

              context.read<TodayTaskProvider>().setTreatmentReviewFlow(
                weekNo: weekNo,
              );
              nav.push(MaterialPageRoute(builder: (_) => screen));
            },
          ),
    );
  }

  Future<void> _showLockedWeekReason(
    BuildContext context, {
    required UserProvider user,
    required String cbtLabel,
    required String relaxLabel,
  }) {
    final isWaitingForWeekBoundary = user.requirementsMet;
    return showDialog(
      context: context,
      barrierDismissible: true,
      builder:
          (_) => _LockedWeekReasonDialog(
            user: user,
            isWaitingForWeekBoundary: isWaitingForWeekBoundary,
            cbtLabel: cbtLabel,
            relaxLabel: relaxLabel,
          ),
    );
  }
}

class _LockedWeekReasonDialog extends StatelessWidget {
  final UserProvider user;
  final bool isWaitingForWeekBoundary;
  final String cbtLabel;
  final String relaxLabel;

  const _LockedWeekReasonDialog({
    required this.user,
    required this.isWaitingForWeekBoundary,
    required this.cbtLabel,
    required this.relaxLabel,
  });

  @override
  Widget build(BuildContext context) {
    final nav = Navigator.of(context);
    final items = <_RequirementItem>[
      _RequirementItem(label: cbtLabel, done: user.mainCbtCompleted),
      _RequirementItem(label: relaxLabel, done: user.mainRelaxCompleted),
      if (user.currentWeek >= 2)
        _RequirementItem(
          label: '오늘의 일기 3회',
          done: user.dailyDiaryCount >= 3,
          detail: '총 ${user.dailyDiaryCount}회',
        ),
      if (user.currentWeek >= 2)
        _RequirementItem(
          label: '오늘의 이완 3회',
          done: user.dailyRelaxCount >= 3,
          detail: '총 ${user.dailyRelaxCount}회',
        ),
    ];

    final boundary = user.currentWeekEndsAt;
    final boundaryKst = boundary?.toUtc().add(const Duration(hours: 9));
    final hasReachedBoundary =
        boundary != null && !DateTime.now().isBefore(boundary);
    final boundaryLabel =
        boundaryKst == null
            ? '현재 주차 시작일에서 7일 뒤 00:00(KST)'
            : '${boundaryKst.year}년 ${boundaryKst.month}월 ${boundaryKst.day}일 00:00(KST)';
    items.add(
      _RequirementItem(
        label: '주차 시작일에서 7일 경과',
        done: hasReachedBoundary,
        detail: boundaryLabel,
      ),
    );
    final title =
        isWaitingForWeekBoundary
            ? '다음 주차가 열릴 때까지 기다려 주세요'
            : '아직 다음으로 넘어갈 수 없어요';
    final subtitle =
        isWaitingForWeekBoundary
            ? '이번 주차 활동을 모두 완료했어요.\n$boundaryLabel부터 다음 주차를 시작할 수 있어요.'
            : '아래 활동을 완료하고 주차 시작일에서 7일이 지난 00:00(KST)가 되어야 다음 주차가 열려요.';

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF74D2FF).withValues(alpha: 0.18),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'NotoSansKR',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1B3A57),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'NotoSansKR',
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  height: 1.5,
                  color: Color(0xFF4D6880),
                ),
              ),
              const SizedBox(height: 18),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF7FBFF),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFDCEBFA)),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      _RequirementRow(item: items[i]),
                      if (i != items.length - 1)
                        const Divider(height: 1, color: Color(0xFFE5EEF7)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => nav.pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF5B9FD3),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    '확인',
                    style: TextStyle(
                      fontFamily: 'NotoSansKR',
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RequirementItem {
  final String label;
  final bool done;
  final String? detail;

  const _RequirementItem({
    required this.label,
    required this.done,
    this.detail,
  });
}

class _RequirementRow extends StatelessWidget {
  final _RequirementItem item;

  const _RequirementRow({required this.item});

  @override
  Widget build(BuildContext context) {
    final badgeBg =
        item.done
            ? Colors.green.withValues(alpha: 0.14)
            : const Color(0xFFFFF2E8);
    final badgeFg = item.done ? Colors.green.shade800 : const Color(0xFFC96A28);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Text(
              item.label,
              style: const TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF29445E),
              ),
            ),
          ),
          if (item.detail != null) ...[
            const SizedBox(width: 12),
            Text(
              item.detail!,
              style: const TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF6A8197),
              ),
            ),
            const SizedBox(width: 10),
          ] else
            const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              item.done ? '완료' : '미완료',
              style: TextStyle(
                fontFamily: 'NotoSansKR',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: badgeFg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MindriumColors {
  final Color background = HSLColor.fromAHSL(1, 210, 0.7, 0.98).toColor();
  final Color textPrimary = const Color(0xFF232323);
  final Color textSecondary = Colors.black54;
  final Color titleText = const Color(0xFF1E355B);
  final Color shadow = const Color(0xFF000000);
}
