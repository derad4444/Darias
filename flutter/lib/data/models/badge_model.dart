import '../../core/constants/badges.dart';

/// バッジ診断の状態（`users/{uid}/personalityBadges/current`）
///
/// 書き込みは Cloud Function だけ。アプリは読むだけ（性格のリセット時の削除を除く）。
class BadgeState {
  /// 答えた枠（キーは `r1_energy_a` の形）
  final Set<String> answeredSlots;

  /// 1問だけの答え直し中なら、その枠（アプリの4段階のバッジ）
  final Set<String> retakeSlots;

  const BadgeState({
    this.answeredSlots = const {},
    this.retakeSlots = const {},
  });

  factory BadgeState.fromMap(Map<String, dynamic>? data) {
    if (data == null) return const BadgeState();
    final slots = (data['slots'] as Map<String, dynamic>?) ?? {};
    final retake = data['retake'] as Map<String, dynamic>?;
    return BadgeState(
      answeredSlots: slots.keys.toSet(),
      retakeSlots: ((retake?['slots'] as List?) ?? const []).whereType<String>().toSet(),
    );
  }

  /// 軸ごとの回答数
  Map<String, int> get answeredCountsByAxis {
    final counts = {for (final a in kBadgeAxes) a: 0};
    for (final k in answeredSlots) {
      final parts = k.split('_'); // r1_energy_a
      if (parts.length == 3 && counts.containsKey(parts[1])) counts[parts[1]] = counts[parts[1]]! + 1;
    }
    return counts;
  }

  /// 次の成長段階に向けた進み具合（0〜5）。[level] は今の成長段階
  ///
  /// 段階は「5軸それぞれの回答数のうち、いちばん少ない数」で決まるので、
  /// 次の段階に必要な数（level+1問）に届いた軸の数を返す
  int progressToNextLevel(int level) =>
      answeredCountsByAxis.values.where((c) => c > level).length;

  /// その軸で取れた段階のバッジの数（0〜4。答えた数と同じ）
  int tierCountOf(String axis) => (answeredCountsByAxis[axis] ?? 0).clamp(0, kBadgeTiers);

  bool isTierBadgeEarned(TierBadge b) => tierCountOf(b.axis) >= b.tier;

  /// その段階のバッジを5つとも取れたか
  bool isTierComplete(int tier) => kBadgeAxes.every((a) => tierCountOf(a) >= tier);

  /// その段階で取れたバッジの数（0〜5）
  int earnedCountOfTier(int tier) => kBadgeAxes.where((a) => tierCountOf(a) >= tier).length;

  /// 今集めている段階（1〜4）。全部取れていたら null
  int? get currentTier {
    for (var t = 1; t <= kBadgeTiers; t++) {
      if (!isTierComplete(t)) return t;
    }
    return null;
  }

  /// その段階のバッジを選べるか（ひとつ前の段階がそろってから）
  bool isTierOpen(int tier) => tier <= 1 || isTierComplete(tier - 1);

  /// 取れた段階のバッジを答え直すときの枠
  ///
  /// 軸の答えた枠を第1弾→第2弾、a→b の順に並べ、段階の番号の枠を使う
  String? retakeSlotOf(TierBadge b) {
    final slots = [
      for (final r in [1, 2])
        for (final s in ['a', 'b'])
          if (answeredSlots.contains('r${r}_${b.axis}_$s')) 'r${r}_${b.axis}_$s',
    ];
    return b.tier <= slots.length ? slots[b.tier - 1] : null;
  }

  /// その段階のバッジを答え直している途中か
  bool isTierRetaking(TierBadge b) {
    final slot = retakeSlotOf(b);
    return slot != null && retakeSlots.contains(slot);
  }

  /// 成長段階 [level] になるまでに、あと何問答えればよいか（各軸 level 問ずつ必要）
  int questionsToReach(int level) => answeredCountsByAxis.values
      .fold(0, (sum, c) => sum + (c < level ? level - c : 0));
}

/// 出す質問
class BadgeQuestion {
  final String questionId;
  final String text;

  /// 「この前の質問、もう一度聞いてもいい？」などの前置き（無ければ空）
  final String prefix;
  final String badgeKey;
  final String badgeName;
  final bool isRetake;

  const BadgeQuestion({
    required this.questionId,
    required this.text,
    required this.prefix,
    required this.badgeKey,
    required this.badgeName,
    required this.isRetake,
  });

  static BadgeQuestion? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    final text = m['text'] as String?;
    if (text == null || text.isEmpty) return null;
    return BadgeQuestion(
      questionId: m['questionId'] as String? ?? '',
      text: text,
      prefix: m['prefix'] as String? ?? '',
      badgeKey: m['badgeKey'] as String? ?? '',
      badgeName: m['badgeName'] as String? ?? '',
      isRetake: m['isRetake'] as bool? ?? false,
    );
  }

  /// 吹き出しに出す文
  String get displayText => prefix.isEmpty ? text : '$prefix\n$text';
}

/// 返答と一緒に返ってくるバッジの結果
class BadgeTurnResult {
  /// 今回の発言で採点が確定したバッジ（サーバーのバッジのキー。無ければ null）
  final String? earnedBadgeKey;
  final int earnedProgress;
  final bool earnedIsRetake;

  /// 取れた段階（その軸に答えた数 1〜4）。古いサーバーは返さないので null
  final int? earnedTier;

  /// 続けて出す次の質問
  final BadgeQuestion? nextQuestion;

  /// 今回の発言で診断が走ったか
  final bool diagnosed;

  const BadgeTurnResult({
    this.earnedBadgeKey,
    this.earnedProgress = 0,
    this.earnedIsRetake = false,
    this.earnedTier,
    this.nextQuestion,
    this.diagnosed = false,
  });

  static BadgeTurnResult? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    final earned = m['earned'] is Map ? Map<String, dynamic>.from(m['earned'] as Map) : null;
    return BadgeTurnResult(
      earnedBadgeKey: earned?['badgeKey'] as String?,
      earnedProgress: (earned?['progress'] as num?)?.toInt() ?? 0,
      earnedIsRetake: earned?['isRetake'] as bool? ?? false,
      earnedTier: (earned?['tier'] as num?)?.toInt(),
      nextQuestion: BadgeQuestion.fromMap(m['nextQuestion']),
      diagnosed: m['diagnosed'] as bool? ?? false,
    );
  }
}
