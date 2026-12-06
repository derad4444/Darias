// 運営からのお知らせ（announcements/{id}）を、プッシュ通知でも知らせる
// 仕様: shared/docs/functions/お知らせ機能仕様書.md
//
// お知らせは運営ダッシュボードから書く（firestore.rules で運営者だけ書ける）。
// 「通知も送る」（sendPush）を付けて公開したときだけ、トピック `announcements` に1回だけ送る。
// アプリは通知設定の「運営からのお知らせ」がオンのときこのトピックを購読している。
const {onDocumentWritten} = require("firebase-functions/v2/firestore");
const {logger} = require("firebase-functions");
const {admin} = require("../utils/firebaseInit");

const TOPIC = "announcements";
const KIND_LABELS = {info: "お知らせ", update: "アップデート", issue: "不具合"};

/** 通知の本文（長い本文は途中で切る） */
function pushBody(body) {
  const text = String(body || "").replace(/\s+/g, " ").trim();
  return text.length > 80 ? `${text.slice(0, 79)}…` : text;
}

const announcementPush = onDocumentWritten({
  document: "announcements/{announcementId}",
  region: "asia-northeast1",
}, async (event) => {
  const after = event.data && event.data.after;
  if (!after || !after.exists) return;
  const data = after.data();
  if (data.visible !== true || data.sendPush !== true || data.pushSentAt) return;

  const id = event.params.announcementId;
  const ref = after.ref;

  // 送るのは1回だけ。先に「送った」印を付けてから送る（トリガーが重なっても二重に送らない）
  const claimed = await admin.firestore().runTransaction(async (t) => {
    const snap = await t.get(ref);
    const cur = snap.data() || {};
    if (cur.visible !== true || cur.sendPush !== true || cur.pushSentAt) return false;
    t.update(ref, {pushSentAt: admin.firestore.FieldValue.serverTimestamp()});
    return true;
  });
  if (!claimed) return;

  const label = KIND_LABELS[data.kind] || KIND_LABELS.info;
  try {
    await admin.messaging().send({
      topic: TOPIC,
      notification: {
        title: `【${label}】${data.title || ""}`,
        body: pushBody(data.body),
      },
      data: {type: "announcement", announcementId: id},
      apns: {payload: {aps: {sound: "default"}}},
      android: {notification: {sound: "default", channelId: "announcement_channel"}},
    });
    logger.info("📣 お知らせの通知を送信", {id, kind: data.kind});
  } catch (e) {
    logger.error("⚠️ お知らせの通知の送信に失敗", {id, error: e.message});
    await ref.update({pushError: e.message}).catch(() => {});
  }
});

module.exports = {announcementPush, pushBody};
