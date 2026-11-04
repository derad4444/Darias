// src/utils/googlePlay.js - Google Play Developer API（androidpublisher）のクライアント

const {google} = require('googleapis');
const {GoogleAuth, Impersonated} = require('google-auth-library');
const {admin} = require('./firebaseInit');

/** アプリのパッケージ名 */
const PACKAGE_NAME = process.env.GOOGLE_PLAY_PACKAGE_NAME || 'com.darias.darias';

/**
 * Play Console で権限を付与済みのサービスアカウント。
 * 鍵は作らず、Functions の実行サービスアカウントからなりすまして使う
 * （実行サービスアカウントにこのアカウントの「サービス アカウント トークン作成者」が必要）。
 */
const PLAY_SERVICE_ACCOUNT = 'darias-play@my-character-app.iam.gserviceaccount.com';

const ANDROID_PUBLISHER_SCOPE = 'https://www.googleapis.com/auth/androidpublisher';

/**
 * androidpublisher v3 のクライアントを返す。
 * 環境変数 GOOGLE_PLAY_SERVICE_ACCOUNT_KEY（JSON）があればそれを使い、
 * なければ PLAY_SERVICE_ACCOUNT になりすます。
 */
async function getAndroidPublisher() {
  const serviceAccountKey = process.env.GOOGLE_PLAY_SERVICE_ACCOUNT_KEY;
  if (serviceAccountKey) {
    const auth = new google.auth.GoogleAuth({
      credentials: JSON.parse(serviceAccountKey),
      scopes: [ANDROID_PUBLISHER_SCOPE],
    });
    return google.androidpublisher({version: 'v3', auth});
  }

  const sourceClient = await new GoogleAuth({
    scopes: ['https://www.googleapis.com/auth/cloud-platform'],
  }).getClient();
  const impersonated = new Impersonated({
    sourceClient,
    targetPrincipal: PLAY_SERVICE_ACCOUNT,
    targetScopes: [ANDROID_PUBLISHER_SCOPE],
    lifetime: 3600,
  });
  const {token} = await impersonated.getAccessToken();

  // googleapis が持つ google-auth-library と版が違うため、取得したトークンだけを渡す
  const auth = new google.auth.OAuth2();
  auth.setCredentials({access_token: token});
  return google.androidpublisher({version: 'v3', auth});
}

/** サブスクリプションの購入情報（purchases.subscriptionsv2.get）を取得する */
async function getSubscriptionPurchase(purchaseToken) {
  const androidPublisher = await getAndroidPublisher();
  const response = await androidPublisher.purchases.subscriptionsv2.get({
    packageName: PACKAGE_NAME,
    token: purchaseToken,
  });
  return response.data;
}

/** サブスクリプションの自動更新を止める（purchases.subscriptions.cancel） */
async function cancelSubscription(purchaseToken, productId) {
  const androidPublisher = await getAndroidPublisher();
  await androidPublisher.purchases.subscriptions.cancel({
    packageName: PACKAGE_NAME,
    subscriptionId: productId,
    token: purchaseToken,
  });
}

/**
 * プレミアムとして扱う Google の状態。
 * CANCELED は「自動更新を止めた」だけで期限までは使えるため、期限内かどうかで判定する。
 * IN_GRACE_PERIOD（支払い失敗後の猶予期間）は Google の指針どおり使えるままにする。
 */
const ACTIVE_STATES = new Set([
  'SUBSCRIPTION_STATE_ACTIVE',
  'SUBSCRIPTION_STATE_IN_GRACE_PERIOD',
  'SUBSCRIPTION_STATE_CANCELED',
]);

/** 猶予期間中に期限がもう過ぎていた場合に、仮に延ばす長さ（次の通知か日次チェックで正しい値になる） */
const GRACE_FALLBACK_MILLIS = 24 * 60 * 60 * 1000;

/**
 * subscriptionsv2 の購入情報を users/{uid}/subscription/current に書く形にする。
 * @param {object} purchase subscriptionsv2.get の結果
 * @param {string} purchaseToken 購入トークン
 * @param {Timestamp} now 現在時刻
 */
function toSubscriptionInfo(purchase, purchaseToken, now) {
  const lineItem = (purchase.lineItems || [])[0] || {};
  const expiryMillis = lineItem.expiryTime ? Date.parse(lineItem.expiryTime) : 0;
  const state = purchase.subscriptionState;

  let isActive = ACTIVE_STATES.has(state) && expiryMillis > now.toMillis();
  let endMillis = expiryMillis;
  if (state === 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD' && expiryMillis <= now.toMillis()) {
    // アプリは end_date を過ぎると無料表示にするため、猶予期間中は期限を少し先にしておく
    isActive = true;
    endMillis = now.toMillis() + GRACE_FALLBACK_MILLIS;
  }

  const info = {
    plan: isActive ? 'premium' : 'free',
    status: isActive ? 'active' : 'expired',
    end_date: admin.firestore.Timestamp.fromMillis(endMillis),
    payment_method: 'google_play',
    purchase_token: purchaseToken,
    google_play_state: state || null,
    auto_renewal: lineItem.autoRenewingPlan?.autoRenewEnabled === true,
    updated_at: now,
  };
  if (lineItem.productId) info.product_id = lineItem.productId;
  if (purchase.startTime) info.start_date = admin.firestore.Timestamp.fromMillis(Date.parse(purchase.startTime));
  return info;
}

/**
 * 購入トークンを持つサブスクリプション文書を探す。
 * 再購入・プラン変更では新しいトークンに linkedPurchaseToken（前のトークン）が付くので、そちらでも探す。
 * @return {Promise<DocumentSnapshot|null>}
 */
async function findSubscriptionByToken(db, purchaseToken, linkedPurchaseToken) {
  for (const token of [purchaseToken, linkedPurchaseToken]) {
    if (!token) continue;
    const snapshot = await db.collectionGroup('subscription')
        .where('purchase_token', '==', token)
        .limit(1)
        .get();
    if (!snapshot.empty) return snapshot.docs[0];
  }
  return null;
}

/**
 * サブスクリプション文書と users/{uid}.subscriptionStatus を更新する。
 * 退会済みでユーザー文書がない場合は、サブスクリプション側だけ更新する。
 */
async function writeSubscription(subscriptionRef, info) {
  await subscriptionRef.set(info, {merge: true});
  const userRef = subscriptionRef.parent.parent;
  if ((await userRef.get()).exists) {
    await userRef.update({
      subscriptionStatus: info.status === 'active' ? 'premium' : 'free',
      updated_at: info.updated_at,
    });
  }
}

module.exports = {
  PACKAGE_NAME,
  getSubscriptionPurchase,
  cancelSubscription,
  toSubscriptionInfo,
  findSubscriptionByToken,
  writeSubscription,
};
