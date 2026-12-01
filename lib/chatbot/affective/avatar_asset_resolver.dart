import 'affect_signal.dart';

/// 허용된 8개 표정 ID를 기존 이미지 파일에 연결한다.
class AvatarAssetResolver {
  static const String _dir = 'assets/npc_images';

  static const Map<AvatarExpression, List<String>> variants = {
    AvatarExpression.neutral: ['$_dir/counselor_profile_neutral.png'],
    AvatarExpression.careful: ['$_dir/counselor_profile_careful.png'],
    AvatarExpression.reassure: ['$_dir/counselor_profile_reassure.png'],
    AvatarExpression.sad: ['$_dir/counselor_profile_sad.png'],
    AvatarExpression.surprised: ['$_dir/counselor_profile_surprised.png'],
    AvatarExpression.thinking: ['$_dir/counselor_profile_thinking.png'],
    AvatarExpression.warmSmile: ['$_dir/counselor_profile_warm_smile.png'],
    AvatarExpression.profile: ['$_dir/counselor_profile.png'],
  };

  static const List<String> unusedAssets = [];
  static Iterable<String> get allAssets =>
      variants.values.expand((paths) => paths);

  const AvatarAssetResolver();

  /// 표정에 해당하는 이미지 경로.
  ///
  /// [variantIndex] 를 주면 같은 표정 안에서 변형을 고를 수 있다. 무작위로 고르지
  /// 않는다. 같은 입력에 같은 화면이 나와야 테스트와 재현이 가능하다.
  String resolve(AvatarExpression expression, {int variantIndex = 0}) {
    final options = variants[expression]!;
    return options[variantIndex % options.length];
  }

  /// 앱 시작 시 쓰는 기본 이미지.
  String get defaultAsset => resolve(AvatarExpression.neutral);
}
