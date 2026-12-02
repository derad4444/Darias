import 'package:flutter_test/flutter_test.dart';
import 'package:darias/core/constants/growth_level.dart';
import 'package:darias/data/models/badge_model.dart';
import 'package:darias/presentation/widgets/character/element_effect_widget.dart';
import 'package:darias/presentation/widgets/force_update_gate.dart';

void main() {
  group('成長段階の読み方', () {
    test('growthLevel が無い人は growthStage から換算する', () {
      expect(growthLevelFromUserData(null), 0);
      expect(growthLevelFromUserData({'growthStage': 1}), 2);
      expect(growthLevelFromUserData({'growthStage': 2}), 4);
    });

    test('仮の元素の段階は growthStage が0のまま', () {
      expect(growthLevelFromUserData({'growthLevel': 1, 'growthStage': 0}), 1);
      expect(growthLevelFromUserData({'growthLevel': 3, 'growthStage': 1}), 3);
    });

    test('古い版の性格リセット（growthStage だけ0）はリセットとみなす', () {
      expect(growthLevelFromUserData({'growthLevel': 4, 'growthStage': 0}), 0);
    });

    test('古い版向けの growthStage', () {
      expect([0, 1, 2, 3, 4].map(growthStageFromLevel).toList(), [0, 0, 1, 1, 2]);
    });
  });

  group('次の段階までの数', () {
    BadgeState stateOf(List<String> slots) => BadgeState(answeredSlots: slots.toSet());

    test('5軸に1問ずつで段階1に必要な数がそろう', () {
      final s = stateOf(['r1_energy_a', 'r1_judgment_a', 'r1_processing_a', 'r1_relationship_a', 'r1_lifestyle_a']);
      expect(s.progressToNextLevel(0), 5);
      expect(s.questionsToReach(kUnlockLevel), 5);
    });

    test('同じ軸に2問答えても、ほかの軸の不足は減らない', () {
      final s = stateOf(['r1_energy_a', 'r1_energy_b']);
      expect(s.progressToNextLevel(0), 1);
      expect(s.questionsToReach(1), 4);
      expect(s.questionsToReach(kUnlockLevel), 8);
    });
  });

  group('画像', () {
    test('新しい段階の画像が無いあいだは1つ下の段階の画像で出す', () {
      String path(int level) => characterGrowthAssetPath(growthLevel: level, element: '炎', gender: '男性');
      expect(path(0), endsWith('/赤ちゃん.png'));
      expect(path(1), kHasProvisionalBabyImages ? endsWith('/赤ちゃん_炎.png') : endsWith('/赤ちゃん.png'));
      expect(path(2), endsWith('/幼少期_炎.png'));
      expect(path(3), kHasYouthImages ? endsWith('/少年期_炎.png') : endsWith('/幼少期_炎.png'));
      expect(path(4), endsWith('/成人_男性_炎.png'));
      // 無の元素の赤ちゃんは元素なしの赤ちゃんと同じ画像
      expect(characterGrowthAssetPath(growthLevel: 1, element: '無', gender: '女性'), endsWith('/赤ちゃん.png'));
      expect(characterGrowthAssetPath(growthLevel: 3, element: '無', gender: '女性'), endsWith('/少年期_無.png'));
    });
  });

  group('バージョンの比較', () {
    test('古いかどうか', () {
      expect(isVersionLower('3.14.3', '3.15.0'), isTrue);
      expect(isVersionLower('3.15.0', '3.15.0'), isFalse);
      expect(isVersionLower('3.15.1', '3.15.0'), isFalse);
      expect(isVersionLower('3.9.0', '3.10.0'), isTrue);
      expect(isVersionLower('4.0.0+50', '3.15.0'), isFalse);
    });
  });
}
