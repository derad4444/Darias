// src/utils/googlePlay.js - Google Play Developer API（androidpublisher）のクライアント

const {google} = require('googleapis');
const {GoogleAuth, Impersonated} = require('google-auth-library');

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

/** サブスクリプションの購入情報（purchases.subscriptions.get）を取得する */
async function getSubscriptionPurchase(purchaseToken, productId) {
  const androidPublisher = await getAndroidPublisher();
  const response = await androidPublisher.purchases.subscriptions.get({
    packageName: PACKAGE_NAME,
    subscriptionId: productId,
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
 * 購入情報が今有効か（期限内か）。
 * 自動更新の支払いに失敗した猶予期間中も、Google は期限を延ばして paymentState=0 を返す。
 * Google の指針どおり猶予期間中は使えるままにするため、paymentState では判定しない。
 */
function isSubscriptionActive(purchase, now = Date.now()) {
  return parseInt(purchase.expiryTimeMillis || '0') > now;
}

module.exports = {
  getSubscriptionPurchase,
  cancelSubscription,
  isSubscriptionActive,
};
