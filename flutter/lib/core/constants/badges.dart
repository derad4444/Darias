import 'package:flutter/material.dart';

/// バッジ診断のバッジ
///
/// サーバー（Cloud Functions の `src/personality/badgeQuestions.js`）のバッジは5つの性格軸 × 第1弾・第2弾で、
/// 1つのバッジに2問（`r1_energy_a`・`r1_energy_b` の枠）。キーはサーバーと共通。
/// アプリでは1問ごとにバッジが取れるよう、軸ごとに4段階（ブロンズ〜プラチナ）の [TierBadge] で見せる。
/// 第1・第2段階は第1弾、第3・第4段階は第2弾の質問から出す。
/// 設計は `shared/docs/functions/バッジ診断_設計書.md`。
class BadgeDef {
  final String key;
  final String axis;
  final int round;
  final String name;

  /// 何を測るバッジかの短い説明（バッジ画面に出す）
  final String description;
  final IconData icon;

  const BadgeDef({
    required this.key,
    required this.axis,
    required this.round,
    required this.name,
    required this.description,
    required this.icon,
  });

  String get label => '$nameバッジ';
}

const _axisDescriptions = {
  'energy': 'ひとりの時間と、人と過ごす時間',
  'judgment': '気持ちと理屈、どちらで決めるか',
  'processing': '直感と分析、どちらで考えるか',
  'relationship': '自分のやり方と、周りとの協調',
  'lifestyle': '計画と、その場の流れ',
};

const _axisIcons = {
  'energy': Icons.groups_rounded,
  'judgment': Icons.favorite_rounded,
  'processing': Icons.lightbulb_rounded,
  'relationship': Icons.handshake_rounded,
  'lifestyle': Icons.flag_rounded,
};

const kBadgeAxes = ['energy', 'judgment', 'processing', 'relationship', 'lifestyle'];

const _round1Names = {
  'energy': 'つながり',
  'judgment': 'こころ',
  'processing': 'ひらめき',
  'relationship': 'きずな',
  'lifestyle': 'あゆみ',
};

// 第2弾は第1弾より深い印象の名前にする
const _round2Names = {
  'energy': '共鳴',
  'judgment': '心核',
  'processing': '洞察',
  'relationship': '信頼',
  'lifestyle': '道標',
};

/// 弾ごとのバッジ一覧（並び順はホームとバッジ画面の表示順）
List<BadgeDef> badgesOfRound(int round) => [
      for (final axis in kBadgeAxes)
        BadgeDef(
          key: 'r${round}_$axis',
          axis: axis,
          round: round,
          name: (round == 1 ? _round1Names : _round2Names)[axis]!,
          description: _axisDescriptions[axis]!,
          icon: _axisIcons[axis]!,
        ),
    ];

final Map<String, BadgeDef> kBadges = {
  for (final b in [...badgesOfRound(1), ...badgesOfRound(2)]) b.key: b,
};

/// 1つの軸のバッジの段階の数（1問で1段階。成長段階の数と同じ）
const int kBadgeTiers = 4;

/// 段階の名前（1〜4）
const List<String> kBadgeTierLabels = ['ブロンズ', 'シルバー', 'ゴールド', 'プラチナ'];

/// 段階ごとの枠の色（プラチナは虹のグラデーション。1色が要るときはこの紫を使う）
Color badgeTierColor(int tier) => switch (tier) {
      1 => const Color(0xFFC07A3C),
      2 => const Color(0xFF9AA4B1),
      3 => const Color(0xFFFFB300),
      _ => const Color(0xFF9C6ADE),
    };

/// 段階の枠のグラデーション（プラチナだけ虹色。ほかは1色）
Gradient badgeTierGradient(int tier) {
  if (tier >= kBadgeTiers) {
    return const SweepGradient(colors: [
      Color(0xFFFF6B6B),
      Color(0xFFFFB347),
      Color(0xFFFFE066),
      Color(0xFF7BD389),
      Color(0xFF5AB2FF),
      Color(0xFFB57BFF),
      Color(0xFFFF6B6B),
    ]);
  }
  final c = badgeTierColor(tier);
  return LinearGradient(colors: [c, c]);
}

/// 段階つきのバッジ（軸 × 段階。1問で1つ取れる）
class TierBadge {
  final String axis;

  /// 1〜4
  final int tier;

  const TierBadge(this.axis, this.tier);

  /// アプリの中だけで使うキー（`t2_energy` の形）
  String get key => 't${tier}_$axis';

  /// 質問を出すサーバーのバッジ（第1・第2段階は第1弾、第3・第4段階は第2弾）
  String get roundKey => 'r${tier <= 2 ? 1 : 2}_$axis';

  String get name => _round1Names[axis]!;
  String get tierLabel => kBadgeTierLabels[tier - 1];
  String get label => '$nameバッジ（$tierLabel）';
  String get description => _axisDescriptions[axis]!;
  IconData get icon => _axisIcons[axis]!;
  Color get color => badgeTierColor(tier);

  /// `t2_energy` から作る（形が違えば null）
  static TierBadge? fromKey(String key) {
    final m = RegExp(r'^t([1-4])_([a-z]+)$').firstMatch(key);
    if (m == null || !kBadgeAxes.contains(m.group(2))) return null;
    return TierBadge(m.group(2)!, int.parse(m.group(1)!));
  }
}

/// 段階ごとのバッジ一覧（並び順はホームとバッジ画面の表示順）
List<TierBadge> badgesOfTier(int tier) => [for (final axis in kBadgeAxes) TierBadge(axis, tier)];
