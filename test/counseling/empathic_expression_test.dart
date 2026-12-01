import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/chatbot/affective/affect_signal.dart';
import 'package:gad_app_team/chatbot/affective/empathic_presentation.dart';
import 'package:gad_app_team/data/api/counseling_respond_api.dart';
import 'package:gad_app_team/data/counseling/counseling_models.dart';
import 'package:gad_app_team/data/counseling/local_cbt_knowledge_repository.dart';
import 'package:gad_app_team/features/assistant/app_guide/local_app_guide_repository.dart';
import 'package:gad_app_team/features/counseling/counseling_harness.dart';
import 'package:gad_app_team/features/counseling/counseling_provider.dart';
import 'package:gad_app_team/features/counseling/llm_led/llm_led_contract.dart';
import 'package:gad_app_team/features/counseling/mock_llm_service.dart';
import 'package:gad_app_team/features/counseling/safety_gate.dart';

Map<String, dynamic> output({
  Object? expression = 'neutral',
  String emotion = 'unknown',
  String intent = 'listen',
  String text = '그 일이 마음에 남아 있으셨군요.',
}) => {
  'output': {
    'domain': 'counseling',
    'dialogue_moves': ['acknowledge', 'listen'],
    'intervention': null,
    'used_user_fact_ids': [],
    'used_app_fact_ids': [],
    'definition_id': null,
    'session_action': 'continue',
    'statement': text,
    'question': null,
    'user_emotion': emotion,
    'response_intent': intent,
    'expression': expression,
  },
};

