import 'affect_signal.dart';
import 'response_move.dart';

/// 모드는 화면에만 영향을 준다. 프롬프트와 상담 답변 생성은 동일하다.
enum AvatarMode {
  static,
  adaptive;

  static AvatarMode get configured =>
      const String.fromEnvironment(
                'COUNSELING_AVATAR_MODE',
                defaultValue: 'adaptive',
              ) ==
              'static'
          ? AvatarMode.static
          : AvatarMode.adaptive;
}

/// 현재 턴에서만 쓰는 표시 정보. 감정 추정과 의도는 기록에 저장하지 않는다.
class EmpathicPresentation {
  static const negativeEmotions = {
    'anxiety',
    'sadness',
    'loneliness',
    'shame',
    'anger',
    'overwhelmed',
  };

  static AvatarExpression fromJson(Map json) {
    var expression = AvatarExpression.fromId(json['expression']);
    final emotion = json['user_emotion'];
    final intent = json['response_intent'];
    final negative = negativeEmotions.contains(emotion);
    final severe = json['emotion_intensity'] == 'high' && emotion != 'joy';
    if (expression == AvatarExpression.thinking && intent != 'explore') {
      if (intent == 'comfort') {
        expression = AvatarExpression.reassure;
      } else if ((intent == 'empathize' || intent == 'clarify') && negative) {
        expression =
            emotion == 'sadness' || emotion == 'loneliness'
                ? AvatarExpression.sad
                : AvatarExpression.careful;
      } else {
        expression = AvatarExpression.neutral;
      }
    }
    if ((negative || severe) &&
        (expression == AvatarExpression.profile ||
            expression == AvatarExpression.surprised ||
            (severe && expression == AvatarExpression.warmSmile))) {
      return emotion == 'sadness' || emotion == 'loneliness'
          ? AvatarExpression.sad
          : AvatarExpression.careful;
    }
    if (expression == AvatarExpression.surprised &&
        (emotion != 'joy' || intent != 'positive_surprise')) {
      return AvatarExpression.neutral;
    }
    if (expression == AvatarExpression.profile &&
        intent != 'greet' &&
        intent != 'celebrate') {
      return AvatarExpression.neutral;
    }
    return expression;
  }

  /// 모델 없이 확정한 응답은 최종 발화 행위만 사용한다. 감정 분류 호출은 하지 않는다.
  static AvatarExpression fallback(
    ResponseMove move, {
    bool? credited,
    bool exploring = false,
  }) {
    switch (move) {
      case ResponseMove.repair:
        return AvatarExpression.careful;
      case ResponseMove.empathize:
      case ResponseMove.closing:
        return AvatarExpression.reassure;
      case ResponseMove.integrate:
        return credited == true
            ? AvatarExpression.warmSmile
            : AvatarExpression.reassure;
      case ResponseMove.appGuide:
        return AvatarExpression.neutral;
      case ResponseMove.other:
        return exploring ? AvatarExpression.thinking : AvatarExpression.neutral;
    }
  }
}
