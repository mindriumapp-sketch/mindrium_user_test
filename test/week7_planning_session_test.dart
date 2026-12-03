import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/data/api/api_client.dart';
import 'package:gad_app_team/data/api/custom_tags_api.dart';
import 'package:gad_app_team/data/api/week7_api.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';
import 'package:gad_app_team/features/7th_treatment/week7_add_display_screen.dart';
import 'package:gad_app_team/features/7th_treatment/week7_screen.dart';
import 'package:gad_app_team/features/session_start.dart';
import 'package:gad_app_team/widgets/tutorial_design.dart';

ApiClient client() =>
    ApiClient(tokens: TokenStorage(), baseUrl: 'https://example.test');

class PlanningApi extends Week7Api {
  PlanningApi() : super(client());
  int lookups = 0;
  int creates = 0;
  bool fail = false;
  String? existingId;
  String? createdId = 'created-7';
  Completer<void>? gate;
  final loadedIds = <String>[];

  @override
  Future<Map<String, dynamic>?> fetchWeek7Session() async {
    lookups++;
    if (gate != null) await gate!.future;
    if (fail) throw StateError('test preparation failure');
    return existingId == null ? null : {'session_id': existingId};
  }

  @override
  Future<Map<String, dynamic>> createWeek7Session({
    String? diaryId,
    required int totalScreens,
    required int lastScreenIndex,
    required DateTime startTime,
    bool completed = false,
    DateTime? endTime,
    List<Map<String, dynamic>>? behaviorItems,
  }) async {
    creates++;
    expect(completed, isFalse);
    return {'session_id': createdId};
  }

  @override
  Future<Map<String, dynamic>> getWeek7Session(String sessionId) async {
    loadedIds.add(sessionId);
    if (fail) throw StateError('test load failure');
    return {
      'session_id': sessionId,
      'behavior_items': [
        {'chip_id': 'plan-chip', 'label': '산책하기', 'category': 'confront'},
      ],
    };
  }
}

class PlanningTags extends CustomTagsApi {
  PlanningTags() : super(client());
  @override
  Future<List<Map<String, dynamic>>> listCustomTags({
    String? chipType,
    bool includeDeleted = false,
    bool summaryFlag = true,
  }) async => [];
  @override
  Future<List<Map<String, dynamic>>> listCategoryLogs({
    String? chipId,
    String? diaryId,
    DateTime? startCompletedAt,
    DateTime? endCompletedAt,
  }) async => [];
}

void main() {
  Future<SessionStartScreen> start(
    WidgetTester tester,
    PlanningApi api, {
    bool review = false,
    String? sessionId,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Week7Screen(
          week7Api: api,
          isReviewMode: review,
          sessionId: sessionId,
        ),
      ),
    );
    return tester.widget<SessionStartScreen>(find.byType(SessionStartScreen));
  }

  for (final review in [false, true]) {
    testWidgets('week 7 prepares a session before entry: review=$review', (
      tester,
    ) async {
      final api = PlanningApi()..gate = Completer<void>();
      final screen = await start(tester, api, review: review);
      var prepared = false;
      final preparation = screen.prepareNext!().then((_) => prepared = true);
      await tester.pump();
      expect(prepared, isFalse);
      expect(api.creates, 0);
      api.gate!.complete();
      await preparation;
      expect(api.creates, 1);
      expect(
        (screen.nextPageBuilder() as Week7AddDisplayScreen).sessionId,
        'created-7',
      );
      await screen.prepareNext!();
      expect(api.creates, 1);
      expect(api.lookups, 1);
    });
  }

  testWidgets(
    'review reuses its existing session without clearing completion',
    (tester) async {
      final api = PlanningApi()..existingId = 'completed-7';
      final screen = await start(tester, api, review: true);
      await screen.prepareNext!();
      expect(api.creates, 0);
      expect(
        (screen.nextPageBuilder() as Week7AddDisplayScreen).sessionId,
        'completed-7',
      );
    },
  );

  testWidgets('explicit session skips latest session lookup', (tester) async {
    final api = PlanningApi()..existingId = 'other-session';
    final screen = await start(tester, api, sessionId: ' selected-7 ');
    await screen.prepareNext!();
    expect(api.lookups, 0);
    expect(api.creates, 0);
    expect(
      (screen.nextPageBuilder() as Week7AddDisplayScreen).sessionId,
      'selected-7',
    );
  });

  testWidgets('preparation failure can be retried', (tester) async {
    final api = PlanningApi()..fail = true;
    final screen = await start(tester, api);
    await expectLater(screen.prepareNext!(), throwsStateError);
    expect(api.creates, 0);
    api.fail = false;
    await screen.prepareNext!();
    expect(
      (screen.nextPageBuilder() as Week7AddDisplayScreen).sessionId,
      'created-7',
    );
  });

  testWidgets('creation without an ID cannot advance', (tester) async {
    final api = PlanningApi()..createdId = ' ';
    final screen = await start(tester, api);
    await expectLater(screen.prepareNext!(), throwsFormatException);
  });

  for (final fail in [false, true]) {
    testWidgets('plans load from the selected session: fail=$fail', (
      tester,
    ) async {
      final api = PlanningApi()..fail = fail;
      Week7AddDisplayScreen.updateGlobalAddedBehaviors({'stale plan'});
      await tester.pumpWidget(
        MaterialApp(
          home: Week7AddDisplayScreen(
            sessionId: 'selected-7',
            week7Api: api,
            customTagsApi: PlanningTags(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(api.lookups, 0);
      expect(api.loadedIds, ['selected-7']);
      final screen = tester.widget<ApplyDesign>(find.byType(ApplyDesign));
      if (fail) {
        expect(screen.onNext, isNull);
        api.fail = false;
        await tester.tap(find.byType(TextButton));
        await tester.pumpAndSettle();
        expect(api.loadedIds, ['selected-7', 'selected-7']);
      }
      expect(Week7AddDisplayScreen.globalAddedBehaviors, {'산책하기'});
      expect(
        tester.widget<ApplyDesign>(find.byType(ApplyDesign)).onNext,
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      Week7AddDisplayScreen.updateGlobalAddedBehaviors({});
    });
  }
}