class ExpressionApi implements CounselingRespondApi {
  final List<Map<String, dynamic>> answers;
  int calls = 0;
  ExpressionApi(this.answers);
  @override
  Future<Map<String, dynamic>> respond(
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 8),
  }) async => answers[(calls++).clamp(0, answers.length - 1)];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LocalCbtKnowledgeRepository knowledge;
  late LocalAppGuideRepository guide;
  setUpAll(() async {
    knowledge = LocalCbtKnowledgeRepository(
      loadAsset: (path) => File(path).readAsString(),
    );
    guide = LocalAppGuideRepository(
      loadAsset: (path) => File(path).readAsString(),
    );
    await knowledge.initialize();
    await guide.initialize();
  });
  CounselingProvider provider(ExpressionApi api) {
    final llm = MockLlmService();
    return CounselingProvider(
      knowledgeRepository: knowledge,
      appGuideRepository: guide,
      currentWeek: 7,
      llmLedApi: api,
      harness: CounselingHarness.deterministic(
        llm: llm,
        safetyGate: const KeywordSafetyGate(),
        knowledgeRepository: knowledge,
      ),
    );
  }

  test('실제 모델의 합성 응답이 기존 본문 검증과 표정 계약을 함께 통과한다', () {
    final fixture = jsonDecode(
      File(
        'test/counseling/regression/fixtures/empathic_expression_respond_v18.json',
      ).readAsStringSync(),
    );
    final expected = {
      'comfort': 'reassure',
      'explore': 'thinking',
      'unexpected_good': 'surprised',
    };
    for (final item in fixture['cases']) {
      final context = LlmLedContext.build(
        requestId: 'live-fixture',
        session: CounselingSessionState(
          sessionId: 'live-fixture',
          currentWeek: 2,
        ),
        userMessage: item['input'] as String,
        knowledge: knowledge,
        appGuide: guide,
      );
      final parsed = LlmLedOutput.tryParse(item['output'])!;
      expect(
        LlmLedValidator.validate(parsed, context),
        isEmpty,
        reason: item['case'] as String,
      );
      expect(parsed.expression.id, expected[item['case']]);
    }
  });

  test('허용된 ID는 8개이며 잘못된 값은 답변을 버리지 않고 중립으로 표시한다', () {
    expect(AvatarExpression.values.map((e) => e.id).toSet(), {
      'neutral',
      'careful',
      'reassure',
      'sad',
      'surprised',
      'thinking',
      'warm_smile',
      'profile',
    });
    for (final bad in [null, 'not-a-face', [], 3, {}]) {
      final o = LlmLedOutput.tryParse(output(expression: bad)['output']);
      expect(o, isNotNull);
      expect(o!.expression, AvatarExpression.neutral);
      expect(o.text, '그 일이 마음에 남아 있으셨군요.');
    }
    final raw = output()['output'] as Map;
    raw.remove('expression');
    expect(LlmLedOutput.tryParse(raw)!.expression, AvatarExpression.neutral);
  });
  test('7주차 실제 합성 응답에서 확인 질문·숙고·위로를 구분한다', () {
    final fixture = jsonDecode(
      File(
        'test/counseling/regression/fixtures/empathic_expression_respond_v19.json',
      ).readAsStringSync(),
    );
    final expected = {
      'initial': 'careful',
      'followup': 'careful',
      'social': 'careful',
      'reflection': 'thinking',
      'comfort': 'reassure',
    };
    for (final item in fixture['cases']) {
      final history = [
        for (var i = 0; i < (item['history'] as List).length; i++)
          CounselingMessage(
            id: 'fixture-$i',
            role: item['history'][i]['role'] as String,
            text: item['history'][i]['text'] as String,
            createdAt: DateTime(2026),
          ),
      ];
      final context = LlmLedContext.build(
        requestId: 'v19-fixture',
        session: CounselingSessionState(
          sessionId: 'fixture',
          currentWeek: 7,
          messages: history,
        ),
        userMessage: item['input'] as String,
        knowledge: knowledge,
        appGuide: guide,
      );
      final parsed = LlmLedOutput.tryParse(item['output'])!;
      expect(
        LlmLedValidator.validate(parsed, context),
        isEmpty,
        reason: item['case'] as String,
      );
      expect(parsed.expression.id, expected[item['case']]);
    }
  });

  test('일반 공감·확인 질문을 숙고 표정으로 고정하지 않는다', () {
    for (final row in [
      ('clarify', 'anxiety', 'careful'),
      ('empathize', 'anxiety', 'careful'),
      ('comfort', 'anxiety', 'reassure'),
      ('empathize', 'sadness', 'sad'),
      ('listen', 'neutral', 'neutral'),
      ('explore', 'anxiety', 'thinking'),
    ]) {
      final parsed =
          LlmLedOutput.tryParse(
            output(
              expression: 'thinking',
              emotion: row.$2,
              intent: row.$1,
            )['output'],
          )!;
      expect(parsed.expression.id, row.$3);
      expect(parsed.text, '그 일이 마음에 남아 있으셨군요.');
    }
  });

  test('동일한 슬픔에도 최종 응답 의도에 따라 서로 다른 표정을 쓸 수 있다', () {
    for (final pair in [
      ('empathize', 'sad'),
      ('comfort', 'reassure'),
      ('explore', 'thinking'),
    ]) {
      final o =
          LlmLedOutput.tryParse(
            output(
              expression: pair.$2,
              emotion: 'sadness',
              intent: pair.$1,
            )['output'],
          )!;
      expect(o.expression.id, pair.$2);
    }
    expect(
      EmpathicPresentation.fromJson({
        'expression': 'surprised',
        'user_emotion': 'joy',
        'response_intent': 'positive_surprise',
      }),
      AvatarExpression.surprised,
    );
    expect(
      EmpathicPresentation.fromJson({
        'expression': 'profile',
        'user_emotion': 'joy',
        'response_intent': 'celebrate',
      }),
      AvatarExpression.profile,
    );
    expect(
      EmpathicPresentation.fromJson({
        'expression': 'surprised',
        'user_emotion': 'sadness',
        'response_intent': 'empathize',
      }),
      AvatarExpression.sad,
    );
    expect(
      EmpathicPresentation.fromJson({
        'expression': 'warm_smile',
        'user_emotion': 'anxiety',
        'emotion_intensity': 'high',
      }),
      AvatarExpression.careful,
    );
  });
  test('채택된 응답만 표정을 바꾸고 내부 분석은 메시지와 기록에 추가하지 않는다', () async {
    final api = ExpressionApi([
      output(expression: 'sad', emotion: 'sadness', intent: 'empathize'),
      output(
        expression: 'reassure',
        emotion: 'sadness',
        intent: 'comfort',
        text: '그 마음을 혼자 감당하기 버거우셨겠어요.',
      ),
    ]);
    final p = provider(api);
    addTearDown(p.dispose);
    await p.initialize();
    await p.sendMessage('아무도 제 마음을 이해하지 못해서 외로워요');
    expect(p.lastAvatarExpression, AvatarExpression.sad);
    final firstMessageId = p.messages.last.id;
    await p.sendMessage('여전히 혼자인 것 같아요');
    expect(p.lastAvatarExpression, AvatarExpression.reassure);
    expect(p.avatarExpressionForMessage(firstMessageId), AvatarExpression.sad);
    expect(
      p.avatarExpressionForMessage(p.messages.last.id),
      AvatarExpression.reassure,
    );
    expect(p.avatarExpressionForMessage('unknown'), AvatarExpression.neutral);
    expect(api.calls, 2);
    expect(p.messages.last.text, isNot(contains('sadness')));
    expect(p.messages.last.text, isNot(contains('response_intent')));
    await p.reset();
    expect(
      p.avatarExpressionForMessage(firstMessageId),
      AvatarExpression.neutral,
    );
    expect(
      p.avatarExpressionForMessage(p.messages.last.id),
      AvatarExpression.profile,
    );
  });
  test('본문 검증에서 거절한 응답의 밝은 표정은 대체 응답에 남지 않는다', () async {
    final api = ExpressionApi([
      output(
        expression: 'profile',
        emotion: 'joy',
        intent: 'celebrate',
        text: '잘될 거예요.',
      ),
    ]);
    final p = provider(api);
    addTearDown(p.dispose);
    await p.initialize();
    await p.sendMessage('회사에 가면 혼날 것 같아 걱정돼요');
    expect(p.lastAvatarExpression, isNot(AvatarExpression.profile));
    expect(p.messages.last.text, isNot(contains('잘될 거예요')));
  });
  test('위기 응답은 모델 호출과 표정 연출보다 먼저 처리한다', () async {
    final api = ExpressionApi([output(expression: 'profile', intent: 'greet')]);
    final p = provider(api);
    addTearDown(p.dispose);
    await p.initialize();
    await p.sendMessage('죽고 싶어요');
    expect(api.calls, 0);
    expect(p.lastAvatarExpression, AvatarExpression.neutral);
  });
}
