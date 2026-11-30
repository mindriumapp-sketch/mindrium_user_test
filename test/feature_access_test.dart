import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gad_app_team/features/widget_tutorial/home_widget_tutorial_controller.dart';
import 'package:gad_app_team/features/widget_tutorial/home_widget_tutorial_dialog.dart';
import 'package:gad_app_team/features/settings/permission_settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/common/feature_access.dart';
import 'package:gad_app_team/data/today_task_provider.dart';

void main() {
  test('login and splash still require a completed survey', () {
    for (final fallback in ['/tutorial', '/before_survey']) {
      expect(
        authenticatedEntryRoute(
          surveyCompleted: false,
          incompleteSurveyRoute: fallback,
        ),
        fallback,
      );
      expect(
        authenticatedEntryRoute(
          surveyCompleted: true,
          incompleteSurveyRoute: fallback,
        ),
        '/home',
      );
    }
  });

  test(
    'resolve does not require a low or recorded score when restrictions are disabled',
    () {
      expect(
        canShowResolveAction(groupId: 'group-1', averageSud: 10),
        featureLocksDisabled,
      );
      expect(
        canShowResolveAction(groupId: 'group-1', averageSud: null),
        featureLocksDisabled,
      );
      expect(canShowResolveAction(groupId: 'group-1', averageSud: 3), isTrue);
      expect(canShowResolveAction(groupId: '', averageSud: 0), isFalse);
      expect(
        canShowResolveAction(groupId: 'group_example', averageSud: 0),
        isFalse,
      );
    },
  );

  test(
    'daily tasks are available before week2 when restrictions are disabled',
    () {
      final tasks = TodayTaskProvider();
      expect(tasks.dailyTasksAvailable, featureLocksDisabled);
      tasks.dispose();
    },
  );

  for (final granted in [false, true]) {
    testWidgets('required permissions remain enforced: granted=$granted', (
      tester,
    ) async {
      const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
      final requests = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            requests.add(call.method);
            if (call.method == 'requestPermissions') {
              return {
                for (final permission in call.arguments as List)
                  permission: granted ? 1 : 0,
              };
            }
            return granted ? 1 : 0;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: const PermissionSettingsScreen(
            onboardingMode: true,
            nextRoute: '/done',
          ),
          routes: {
            '/done': (_) => const Scaffold(body: Text('PERMISSIONS_GRANTED')),
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(FilledButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(
        find.text('PERMISSIONS_GRANTED'),
        granted ? findsOneWidget : findsNothing,
      );
      if (!granted) {
        expect(find.byType(PermissionSettingsScreen), findsOneWidget);
        expect(requests, contains('requestPermissions'));
      }
    });
  }

  testWidgets('widget tutorial retains its two-week input requirement', (
    tester,
  ) async {
    final previousPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    final controller = HomeWidgetTutorialController();
    late BuildContext pageContext;
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            pageContext = context;
            return const Scaffold(body: SizedBox.shrink());
          },
        ),
      ),
    );
    controller.scheduleIfEligible(
      context: pageContext,
      completedWeeks: 1,
      userId: 'widget-user',
    );
    tester.binding.scheduleFrame();
    await tester.pumpAndSettle();
    expect(find.byType(HomeWidgetTutorialDialog), findsNothing);
    controller.scheduleIfEligible(
      context: pageContext,
      completedWeeks: 2,
      userId: 'widget-user',
    );
    tester.binding.scheduleFrame();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(HomeWidgetTutorialDialog), findsOneWidget);
    debugDefaultTargetPlatformOverride = previousPlatform;
  });
}
