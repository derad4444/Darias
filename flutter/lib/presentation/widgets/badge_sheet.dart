import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/badges.dart';
import '../providers/badge_provider.dart';
import '../providers/theme_provider.dart';

/// 成長段階のピルの表示名（仮の元素の段階は「仮」と分かるようにする）
String growthLevelPillLabel(int level) =>
    isProvisionalLevel(level) ? '赤ちゃん（仮）' : growthLevelLabel(level);

/// 次の成長段階で何が起きるか
String nextGrowthLabel(int level) {
  switch (level) {
    case 0:
      return '5問で元素が決まる';
    case 1:
      return '10問で元素がはっきりする';
    case 2:
      return '15問で少年期へ';
    default:
      return '20問で大人へ';
  }
}

/// 次の段階で見られるようになるもの（キャラクター詳細のバッジのカードに出す。大人なら null）
///
/// 段階ごとの中身は性格解析仕様書の「成長段階」の表と揃える
String? nextUnlockLabel(int level) {
  switch (level) {
    case 0:
      return '性格タイプ（仮）と得意・苦手の一部';
    case 1:
      return '残りの項目と夢・相性診断・自分会議';
    case 2:
      return '人格解析';
    case 3:
      return '大人の姿';
    default:
      return null;
  }
}

/// ホームとキャラクター詳細に置く、バッジの集まり具合のカード
///
/// 今集めている段階（ブロンズ〜プラチナ）の5つのバッジを出す。1問答えるごとに1つ取れる。
/// タップするとバッジ一覧（[showBadgeSheet]）を開く。
class BadgeProgressCard extends ConsumerWidget {
  final Color accentColor;
  final VoidCallback onTap;

  /// true のとき、ホーム用の白背景。false のとき、詳細画面用の半透明背景
  final bool solidBackground;
  final Color textColor;

  /// true のとき1行にまとめる（ホーム用。下のチャット欄と見分けやすくするため、
  /// 入力欄とは違う細長いバーにする）
  final bool compact;

  const BadgeProgressCard({
    super.key,
    required this.accentColor,
    required this.onTap,
    this.solidBackground = true,
    this.textColor = const Color(0xFF333333),
    this.compact = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(badgeStateProvider).valueOrNull ?? const BadgeState();
    final level = ref.watch(growthLevelProvider).valueOrNull ?? 0;
    // 今集めている段階の5つのバッジを出す（全部取れたらプラチナを並べる）
    final tier = state.currentTier ?? kBadgeTiers;
    final allDone = state.currentTier == null;
    // 次の成長段階までの数（5問ごとに成長する。同じ軸に続けて答えた分は数えない）
    final answered = kQuestionsPerLevel * level + state.progressToNextLevel(level);
    final total = questionsForNextLevel(level) ?? kMaxGrowthLevel * kQuestionsPerLevel;

    final String label = allDone ? 'バッジコンプリート' : nextGrowthLabel(level);

    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(30),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: accentColor,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    growthLevelPillLabel(level),
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final badge in badgesOfTier(tier))
                        _BadgeMedal(
                          badge: badge,
                          earned: state.isTierBadgeEarned(badge),
                          accentColor: accentColor,
                          textColor: textColor,
                          size: 28,
                          showName: false,
                        ),
                    ],
                  ),
                ),
                if (!allDone)
                  Text(
                    '$answered/$total',
                    style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.75)),
                  ),
                Icon(Icons.chevron_right, size: 18, color: textColor.withValues(alpha: 0.5)),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: solidBackground
                ? Colors.white.withValues(alpha: 0.88)
                : Colors.white.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(14),
            border: solidBackground
                ? null
                : Border.all(color: Colors.white.withValues(alpha: 0.3)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: accentColor,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      growthLevelPillLabel(level),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: textColor),
                    ),
                  ),
                  if (!allDone)
                    Text(
                      '$answered / $total',
                      style: TextStyle(fontSize: 14, color: textColor.withValues(alpha: 0.8)),
                    ),
                  Icon(Icons.chevron_right, size: 20, color: textColor.withValues(alpha: 0.6)),
                ],
              ),
              // 次の段階で見られるもの（段階的に解放されることを伝える）
              if (nextUnlockLabel(level) case final unlock?)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Icon(Icons.lock_open_rounded, size: 15, color: accentColor),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '次に見られる: $unlock',
                          style: TextStyle(fontSize: 12.5, color: textColor.withValues(alpha: 0.85)),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final badge in badgesOfTier(tier))
                    _BadgeMedal(
                      badge: badge,
                      earned: state.isTierBadgeEarned(badge),
                      accentColor: accentColor,
                      textColor: textColor,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// バッジ1つの丸いメダル（段階の色の枠。取れたら塗りつぶす）
class _BadgeMedal extends StatelessWidget {
  final TierBadge badge;
  final bool earned;
  final Color accentColor;
  final Color textColor;
  final double size;

  /// メダルの下に名前を出すか（一覧では横に名前があるので出さない）
  final bool showName;

  const _BadgeMedal({
    required this.badge,
    required this.earned,
    required this.accentColor,
    required this.textColor,
    this.size = 40,
    this.showName = true,
  });

  @override
  Widget build(BuildContext context) {
    final color = badge.color;
    final rim = size < 32 ? 2.0 : 3.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 外側の輪が段階の色（プラチナは虹）。取れたら中も塗る
        Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(rim),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: earned ? badgeTierGradient(badge.tier) : null,
            color: earned ? null : color.withValues(alpha: 0.35),
            boxShadow: earned ? [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 6)] : null,
          ),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: earned ? color : const Color(0xFFF1F1F3),
              border: earned ? Border.all(color: Colors.white, width: 1.5) : null,
            ),
            child: Icon(
              badge.icon,
              size: size * 0.48,
              color: earned ? Colors.white : color.withValues(alpha: 0.6),
            ),
          ),
        ),
        if (showName) ...[
          const SizedBox(height: 3),
          Text(
            badge.name,
            style: TextStyle(fontSize: 10, color: textColor.withValues(alpha: 0.85)),
          ),
        ],
      ],
    );
  }
}

