// 成長段階（growthLevel 0〜4）と、古い版のアプリが読む growthStage（0〜2）の対応
// 設計: shared/docs/functions/成長5段階_設計書.md
//
// growthLevel: 0=赤ちゃん 1=仮の元素の赤ちゃん 2=幼少期 3=少年期 4=大人
// growthStage: 0=赤ちゃん 1=幼少期 2=大人（古い版のため意味を変えずに書き続ける）

// 相性診断・自分会議を使えるようになる段階（幼少期）
const UNLOCK_LEVEL = 2;

/** growthLevel から古い版向けの growthStage を決める */
function stageFromLevel(level) {
  if (level >= 4) return 2;
  if (level >= 2) return 1;
  return 0;
}

/** growthStage（0〜2）から growthLevel を換算する（growthLevel が無い・食い違うときの予備） */
function levelFromStage(stage) {
  if (stage >= 2) return 4;
  if (stage >= 1) return 2;
  return 0;
}

/**
 * users/{uid} の文書から成長段階（0〜4）を読む
 * growthLevel が無い人（付け替え前）は growthStage から換算する。
 * 古い版の「性格のリセット」は growthStage だけを0に戻すので、growthLevel が growthStage より
 * 進んでいたらリセットされたとみなし、growthStage から換算する（サーバーは常に両方をそろえて書く）
 */
function growthLevelOfUser(userData) {
  const stage = userData?.growthStage || 0;
  const level = userData?.growthLevel;
  if (typeof level !== 'number') return levelFromStage(stage);
  if (stageFromLevel(level) > stage) return levelFromStage(stage);
  return level;
}

module.exports = {UNLOCK_LEVEL, stageFromLevel, levelFromStage, growthLevelOfUser};
