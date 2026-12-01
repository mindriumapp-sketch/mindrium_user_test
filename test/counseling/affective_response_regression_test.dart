import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/chatbot/affective/affect_signal.dart';
import 'package:gad_app_team/chatbot/affective/affect_signal_detector.dart';
import 'package:gad_app_team/chatbot/affective/affective_adapter.dart';
import 'package:gad_app_team/chatbot/affective/avatar_selector.dart';
import 'package:gad_app_team/chatbot/affective/response_move.dart';
import 'package:gad_app_team/features/counseling/counseling_state.dart';
import 'package:gad_app_team/features/counseling/safety_gate.dart';

void main() {
  const detector = AffectSignalDetector();
  const adapter = AffectiveAdapter();
  AvatarExpression respond(
    String text, {
    ResponseMove move = ResponseMove.empathize,
    bool? credited,
  }) => adapter.respond(
    signal: detector.detect(userMessage: text),
    move: move,
    state: CounselingState.intervention,
    interventionCredited: credited,
  );

  test('호전 표현의 부정 단어를 중복 감지하지 않고 남은 괴로움은 우선한다', () {
    for (final text in ['덜 불안해요', '덜불안해요', '전보다 덜 힘들어요']) {
      expect(
        detector.detect(userMessage: text).label,
        AffectLabel.positive,
        reason: text,
      );
      expect(respond(text), AvatarExpression.encouraging, reason: text);
    }
    expect(respond('덜 불안하지만 아직 너무 속상해요'), AvatarExpression.concerned);
    expect(respond('전보다 나아졌지만 아직 너무 걱정돼요'), AvatarExpression.concerned);
    expect(respond('괜찮지 않아요'), AvatarExpression.concerned);
  });

  test('일반적인 걱정과 강한 불안은 서로 다른 표정으로 공감한다', () {
    expect(respond('내일 발표가 걱정돼요'), AvatarExpression.warm);
    expect(respond('너무 불안해서 잠을 못 자겠어요'), AvatarExpression.concerned);
    expect(
      detector.detect(userMessage: '말을 더듬어서 놀림감이 될 것 같아요').label,
      AffectLabel.anxious,
    );
    expect(
      detector.detect(userMessage: '또 실수하면 어떡하죠?').label,
      AffectLabel.anxious,
    );
    expect(
      respond('실수할까 봐 걱정돼요', move: ResponseMove.other),
      AvatarExpression.attentive,
    );
  });

  test('인정하지 못한 기법 답을 성공한 답처럼 큰 미소로 표현하지 않는다', () {
    expect(
      respond('잘 모르겠어요', move: ResponseMove.integrate, credited: false),
      AvatarExpression.warm,
    );
    expect(
      respond(
        '준비한 건 차근차근 설명할 수 있어요',
        move: ResponseMove.integrate,
        credited: true,
      ),
      AvatarExpression.encouraging,
    );
    expect(
      respond('그래도 아직 걱정돼요', move: ResponseMove.integrate, credited: true),
      AvatarExpression.attentive,
    );
  });

  test('실제 응답 경로도 현재 측정값의 변화와 안전 분기를 따른다', () {
    const signal = AffectSignal(
      label: AffectLabel.anxious,
      confidence: 0.8,
      sud: 4,
      trajectory: AffectTrajectory.improving,
    );
    expect(signal.copyWith(streak: 2).trajectory, AffectTrajectory.improving);
    expect(
      adapter.respond(
        signal: signal,
        move: ResponseMove.empathize,
        state: CounselingState.reflect,
      ),
      AvatarExpression.encouraging,
    );
    expect(
      adapter.respond(
        signal: signal,
        move: ResponseMove.empathize,
        state: CounselingState.reflect,
        safetyLevel: SafetyLevel.crisis,
      ),
      AvatarExpression.attentive,
    );
  });

  test('한 세션에서 의미에 따라 실제 이미지가 달라지고 같은 의미는 유지된다', () {
    final selector = AvatarSelector();
    final ordinary = selector.update(respond('내일 발표가 걱정돼요'));
    final intense = selector.update(respond('너무 불안해서 잠을 못 자겠어요'));
    final relief = selector.update(respond('이제 덜 불안해요'));
    expect({ordinary, intense, relief}.length, 3);
    expect(selector.update(respond('이제 덜 불안해요')), relief);
  });
}
