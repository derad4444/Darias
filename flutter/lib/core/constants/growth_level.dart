/// 成長段階（`users/{uid}.growthLevel` 0〜4）
///
/// 5問ごと（各軸1問ずつ）に1段階上がる。サーバー（`shared/functions/src/personality/growthLevel.js`）と同じ決まり。
/// 設計: shared/docs/functions/成長5段階_設計書.md
///
/// | 段階 | 名前 | 問題数 |
/// |---|---|---|
/// | 0 | 赤ちゃん（元素なし） | 0〜4問 |
/// | 1 | 赤ちゃん（仮の元素） | 5問 |
/// | 2 | 幼少期 | 10問 |
/// | 3 | 少年期 | 15問 |
/// | 4 | 大人 | 20問 |
///
/// 古い版のアプリは `growthStage`（0=赤ちゃん 1=幼少期 2=大人）を読むので、サーバーは両方を書く。
library;

/// 成長段階の上限（大人）
const int kMaxGrowthLevel = 4;

/// 仮の元素がつく段階
const int kProvisionalLevel = 1;

/// 元素が「仮」でなくなり、相性診断・自分会議・得意・好き／苦手・注意の全項目と夢が見られるようになる段階（幼少期）
const int kUnlockLevel = 2;

/// キャラクター詳細の「✨ 人格解析」が見られるようになる段階（少年期）
const int kAnalysisUnlockLevel = 3;

/// 1段階上がるのに必要な問題数（5軸に1問ずつ）
const int kQuestionsPerLevel = 5;

/// 仮の元素の赤ちゃん（`赤ちゃん_{元素}.png`）の画像がアプリに入っているか。
/// 入るまでは元素なしの赤ちゃんの画像で代わりに出す
const bool kHasProvisionalBabyImages = true;

/// 少年期（`少年期_{元素}.png`。性別で分けない）の画像がアプリに入っているか。
/// 入るまでは幼少期の画像で代わりに出す
const bool kHasYouthImages = true;

/// growthStage（0〜2）から growthLevel を換算する（growthLevel が無い・食い違うときの予備）
int growthLevelFromStage(int stage) {
  if (stage >= 2) return 4;
  if (stage >= 1) return 2;
  return 0;
}

/// growthLevel から古い版向けの growthStage を決める
int growthStageFromLevel(int level) {
  if (level >= 4) return 2;
  if (level >= 2) return 1;
  return 0;
}

/// `users/{uid}` の文書から成長段階（0〜4）を読む
///
/// growthLevel が無い人（付け替え前）は growthStage から換算する。
/// 古い版の「性格のリセット」は growthStage だけを0に戻すので、growthLevel の方が
/// 進んでいたらリセットされたとみなす（サーバーの `growthLevelOfUser` と同じ）
int growthLevelFromUserData(Map<String, dynamic>? data) {
  final stage = (data?['growthStage'] as num?)?.toInt() ?? 0;
  final level = (data?['growthLevel'] as num?)?.toInt();
  if (level == null) return growthLevelFromStage(stage);
  if (growthStageFromLevel(level) > stage) return growthLevelFromStage(stage);
  return level;
}

/// 成長段階の表示名
String growthLevelLabel(int level) {
  if (level >= 4) return '大人';
  if (level >= 3) return '少年期';
  if (level >= 2) return '幼少期';
  return '赤ちゃん';
}

/// 元素が仮か（仮の元素の赤ちゃんの段階）
bool isProvisionalLevel(int level) => level == kProvisionalLevel;

/// 次の段階に上がるのに必要な問題数の合計（大人なら null）
int? questionsForNextLevel(int level) =>
    level >= kMaxGrowthLevel ? null : (level + 1) * kQuestionsPerLevel;