/// バッジ一覧を開き、選んだバッジのキーを返す（閉じたら null）
///
/// 背後の画面が見えるボトムシートで出す。ひとつ前の段階がそろうまで次の段階は選べない。
/// 返すのは段階つきのバッジのキー（`t2_energy` の形。[TierBadge.fromKey] で読む）。
/// 取得済みのバッジを選ぶと答え直しになる。
Future<String?> showBadgeSheet(BuildContext context, {required Color accentColor}) {
  return showModalBottomSheet<String>(
    context: context,
    // タブバーより前面に出す（タブの中のナビゲーターだと下端がタブバーに隠れる）
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _BadgeSheet(accentColor: accentColor),
  );
}

class _BadgeSheet extends ConsumerWidget {
  final Color accentColor;

  const _BadgeSheet({required this.accentColor});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(badgeStateProvider).valueOrNull ?? const BadgeState();
    // ほかの画面と同じ背景グラデーションと文字色にする
    final gradient = ref.watch(backgroundGradientProvider);
    final textColor = ref.watch(colorSettingsProvider).textColor;

    // 中途半端な高さで止まらないよう、最初から画面上部まで開く
    return DraggableScrollableSheet(
      initialChildSize: 0.93,
      minChildSize: 0.5,
      maxChildSize: 0.93,
      snap: true,
      expand: false,
      builder: (ctx, scroll) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: textColor.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'バッジ',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textColor),
            ),
            const SizedBox(height: 6),
            Text(
              'キャラクターの質問に1問答えるごとにバッジが1つ集まります。\n'
              'ブロンズの5つで仮の元素が決まり、シルバーで幼少期、ゴールドで少年期、プラチナで大人に成長します。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.7), height: 1.5),
            ),
            for (var tier = 1; tier <= kBadgeTiers; tier++) ...[
              const SizedBox(height: 16),
              _RoundHeader(
                tier: tier,
                done: state.earnedCountOfTier(tier),
                note: state.isTierOpen(tier) ? null : '${kBadgeTierLabels[tier - 2]}がそろうと挑戦できます',
                textColor: textColor,
              ),
              for (final b in badgesOfTier(tier))
                _BadgeRow(
                  badge: b,
                  state: state,
                  accentColor: accentColor,
                  enabled: state.isTierOpen(tier),
                  textColor: textColor,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RoundHeader extends StatelessWidget {
  final int tier;
  final int done;
  final String? note;
  final Color textColor;

  const _RoundHeader({required this.tier, required this.done, this.note, required this.textColor});

  @override
  Widget build(BuildContext context) {
    final total = kBadgeAxes.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: badgeTierGradient(tier)),
          ),
          const SizedBox(width: 6),
          Text(kBadgeTierLabels[tier - 1],
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textColor)),
          const SizedBox(width: 8),
          Text('$done / $total', style: TextStyle(fontSize: 13, color: textColor.withValues(alpha: 0.6))),
          const Spacer(),
          if (note != null)
            Text(note!, style: TextStyle(fontSize: 11, color: textColor.withValues(alpha: 0.6))),
        ],
      ),
    );
  }
}

class _BadgeRow extends StatelessWidget {
  final TierBadge badge;
  final BadgeState state;
  final Color accentColor;
  final bool enabled;
  final Color textColor;

  const _BadgeRow({
    required this.badge,
    required this.state,
    required this.accentColor,
    required this.enabled,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    final complete = state.isTierBadgeEarned(badge);
    final retaking = state.isTierRetaking(badge);

    final String status;
    if (!enabled) {
      status = '';
    } else if (retaking) {
      status = '答え直し中';
    } else if (complete) {
      status = '答え直す';
    } else {
      status = '';
    }

    // 背景のグラデーションの上でも読めるよう、1行ずつ半透明の白いカードに載せる
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Colors.white.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: enabled ? () => Navigator.pop(context, badge.key) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
              child: Row(
                children: [
                  _BadgeMedal(
                    badge: badge,
                    earned: complete,
                    accentColor: accentColor,
                    textColor: textColor,
                    size: 44,
                    showName: false,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(badge.label,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: textColor)),
                        const SizedBox(height: 2),
                        Text(badge.description,
                            style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.6))),
                      ],
                    ),
                  ),
                  if (status.isNotEmpty)
                    Text(
                      status,
                      style: TextStyle(
                        fontSize: 13,
                        color: complete && !retaking ? accentColor : textColor.withValues(alpha: 0.75),
                        fontWeight: complete && !retaking ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  if (enabled) Icon(Icons.chevron_right, color: textColor.withValues(alpha: 0.4)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 質問に移る前の確認。背後の画面が見えるダイアログで出す
Future<bool> confirmBadgeTopicChange(BuildContext context, TierBadge badge, {required bool isRetake}) async {
  final iconColor = badge.color;
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Icon(badge.icon, size: 36, color: iconColor),
      content: Text(
        isRetake
            ? '${badge.label}の質問に答え直します。\n話題を変えてもいい？'
            : '${badge.label}の質問に話題を変えます。\nいい？',
        textAlign: TextAlign.center,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('やめる')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('話題を変える')),
      ],
    ),
  );
  return result == true;
}
