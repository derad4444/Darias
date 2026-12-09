import 'package:darias/core/constants/badges.dart';
import 'package:darias/data/models/badge_model.dart';
import 'package:flutter_test/flutter_test.dart';

BadgeState stateOf(Iterable<String> slots, {List<String> retake = const []}) => BadgeState.fromMap({
      'slots': {for (final s in slots) s: {'score': 1}},
      if (retake.isNotEmpty) 'retake': {'badge': 'r1_energy', 'slots': retake, 'answers': {}},
    });

void main() {
  test('1問ごとに1段階のバッジが取れる', () {
    final s = stateOf(['r1_energy_b']);
    expect(s.isTierBadgeEarned(const TierBadge('energy', 1)), isTrue);
    expect(s.isTierBadgeEarned(const TierBadge('energy', 2)), isFalse);
    expect(s.currentTier, 1);
    expect(s.earnedCountOfTier(1), 1);
  });

  test('5つそろうと次の段階が開く', () {
    final s = stateOf([for (final a in kBadgeAxes) 'r1_${a}_a']);
    expect(s.isTierComplete(1), isTrue);
    expect(s.currentTier, 2);
    expect(s.isTierOpen(2), isTrue);
    expect(s.isTierOpen(3), isFalse);
  });

  test('全部取れたら currentTier は null', () {
    final s = stateOf([
      for (final a in kBadgeAxes)
        for (final r in [1, 2])
          for (final x in ['a', 'b']) 'r${r}_${a}_$x',
    ]);
    expect(s.currentTier, isNull);
  });

  test('答え直す枠は答えた順（第1弾→第2弾、a→b）の段階の番号', () {
    final s = stateOf(['r1_energy_b', 'r1_energy_a', 'r2_energy_b']);
    expect(s.retakeSlotOf(const TierBadge('energy', 1)), 'r1_energy_a');
    expect(s.retakeSlotOf(const TierBadge('energy', 2)), 'r1_energy_b');
    expect(s.retakeSlotOf(const TierBadge('energy', 3)), 'r2_energy_b');
    expect(s.retakeSlotOf(const TierBadge('energy', 4)), isNull);
  });

  test('答え直し中の印', () {
    final s = stateOf(['r1_energy_a', 'r1_energy_b'], retake: ['r1_energy_b']);
    expect(s.isTierRetaking(const TierBadge('energy', 2)), isTrue);
    expect(s.isTierRetaking(const TierBadge('energy', 1)), isFalse);
  });

  test('キーの読み書き', () {
    final b = TierBadge.fromKey('t3_judgment')!;
    expect(b.roundKey, 'r2_judgment');
    expect(b.label, 'こころバッジ（ゴールド）');
    expect(TierBadge.fromKey('r1_energy'), isNull);
  });
}
