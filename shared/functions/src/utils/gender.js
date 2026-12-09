/**
 * キャラクターの性別の読み取り
 *
 * アプリは詳細の文書（details/current.gender）と性格キーの末尾に「男性」「女性」を、
 * キャラクターの文書（characters/{id}.gender）に "male" / "female" を保存している。
 * どちらの書き方でも同じに判定するため、性別を比べるときは必ずここを通す。
 * 仕様: shared/docs/functions/性格解析仕様書.md
 */

/**
 * 性別を "male" / "female" / "neutral" にそろえる
 * @param {*} gender - 「男性」「女性」「male」「female」など
 * @return {"male"|"female"|"neutral"}
 */
function normalizeGender(gender) {
  const g = typeof gender === "string" ? gender.trim().toLowerCase() : "";
  if (g === "男性" || g === "male" || g === "男") return "male";
  if (g === "女性" || g === "female" || g === "女") return "female";
  return "neutral";
}

/**
 * プロンプトに書く性別（男性 / 女性 / 中性）
 * @param {*} gender
 * @return {string}
 */
function genderLabel(gender) {
  const g = normalizeGender(gender);
  return g === "male" ? "男性" : g === "female" ? "女性" : "中性";
}

/**
 * 女性か
 * @param {*} gender
 * @return {boolean}
 */
function isFemale(gender) {
  return normalizeGender(gender) === "female";
}

module.exports = {normalizeGender, genderLabel, isFemale};
