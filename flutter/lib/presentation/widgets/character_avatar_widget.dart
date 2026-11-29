import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/badge_provider.dart';
import '../providers/character_provider.dart';
import 'character/element_effect_widget.dart' show characterGrowthAssetPath;

/// キャラクターの成長段階画像を丸く切り抜いて表示するアバターウィジェット
class CharacterAvatarWidget extends ConsumerWidget {
  final String userId;
  final double size;
  final String fallbackText;
  final Color fallbackBackgroundColor;
  final Color fallbackTextColor;

  const CharacterAvatarWidget({
    super.key,
    required this.userId,
    required this.size,
    this.fallbackText = '?',
    this.fallbackBackgroundColor = const Color(0xFFE0E0E0),
    this.fallbackTextColor = const Color(0xFF757575),
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUserId = ref.watch(currentUserIdProvider);

    // 自分のアバター: 成長段階をリアルタイム取得
    if (userId == currentUserId) {
      final growthLevel = ref.watch(growthLevelProvider).valueOrNull ?? 0;
      final detailsAsync = ref.watch(characterDetailsProvider);
      return detailsAsync.when(
        loading: () => _FallbackAvatar(
          size: size,
          text: fallbackText,
          backgroundColor: fallbackBackgroundColor,
          textColor: fallbackTextColor,
        ),
        error: (_, __) => _FallbackAvatar(
          size: size,
          text: fallbackText,
          backgroundColor: fallbackBackgroundColor,
          textColor: fallbackTextColor,
        ),
        data: (details) {
          final assetPath = characterGrowthAssetPath(
            growthLevel: growthLevel,
            element: details?.element,
            gender: details?.gender,
          );
          return _GrowthAvatarClip(assetPath: assetPath, size: size);
        },
      );
    }

    // フレンドなど他ユーザーのアバター: その人の成長段階の画像
    final detailsAsync = ref.watch(userCharacterDetailsProvider(userId));
    return detailsAsync.when(
      loading: () => _FallbackAvatar(
        size: size,
        text: fallbackText,
        backgroundColor: fallbackBackgroundColor,
        textColor: fallbackTextColor,
      ),
      error: (_, __) => _FallbackAvatar(
        size: size,
        text: fallbackText,
        backgroundColor: fallbackBackgroundColor,
        textColor: fallbackTextColor,
      ),
      data: (details) {
        // 段階が0（未設定）でも element があれば、旧方式（回数制）で元素が決まった人なので幼少期として扱う
        // （新方式では元素が決まるのは段階1から。段階1の人は growthLevel=1 が入っている）
        int level = details?.growthLevel ?? 0;
        if (level == 0 && details?.element != null) level = kUnlockLevel;
        final assetPath = characterGrowthAssetPath(
          growthLevel: level,
          element: details?.element,
          gender: details?.gender,
        );
        return _GrowthAvatarClip(assetPath: assetPath, size: size);
      },
    );
  }
}

/// 成長ステージ画像を顔中心で円形クリップして表示
/// 1.8倍ズーム＋上部中心で顔〜胸付近を表示
class _GrowthAvatarClip extends StatelessWidget {
  final String assetPath;
  final double size;

  const _GrowthAvatarClip({required this.assetPath, required this.size});

  @override
  Widget build(BuildContext context) {
    final zoomed = size * 1.8;
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: OverflowBox(
          maxWidth: zoomed,
          maxHeight: zoomed,
          alignment: Alignment.topCenter,
          child: Image.asset(
            assetPath,
            width: zoomed,
            height: zoomed,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => CircleAvatar(
              radius: size / 2,
              backgroundColor: const Color(0xFFE0E0E0),
              child: Icon(Icons.person, size: size * 0.55, color: const Color(0xFF757575)),
            ),
          ),
        ),
      ),
    );
  }
}

/// フォールバック用シンプルなCircleAvatar
class _FallbackAvatar extends StatelessWidget {
  final double size;
  final String text;
  final Color backgroundColor;
  final Color textColor;

  const _FallbackAvatar({
    required this.size,
    required this.text,
    required this.backgroundColor,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: backgroundColor,
      child: text == '__icon_person__'
          ? Icon(Icons.person, color: textColor, size: size * 0.55)
          : Text(
              text,
              style: TextStyle(
                fontSize: size * 0.42,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
    );
  }
}
