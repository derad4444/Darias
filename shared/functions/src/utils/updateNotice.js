// 古い版のアプリを使っている人に、チャットの返答でアップデートを知らせる
// 設計: shared/docs/functions/成長5段階_設計書.md「7-2」
//
// 3.15.0 より前の版にはアップデートを促す画面が入っておらず、止めることもできない。
// 3.15.0 以降の版は generateCharacterReply に appVersion を送るので、送ってこない呼び出しを古い版とみなし、
// 返答の最後に一言添える。うるさくならないよう1日1回まで（users/{uid}.updateNoticeAt）。
// 新しい版がストアに出る前に案内しないよう、`system/app_version.latestVersion` が入っているときだけ添える
// （新しい版の公開を確認したら、運営者が Firebase Console で入れる）。

const NOTICE_INTERVAL_MS = 24 * 60 * 60 * 1000;
const UPDATE_NOTICE = 'ところで、アプリの新しいバージョンが出てるみたい。ストアからアップデートしてみてね';

/**
 * 古い版からの呼び出しなら、返答に案内を添える（1日1回まで）
 * @param {FirebaseFirestore.Firestore} db Firestore
 * @param {string} userId ユーザーID
 * @param {string|undefined} appVersion アプリが送ってきたバージョン（古い版は送らない）
 * @param {string} reply キャラクターの返答
 * @return {Promise<string>} 案内を添えた返答（添えないときは元の返答）
 */
async function withUpdateNotice(db, userId, appVersion, reply) {
  if (appVersion) return reply;
  try {
    const released = (await db.collection('system').doc('app_version').get()).data()?.latestVersion;
    if (!released) return reply;
    const ref = db.collection('users').doc(userId);
    const last = (await ref.get()).data()?.updateNoticeAt;
    const lastMs = last && typeof last.toMillis === 'function' ? last.toMillis() : 0;
    if (Date.now() - lastMs < NOTICE_INTERVAL_MS) return reply;
    await ref.set({updateNoticeAt: new Date()}, {merge: true});
    console.log(`📲 古い版のためアップデートの案内を添える user=${userId}`);
    return `${reply}\n\n${UPDATE_NOTICE}`;
  } catch (e) {
    console.warn('⚠️ アップデートの案内の確認に失敗（返答だけ返す）:', e.message);
    return reply;
  }
}

module.exports = {withUpdateNotice, UPDATE_NOTICE};
