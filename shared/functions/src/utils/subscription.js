// src/utils/subscription.js - プレミアムかどうかの判定（サーバー側の唯一の判定）

const {getFirestore} = require("./firebaseInit");

/**
 * users/{userId}/subscription/current を読み、今プレミアムかどうかを返す。
 * subscription はサーバー（レシート検証・ストアの通知）だけが書く（firestore.rules で本人の書き込みを禁止）ため、
 * アプリから送られた isPremium は信用せず、必ずここで判定する。
 *
 * - status が active か plan が premium で、end_date が今より後ならプレミアム
 * - end_date がないものは無期限のプレミアム（運営が手動で付与したアカウント）
 * - 文書がない・読み取りに失敗したときは無料として扱う
 * @param {string} userId ユーザーID
 * @return {Promise<boolean>}
 */
async function isPremiumUser(userId) {
  try {
    const doc = await getFirestore()
        .collection("users").doc(userId)
        .collection("subscription").doc("current")
        .get();
    if (!doc.exists) return false;

    const {status, plan, end_date: endDate} = doc.data();
    if (status !== "active" && plan !== "premium") return false;
    if (!endDate) return true;
    return endDate.toDate() > new Date();
  } catch (error) {
    console.warn(`isPremiumUser: check failed userId=${userId}`, error.message);
    return false;
  }
}

module.exports = {isPremiumUser};
