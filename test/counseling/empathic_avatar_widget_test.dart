import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/utils/text_line_material.dart';
import 'package:gad_app_team/chatbot/chatbot_main.dart';
import 'package:gad_app_team/chatbot/affective/affect_signal.dart';
import 'package:gad_app_team/chatbot/affective/avatar_asset_resolver.dart';
import 'package:gad_app_team/chatbot/affective/empathic_presentation.dart';
import 'package:gad_app_team/chatbot/ui/counselor_avatar.dart';
import 'package:gad_app_team/chatbot/ui/chat_bubble.dart';
import 'package:gad_app_team/chatbot/services/speech_output_service.dart';
import 'package:gad_app_team/data/api/counseling_respond_api.dart';
import 'package:gad_app_team/data/counseling/local_cbt_knowledge_repository.dart';
import 'package:gad_app_team/data/counseling/mindrium_context_builder.dart';
import 'package:gad_app_team/features/assistant/app_guide/local_app_guide_repository.dart';
import 'package:gad_app_team/features/counseling/mock_llm_service.dart';
import 'empathic_expression_test.dart' show output;

class _Source implements MindriumDataSource {
  @override
  Future<List<Map<String, dynamic>>> listDiarySummaries() async => [];
  @override
  Future<List<Map<String, dynamic>>> listWorryGroups() async => [];
  @override
  Future<List<Map<String, dynamic>>> listRelaxationTasks() async => [];
}

class _Api implements CounselingRespondApi {
  final Future<Map<String, dynamic>> Function(int) answer;
  int calls = 0;
  final List<Map<String, dynamic>> bodies = [];
  _Api(this.answer);
  @override
  Future<Map<String, dynamic>> respond(
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 8),
  }) {
    bodies.add(body);
    return answer(calls++);
  }
}

class _BrokenBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) =>
      Future.error(FlutterError('unavailable'));
}

