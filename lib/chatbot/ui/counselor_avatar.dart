import 'package:flutter/material.dart';
import '../affective/avatar_asset_resolver.dart';

/// 같은 크기의 원 안에서만 전환한다. 이미지 실패는 상담 UI로 전파하지 않는다.
class CounselorAvatar extends StatelessWidget {
  final String assetPath;
  final double size;
  const CounselorAvatar({super.key, required this.assetPath, this.size = 64});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    final reduceMotion =
        media?.disableAnimations == true || media?.accessibleNavigation == true;
    return Semantics(
      label: 'AI 상담사',
      image: true,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: ClipOval(
            child: AnimatedSwitcher(
              duration:
                  reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 300),
              switchInCurve: Curves.easeInOut,
              switchOutCurve: Curves.easeInOut,
              layoutBuilder:
                  (current, previous) => Stack(
                    fit: StackFit.expand,
                    children: [...previous, if (current != null) current],
                  ),
              child: _AvatarImage(
                key: ValueKey(assetPath),
                assetPath: assetPath,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AvatarImage extends StatelessWidget {
  final String assetPath;
  const _AvatarImage({super.key, required this.assetPath});
  @override
  Widget build(BuildContext context) => Image.asset(
    assetPath,
    fit: BoxFit.cover,
    alignment: Alignment.center,
    gaplessPlayback: true,
    errorBuilder: (context, error, stack) {
      final fallback = const AvatarAssetResolver().defaultAsset;
      if (assetPath != fallback) {
        return Image.asset(
          fallback,
          fit: BoxFit.cover,
          errorBuilder: (_, error, stack) => const _Placeholder(),
        );
      }
      return const _Placeholder();
    },
  );
}

class _Placeholder extends StatelessWidget {
  const _Placeholder();
  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0xffeee9e2),
    child: Center(child: Icon(Icons.person_outline, color: Color(0xff625a50))),
  );
}
