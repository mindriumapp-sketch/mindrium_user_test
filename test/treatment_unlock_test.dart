import 'package:flutter/material.dart';
import 'package:gad_app_team/common/feature_access.dart';
import 'package:gad_app_team/widgets/treatment_design.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/today_task_provider.dart';
import 'package:gad_app_team/data/user_provider.dart';
import 'package:gad_app_team/navigation/screen/treatment_screen.dart';
import 'package:gad_app_team/utils/text_line.dart';
import 'package:provider/provider.dart';

class TreatmentUser extends UserProvider {
  TreatmentUser(this.week, {this.activitiesDone = false});
  final int week;
  final bool activitiesDone;

  @override
  bool get isUserLoaded => true;
  @override
  int get currentWeek => week;
  @override
  int get lastCompletedWeek => activitiesDone ? week : week - 1;
  @override
  bool get mainCbtCompleted => activitiesDone;
  @override
  bool get mainRelaxCompleted => activitiesDone;
  @override
  bool get requirementsMet => activitiesDone;
  @override
  DateTime get currentWeekEndsAt => DateTime.utc(2099, 12, 2, 15);
}

void main() {
  Finder text(String value) => find.byWidgetPredicate(
    (widget) => widget is TextLine && widget.data == value,
  );

  Future<void> showLockedWeek(
    WidgetTester tester,
    TreatmentUser user,
    String nextWeekLesson,
  ) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<UserProvider>(create: (_) => user),
          ChangeNotifierProvider(create: (_) => TodayTaskProvider()),
        ],
        child: const MaterialApp(home: TreatmentScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(text('${user.week + 1}주차'));
    await tester.tap(text('${user.week + 1}주차'));
    await tester.pumpAndSettle();
    final lesson = find.byWidgetPredicate(
      (widget) =>
          widget is TextLine &&
          (widget.data ?? '').startsWith('$nextWeekLesson ·'),
    );
    await tester.ensureVisible(lesson);
    await tester.tap(lesson);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'week2 remains locked and week1 does not require daily tasks',
    (tester) async {
      await showLockedWeek(tester, TreatmentUser(1), 'ABC 일기(상황-생각-감정)');
      expect(find.byType(Dialog), findsOneWidget);
      expect(text('오늘의 일기 3회'), findsNothing);
      expect(text('오늘의 이완 3회'), findsNothing);
      expect(text('주차 시작일에서 7일 경과'), findsOneWidget);
      expect(text('2099년 12월 3일 00:00(KST)'), findsOneWidget);
    },
    skip: featureLocksDisabled,
  );

  testWidgets(
    'finishing week1 still waits for the KST date boundary',
    (tester) async {
      await showLockedWeek(
        tester,
        TreatmentUser(1, activitiesDone: true),
        'ABC 일기(상황-생각-감정)',
      );
      expect(find.byType(Dialog), findsOneWidget);
      expect(text('다음 주차가 열릴 때까지 기다려 주세요'), findsOneWidget);
      expect(text('오늘의 일기 3회'), findsNothing);
    },
    skip: featureLocksDisabled,
  );

  testWidgets(
    'week2 lock explanation retains daily task requirements',
    (tester) async {
      await showLockedWeek(tester, TreatmentUser(2), '생각 구분 연습');
      expect(find.byType(Dialog), findsOneWidget);
      expect(text('오늘의 일기 3회'), findsOneWidget);
      expect(text('오늘의 이완 3회'), findsOneWidget);
      expect(text('주차 시작일에서 7일 경과'), findsOneWidget);
    },
    skip: featureLocksDisabled,
  );

  testWidgets(
    'week8 relaxation is accessible from week1 without completion or waiting',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      int? openedWeek;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<UserProvider>(
              create: (_) => TreatmentUser(1),
            ),
            ChangeNotifierProvider(create: (_) => TodayTaskProvider()),
          ],
          child: MaterialApp(
            home: const TreatmentScreen(),
            routes: {
              '/relaxation_start': (context) {
                final args = ModalRoute.of(context)!.settings.arguments as Map;
                openedWeek = args['weekNumber'] as int;
                return const Scaffold(body: Text('UNLOCKED_RELAXATION'));
              },
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final design = tester.widget<TreatmentDesign>(
        find.byType(TreatmentDesign),
      );
      expect(design.enabledList, everyElement(isTrue));
      await tester.scrollUntilVisible(text('8주차'), 300);
      await tester.tap(text('8주차'));
      await tester.pumpAndSettle();
      final lesson = find.byWidgetPredicate(
        (widget) =>
            widget is TextLine && (widget.data ?? '').startsWith('신속 이완 ·'),
      );
      await tester.ensureVisible(lesson);
      await tester.tap(lesson);
      await tester.pumpAndSettle();
      expect(openedWeek, 8);
      expect(find.text('UNLOCKED_RELAXATION'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
    },
    skip: !featureLocksDisabled,
  );
}