void main() {
  late LocalCbtKnowledgeRepository knowledge;
  late LocalAppGuideRepository guide;
  setUpAll(() async {
    knowledge = LocalCbtKnowledgeRepository(
      loadAsset: (p) => File(p).readAsString(),
    );
    guide = LocalAppGuideRepository(loadAsset: (p) => File(p).readAsString());
    await knowledge.initialize();
    await guide.initialize();
  });
  Future<void> chat(
    WidgetTester tester,
    _Api api, {
    AvatarMode mode = AvatarMode.adaptive,
  }) async {
    await tester.runAsync(() async {
      rootBundle.evict('assets/counseling/glossary.json');
      await rootBundle.loadString('assets/counseling/glossary.json');
    });
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(
          knowledgeRepository: knowledge,
          appGuideRepository: guide,
          llm: MockLlmService(),
          dataSource: _Source(),
          currentWeek: 7,
          respondApi: api,
          avatarMode: mode,
          speechOutput: NoopSpeechOutputService(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (
      var i = 0;
      i < 50 && find.byType(CounselorAvatar).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.byType(CounselorAvatar), findsOneWidget);
  }

  List<String> assets(WidgetTester tester) =>
      tester
          .widgetList<CounselorAvatar>(find.byType(CounselorAvatar))
          .map((w) => w.assetPath)
          .toList();
  Future<void> send(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('8개 표정은 같은 크기로 그려지고 로드 실패 없이 표시된다', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: const Color(0xfffaf8f4),
              child: Wrap(
                children: [
                  for (final e in AvatarExpression.values)
                    SizedBox(
                      width: 180,
                      height: 150,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CounselorAvatar(
                            assetPath: const AvatarAssetResolver().resolve(e),
                            size: 96,
                          ),
                          Text(e.id),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      for (final asset in AvatarAssetResolver.allAssets) {
        await precacheImage(AssetImage(asset), key.currentContext!);
      }
    });
    await tester.pumpAndSettle();
    for (final f in find.byType(CounselorAvatar).evaluate()) {
      expect(tester.getSize(find.byWidget(f.widget)), const Size(96, 96));
    }
    expect(tester.takeException(), isNull);
    if (Platform.environment['CAPTURE_AVATAR_GALLERY'] == '1') {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '/tmp/mindrim-empathic-avatar-gallery.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
  });
  testWidgets('페이드는 300ms이고 같은 표정은 다시 전환하지 않으며 접근성 설정을 따른다', (tester) async {
    Future<void> render(String id, {bool reduce = false}) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: Center(
            child: CounselorAvatar(
              assetPath: const AvatarAssetResolver().resolve(
                AvatarExpression.fromId(id),
              ),
            ),
          ),
        ),
      ),
    );
    await render('neutral');
    await tester.pumpAndSettle();
    await render('sad');
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester.widget<AnimatedSwitcher>(find.byType(AnimatedSwitcher)).duration,
      const Duration(milliseconds: 300),
    );
    expect(
      find.descendant(
        of: find.byType(CounselorAvatar),
        matching: find.byType(FadeTransition),
      ),
      findsNWidgets(2),
    );
    await tester.pumpAndSettle();
    await render('sad');
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(CounselorAvatar),
        matching: find.byType(FadeTransition),
      ),
      findsOneWidget,
    );
    await render('reassure', reduce: true);
    await tester.pump();
    expect(
      tester.widget<AnimatedSwitcher>(find.byType(AnimatedSwitcher)).duration,
      Duration.zero,
    );
    expect(tester.getSize(find.byType(CounselorAvatar)), const Size(64, 64));
  });
  testWidgets('요청 이미지와 중립 이미지가 모두 실패하면 대체 프로필이 표시된다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DefaultAssetBundle(
          bundle: _BrokenBundle(),
          child: const Center(child: CounselorAvatar(assetPath: 'missing.png')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.person_outline), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('빠른 답변은 최종 표정으로 정리하고 고정 모드는 답변 생성에 영향을 주지 않는다', (tester) async {
    final api = _Api(
      (_) async =>
          output(expression: 'reassure', emotion: 'sadness', intent: 'comfort'),
    );
    await chat(tester, api);
    expect(assets(tester).last, endsWith('counselor_profile.png'));
    await send(tester, '오늘 외로웠어요');
    expect(assets(tester).last, endsWith('counselor_profile_reassure.png'));
    expect(assets(tester).any((p) => p.endsWith('thinking.png')), isFalse);
    final adaptiveReply = api.bodies.single['conversation'];
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    final fixed = _Api(
      (_) async =>
          output(expression: 'reassure', emotion: 'sadness', intent: 'comfort'),
    );
    await chat(tester, fixed, mode: AvatarMode.static);
    await send(tester, '오늘 외로웠어요');
    expect(assets(tester).every((p) => p.endsWith('neutral.png')), isTrue);
    expect(fixed.bodies.single['conversation'], adaptiveReply);
    expect(fixed.calls, 1);
  });
  testWidgets('생성이 시작되면 이전 표정과 무관하게 thinking을 표시하고 답변 표정으로 전환한다', (tester) async {
    final first = Completer<Map<String, dynamic>>();
    final second = Completer<Map<String, dynamic>>();
    final api = _Api((i) => i == 0 ? first.future : second.future);
    await chat(tester, api);
    await send(tester, '회사에 가는 일이 걱정돼요');
    expect(assets(tester).last, endsWith('thinking.png'));
    // 생성 중에 한 번 더 제출해도 호출과 표정 소유 턴은 늘어나지 않는다.
    tester.widget<TextField>(find.byType(TextField)).controller!.text = '또 보내기';
    tester.widget<TextField>(find.byType(TextField)).onSubmitted?.call('또 보내기');
    await tester.pump();
    expect(api.calls, 1);
    first.complete(
      output(expression: 'sad', emotion: 'sadness', intent: 'empathize'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await send(tester, '아직 외롭고 힘들어요');
    expect(assets(tester).last, endsWith('thinking.png'));
    second.complete(
      output(
        expression: 'reassure',
        emotion: 'sadness',
        intent: 'comfort',
        text: '혼자 감당하기 버거우셨겠어요.',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(assets(tester).last, endsWith('reassure.png'));
  });
  testWidgets('LLM이 거절된 뒤 일반 질문으로 대체되면 대기 thinking이 최종 표정에 남지 않는다', (
    tester,
  ) async {
    final pending = Completer<Map<String, dynamic>>();
    final api = _Api((_) => pending.future);
    await chat(tester, api);
    await send(tester, '내일 병원 검사가 있어요');
    await tester.pump(const Duration(milliseconds: 500));
    expect(assets(tester).last, endsWith('thinking.png'));
    pending.complete(
      output(
        expression: 'profile',
        emotion: 'joy',
        intent: 'celebrate',
        text: '잘될 거예요.',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(assets(tester).last, endsWith('neutral.png'));
    expect(
      find.byWidgetPredicate(
        (w) => w is ChatBubble && w.text == '답변을 생각하고 있어요…',
      ),
      findsNothing,
    );
    final displayed =
        tester
            .widgetList<Image>(
              find.descendant(
                of: find.byType(CounselorAvatar).last,
                matching: find.byType(Image),
              ),
            )
            .single;
    expect((displayed.image as AssetImage).assetName, endsWith('neutral.png'));
  });

  testWidgets('모델이 최종 응답에 thinking을 명시한 경우에는 대기 종료 후에도 유지할 수 있다', (
    tester,
  ) async {
    final pending = Completer<Map<String, dynamic>>();
    await chat(tester, _Api((_) => pending.future));
    await send(tester, '어떤 선택을 할지 함께 생각해보고 싶어요');
    await tester.pump(const Duration(milliseconds: 500));
    pending.complete(
      output(expression: 'thinking', emotion: 'anxiety', intent: 'explore'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(assets(tester).last, endsWith('thinking.png'));
    expect(
      find.byWidgetPredicate(
        (w) => w is ChatBubble && w.text == '답변을 생각하고 있어요…',
      ),
      findsNothing,
    );
  });

  testWidgets('시간이 지난 이전 응답의 표정이 새 응답을 덮어쓰지 않는다', (tester) async {
    final old = Completer<Map<String, dynamic>>();
    final api = _Api(
      (i) =>
          i == 0
              ? old.future
              : Future.value(
                output(
                  expression: 'warm_smile',
                  emotion: 'relief',
                  intent: 'encourage',
                  text: '편해졌다는 말씀을 들었어요.',
                ),
              ),
    );
    await chat(tester, api);
    await send(tester, '요즘 걱정이 자꾸 생겨요');
    await tester.pump(const Duration(seconds: 9));
    await tester.pump(const Duration(milliseconds: 400));
    await send(tester, '지금은 조금 편해졌어요');
    expect(api.calls, 2);
    expect(assets(tester).last, endsWith('warm_smile.png'));
    old.complete(
      output(expression: 'profile', emotion: 'joy', intent: 'celebrate'),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(assets(tester).last, endsWith('warm_smile.png'));
  });
}
