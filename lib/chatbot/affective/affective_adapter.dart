import 'package:gad_app_team/features/counseling/counseling_state.dart';
import 'package:gad_app_team/features/counseling/safety_gate.dart';

import 'affect_signal.dart';
import 'response_move.dart';

/// 예전 어휘·단계 중심 규칙의 호환 어댑터. 현재 화면은 LLM 표정을 사용한다.
///
/// 핵심 규칙: 사용자의 감정을 그대로 되비추지 않는다.
/// distressed 사용자에게 상담사가 distressed 표정을 보이면 안 된다. concerned 다.
class AffectiveAdapter {
  final AffectivePolicy policy;

  const AffectiveAdapter({this.policy = AffectivePolicy.defaults});

  AvatarExpression adapt({
    required AffectSignal signal,
    required CounselingState state,
    SafetyLevel safetyLevel = SafetyLevel.normal,
  }) {
    // 위기 상황에서는 표정을 극적으로 쓰지 않는다. 연출은 안전을 돕지 않는다.
    if (safetyLevel != SafetyLevel.normal) return AvatarExpression.attentive;

    // 라벨이 계속 anxious 여도 불안이 내려가는 중이면 격려가 맞다.
    // 궤적을 보지 않으면 세 턴 내내 같은 표정에 머문다.
    if (signal.trajectory == AffectTrajectory.improving &&
        signal.label != AffectLabel.distressed) {
      return AvatarExpression.encouraging;
    }

    final base = _baseFor(state);

    // 신호가 충분히 뚜렷하면 단계 기본값 대신 신호를 따른다.
    if (signal.confidence >= policy.spikeThreshold || signal.spike) {
      final fromSignal = _fromSignal(signal.label);
      if (fromSignal != null) return fromSignal;
    }

    // 같은 표정이 오래 이어지면 한 번 바꿔 준다. 굳은 표정이 계속되면 부자연스럽다.
    if (signal.streak >= policy.streakThreshold) {
      final relief = _reliefFor(base);
      if (relief != null) return relief;
    }

    return base;
  }

  /// 두 박자 표정의 첫 박자: 사용자가 보낸 직후, 답을 기다리는 동안 듣는 얼굴.
  AvatarExpression listening() => AvatarExpression.attentive;

  /// 두 박자 표정의 두 번째 박자: 최종 응답이 확정되는 순간, 사용자 정서 단서 ×
  /// 실제로 나간 응답의 행동으로 정한다. 단서 하나만으로 표정을 바꾸지 않는다.
  /// 같은 상황이 이어지면 같은 표정을 유지한다(다양성을 위해 의미를 바꾸지 않는다).
  AvatarExpression respond({
    required AffectSignal signal,
    required ResponseMove move,
    required CounselingState state,
    SafetyLevel safetyLevel = SafetyLevel.normal,
    String? replyText,
    bool? interventionCredited,
  }) {
    if (safetyLevel != SafetyLevel.normal) return AvatarExpression.attentive;
    if (move == ResponseMove.repair) return AvatarExpression.concerned;
    if (signal.label == AffectLabel.distressed) return AvatarExpression.concerned;
    if (signal.trajectory == AffectTrajectory.improving) {
      return AvatarExpression.encouraging;
    }
    if (signal.label == AffectLabel.anxious &&
        signal.confidence >= policy.spikeThreshold) {
      return AvatarExpression.concerned;
    }
    if (move == ResponseMove.appGuide || move == ResponseMove.closing) {
      return AvatarExpression.warm;
    }
    if (signal.label == AffectLabel.anxious) {
      if (move == ResponseMove.empathize) return AvatarExpression.warm;
      // 기법 단계의 기본 미소가 사용자의 현재 걱정을 덮지 않게 한다.
      return AvatarExpression.attentive;
    }
    if (signal.label == AffectLabel.positive) return AvatarExpression.encouraging;
    if (move == ResponseMove.integrate) {
      return interventionCredited == false
          ? AvatarExpression.warm : AvatarExpression.encouraging;
    }
    // 보조 신호 (예전 규칙에서 가져옴): 앞의 규칙이 정하지 못했을 때만 상담사
    // 답의 톤을 본다. 추가 모델 호출 없이 어휘로만 본다.
    final tone = _replyTone(replyText);
    if (tone != null) return tone;
    return _baseFor(state);
  }

  static final RegExp _pityTone = RegExp(r'(미안|죄송|안타깝|속상하셨|힘드셨|마음이 아프|괴로우셨)');
  static final RegExp _praiseTone = RegExp(r'(다행|잘하셨|해내셨|좋은 방법|멋지|훌륭|대단|좋아지)');
  static final RegExp _comfortTone = RegExp(r'(이해해요|이해합니다|그럴 수 있|자연스러운|충분히|괜찮아요|고마워요|감사합니다)');

  AvatarExpression? _replyTone(String? reply) {
    if (reply == null || reply.isEmpty) return null;
    if (_pityTone.hasMatch(reply)) return AvatarExpression.concerned;
    if (_praiseTone.hasMatch(reply)) return AvatarExpression.encouraging;
    if (_comfortTone.hasMatch(reply)) return AvatarExpression.warm;
    return null;
  }

  /// 상담 단계가 정하는 기본 태도.
  AvatarExpression _baseFor(CounselingState state) {
    switch (state) {
      case CounselingState.checkIn:
        return AvatarExpression.warm;
      case CounselingState.explore:
        return AvatarExpression.attentive;
      case CounselingState.reflect:
        return AvatarExpression.attentive;
      case CounselingState.intervention:
        return AvatarExpression.encouraging;
      case CounselingState.closing:
        return AvatarExpression.warm;
    }
  }

  /// 사용자 신호 → 상담사 태도. 미러링이 아니라 대응이다.
  AvatarExpression? _fromSignal(AffectLabel label) {
    switch (label) {
      case AffectLabel.distressed:
        return AvatarExpression.concerned;
      case AffectLabel.anxious:
        return AvatarExpression.attentive;
      case AffectLabel.positive:
        return AvatarExpression.encouraging;
      case AffectLabel.neutral:
        return AvatarExpression.warm;
      case AffectLabel.uncertain:
        return null;
    }
  }

  /// 연속 유지를 끊을 때 쓰는 대체 표정. 의미가 크게 달라지지 않는 쪽으로 옮긴다.
  AvatarExpression? _reliefFor(AvatarExpression current) {
    switch (current) {
      case AvatarExpression.warm:
        return AvatarExpression.neutral;
      case AvatarExpression.attentive:
        return AvatarExpression.warm;
      case AvatarExpression.encouraging:
        return AvatarExpression.warm;
      case AvatarExpression.careful:
      case AvatarExpression.surprised:
      case AvatarExpression.profile:
      case AvatarExpression.concerned:
        // 걱정하는 표정은 유지되는 편이 자연스럽다. 억지로 바꾸지 않는다.
        return null;
      case AvatarExpression.neutral:
        return AvatarExpression.warm;
    }
  }
}
