const {onCall, onRequest, HttpsError} = require('firebase-functions/v2/https');
const {onSchedule} = require('firebase-functions/v2/scheduler');
const {onMessagePublished} = require('firebase-functions/v2/pubsub');
const {admin: adminInstance} = require('./src/utils/firebaseInit');

const admin = adminInstance;
const googlePlay = require('./src/utils/googlePlay');

require('dotenv').config();

const APPLE_RECEIPT_VERIFICATION_URL = {
  sandbox: 'https://sandbox.itunes.apple.com/verifyReceipt',
  production: 'https://buy.itunes.apple.com/verifyReceipt',
};

/**
 * App Store レシートを検証し、サブスクリプション状態を更新
 */
exports.validateAppStoreReceipt = onCall(
    {region: 'asia-northeast1', memory: '256MiB', timeoutSeconds: 60, enforceAppCheck: true},
    async (request) => {
      if (!request.auth) {
        console.error('validateAppStoreReceipt: User not authenticated');
        throw new HttpsError('unauthenticated', 'User must be authenticated');
      }

      const {receiptData, transactionId} = request.data;
      const userId = request.auth.uid;

      console.log(`validateAppStoreReceipt called for user: ${userId}, transaction: ${transactionId}`);

      if (!receiptData) {
        console.error('validateAppStoreReceipt: Receipt data is missing');
        throw new HttpsError('invalid-argument', 'Receipt data is required');
      }

      console.log(`Receipt data length: ${receiptData.length} characters`);

      try {
        console.log('Calling verifyReceiptWithApple...');
        const verificationResult = await verifyReceiptWithApple(receiptData);

        console.log(`Apple verification status: ${verificationResult.status}`);

        if (verificationResult.status !== 0) {
          console.error(`Receipt verification failed with status: ${verificationResult.status}`);
          throw new HttpsError('invalid-argument', `Invalid receipt - status ${verificationResult.status}`);
        }

        const latestReceiptInfo = verificationResult.latest_receipt_info;
        if (!latestReceiptInfo || latestReceiptInfo.length === 0) {
          console.error('No receipt info found in verification result');
          throw new HttpsError('invalid-argument', 'No receipt info found');
        }

        console.log(`Found ${latestReceiptInfo.length} receipt(s) in verification result`);

        const subscriptionInfo = parseSubscriptionInfo(latestReceiptInfo, transactionId);

        console.log('Parsed subscription info:', JSON.stringify(subscriptionInfo, null, 2));

        console.log(`Updating subscription for user: ${userId}`);
        await updateUserSubscription(userId, subscriptionInfo);

        console.log('Subscription updated successfully');

        return {
          success: true,
          subscription: subscriptionInfo,
        };
      } catch (error) {
        console.error('Receipt validation failed:', error);
        console.error('Error stack:', error.stack);

        if (error instanceof HttpsError) {
          throw error;
        }

        throw new HttpsError('internal', `Receipt validation failed: ${error.message}`);
      }
    },
);

/**
 * Apple サーバーでレシート検証
 */
async function verifyReceiptWithApple(receiptData) {
  const axios = require('axios');

  const sharedSecret = process.env.APPLE_SHARED_SECRET || null;

  if (!sharedSecret) {
    console.error('Apple Shared Secret is not configured');
    throw new Error('Apple Shared Secret is not configured. Please set APPLE_SHARED_SECRET environment variable');
  }

  console.log('Shared Secret configured: YES');

  try {
    console.log('Attempting receipt verification with production environment...');
    let response = await axios.post(APPLE_RECEIPT_VERIFICATION_URL.production, {
      'receipt-data': receiptData,
      'password': sharedSecret,
      'exclude-old-transactions': true,
    });

    console.log(`Production environment response status: ${response.data.status}`);

    if (response.data.status === 21007) {
      console.log('Production receipt validation returned 21007, falling back to sandbox');
      response = await axios.post(APPLE_RECEIPT_VERIFICATION_URL.sandbox, {
        'receipt-data': receiptData,
        'password': sharedSecret,
        'exclude-old-transactions': true,
      });

      console.log(`Sandbox environment response status: ${response.data.status}`);
    }

    return response.data;
  } catch (error) {
    console.error('Error during Apple receipt verification:', error.message);
    if (error.response) {
      console.error('Apple API response status:', error.response.status);
      console.error('Apple API response data:', error.response.data);
    }
    throw error;
  }
}

/**
 * サブスクリプション情報を解析
 */
function parseSubscriptionInfo(latestReceiptInfo, targetTransactionId) {
  let targetTransaction;

  if (targetTransactionId) {
    targetTransaction = latestReceiptInfo.find(
        (t) => t.transaction_id === targetTransactionId
          || t.original_transaction_id === targetTransactionId,
    );
  }

  if (!targetTransaction) {
    targetTransaction = latestReceiptInfo[0];
    console.log('parseSubscriptionInfo: transactionId not matched, using latest transaction');
  }

  if (!targetTransaction) {
    throw new Error('No transaction found in receipt');
  }

  const now = Date.now();
  const expiresDate = parseInt(targetTransaction.expires_date_ms);
  const isActive = expiresDate > now;

  return {
    plan: isActive ? 'premium' : 'free',
    status: isActive ? 'active' : 'expired',
    start_date: admin.firestore.Timestamp.fromMillis(parseInt(targetTransaction.purchase_date_ms)),
    end_date: admin.firestore.Timestamp.fromMillis(expiresDate),
    payment_method: 'app_store',
    transaction_id: targetTransaction.original_transaction_id || targetTransaction.transaction_id,
    original_transaction_id: targetTransaction.original_transaction_id || targetTransaction.transaction_id,
    product_id: targetTransaction.product_id,
    auto_renewal: targetTransaction.is_in_intro_offer_period === 'false',
    updated_at: admin.firestore.Timestamp.now(),
  };
}

/**
 * ユーザーのサブスクリプション状態を更新
 */
async function updateUserSubscription(userId, subscriptionInfo) {
  const db = admin.firestore();

  await db.collection('users').doc(userId)
      .collection('subscription').doc('current')
      .set(subscriptionInfo, {merge: true});

  await db.collection('users').doc(userId).update({
    subscriptionStatus: subscriptionInfo.status === 'active' ? 'premium' : 'free',
    updated_at: admin.firestore.Timestamp.now(),
  });
}

/**
 * サブスクリプション状態の定期チェック (1日1回実行)
 *
 * 期限を過ぎた active を見つけたら期限切れにする。サーバー通知（Apple / Google Play RTDN）の取りこぼしに備えた予備。
 * google_play は期限切れにする前に Google に問い合わせ、自動更新されていれば end_date を延ばす。
 */
exports.checkSubscriptionStatus = onSchedule(
    {
      schedule: '0 0 * * *',
      timeZone: 'Asia/Tokyo',
      region: 'asia-northeast1',
    },
    async () => {
      const db = admin.firestore();
      const now = admin.firestore.Timestamp.now();

      const activeSubscriptions = await db.collectionGroup('subscription')
          .where('status', '==', 'active')
          .where('end_date', '<', now)
          .get();

      const batch = db.batch();
      let expiredCount = 0;
      let renewedCount = 0;

      for (const doc of activeSubscriptions.docs) {
        const subscription = doc.data();
        const userRef = doc.ref.parent.parent;
        // 退会済みでユーザー文書がない場合は、サブスクリプション側だけ更新する
        const userExists = (await userRef.get()).exists;

        if (subscription.payment_method === 'google_play' && subscription.purchase_token) {
          let info;
          try {
            const purchase = await googlePlay.getSubscriptionPurchase(subscription.purchase_token);
            info = googlePlay.toSubscriptionInfo(purchase, subscription.purchase_token, now);
          } catch (error) {
            // 問い合わせに失敗したときは期限切れにせず、翌日にもう一度確かめる
            console.error(`checkSubscriptionStatus: Google Play lookup failed path=${doc.ref.path}`, error.message);
            continue;
          }

          if (info.status === 'active') {
            batch.set(doc.ref, info, {merge: true});
            renewedCount++;
            continue;
          }
        }

        batch.update(doc.ref, {
          status: 'expired',
          plan: 'free',
          updated_at: now,
        });
        if (userExists) {
          batch.update(userRef, {
            subscriptionStatus: 'free',
            updated_at: now,
          });
        }
        expiredCount++;
      }

      if (expiredCount + renewedCount > 0) {
        await batch.commit();
      }
      console.log(`checkSubscriptionStatus: expired=${expiredCount} renewed=${renewedCount}`);

      return null;
    },
);

/**
 * Google Play レシートを検証し、サブスクリプション状態を更新
 */
exports.validateGooglePlayReceipt = onCall(
    {region: 'asia-northeast1', memory: '256MiB', timeoutSeconds: 60, enforceAppCheck: true},
    async (request) => {
      if (!request.auth) {
        console.error('validateGooglePlayReceipt: User not authenticated');
        throw new HttpsError('unauthenticated', 'User must be authenticated');
      }

      // アプリ（purchase_service.dart）は iOS と同じ receiptData という名前で購入トークンを送る
      const purchaseToken = request.data.purchaseToken || request.data.receiptData;
      const {productId} = request.data;
      const userId = request.auth.uid;

      console.log(`validateGooglePlayReceipt called for user: ${userId}, product: ${productId}`);

      if (!purchaseToken) {
        throw new HttpsError('invalid-argument', 'Purchase token is required');
      }

      try {
        const purchase = await googlePlay.getSubscriptionPurchase(purchaseToken);

        console.log(`Google Play state: ${purchase.subscriptionState} product=${purchase.lineItems?.[0]?.productId}`);

        // 1つの購入で複数アカウントをプレミアムにできないよう、別のユーザーに紐づいた購入は受け付けない
        const db = admin.firestore();
        const existing = await googlePlay.findSubscriptionByToken(db, purchaseToken, null);
        const existingUserRef = existing?.ref.parent.parent;
        if (existingUserRef && existingUserRef.id !== userId && (await existingUserRef.get()).exists) {
          console.warn(`validateGooglePlayReceipt: token already linked to another user (caller=${userId})`);
          throw new HttpsError('already-exists', 'This purchase is linked to another account');
        }

        const subscriptionInfo = googlePlay.toSubscriptionInfo(
            purchase, purchaseToken, admin.firestore.Timestamp.now());
        if (!subscriptionInfo.product_id) subscriptionInfo.product_id = productId;

        console.log('Parsed subscription info:', JSON.stringify(subscriptionInfo, null, 2));

        await updateUserSubscription(userId, subscriptionInfo);

        console.log('Google Play subscription updated successfully');

        return {
          success: true,
          subscription: subscriptionInfo,
        };
      } catch (error) {
        console.error('Google Play receipt validation failed:', error);
        console.error('Error stack:', error.stack);

        if (error instanceof HttpsError) {
          throw error;
        }

        throw new HttpsError('internal', `Google Play receipt validation failed: ${error.message}`);
      }
    },
);

/**
 * Apple Server Notifications v2 を受け取り、Firestoreを即座に更新する
 *
 * App Store Connect での設定:
 *   My Apps → App Information → App Store Server Notifications
 *   Production URL: https://<region>-<project>.cloudfunctions.net/appleServerNotification
 *
 * 対応通知タイプ:
 *   SUBSCRIBED       - 新規購入
 *   DID_RENEW        - 自動更新成功
 *   EXPIRED          - サブスク期限切れ
 *   DID_FAIL_TO_RENEW - 自動更新失敗（猶予期間あり）
 *   GRACE_PERIOD_EXPIRED - 猶予期間も終了
 *   REFUND           - 返金完了
 *   REVOKE           - ファミリー共有取り消し
 *
 * Apple のサーバーから直接 POST されるため App Check の対象外。
 */
exports.appleServerNotification = onRequest(
    {region: 'asia-northeast1', memory: '256MiB', timeoutSeconds: 60},
    async (req, res) => {
      if (req.method !== 'POST') {
        res.status(405).send('Method Not Allowed');
        return;
      }

      try {
        const {signedPayload} = req.body;
        if (!signedPayload) {
          console.error('appleServerNotification: signedPayload missing');
          res.status(400).send('Bad Request: signedPayload required');
          return;
        }

        const payloadBase64 = signedPayload.split('.')[1];
        const payloadJson = Buffer.from(payloadBase64, 'base64url').toString('utf8');
        const payload = JSON.parse(payloadJson);

        const notificationType = payload.notificationType;
        const subtype = payload.subtype;

        const transactionInfoBase64 = payload.data?.signedTransactionInfo?.split('.')[1];
        const renewalInfoBase64 = payload.data?.signedRenewalInfo?.split('.')[1];

        const transactionInfo = transactionInfoBase64 ?
          JSON.parse(Buffer.from(transactionInfoBase64, 'base64url').toString('utf8')) :
          null;

        const renewalInfo = renewalInfoBase64 ?
          JSON.parse(Buffer.from(renewalInfoBase64, 'base64url').toString('utf8')) :
          null;

        const originalTransactionId = transactionInfo?.originalTransactionId
          || renewalInfo?.originalTransactionId;

        console.log(`appleServerNotification: type=${notificationType} subtype=${subtype} txId=${originalTransactionId}`);

        if (!originalTransactionId) {
          console.error('appleServerNotification: originalTransactionId not found in payload');
          res.status(200).send('OK');
          return;
        }

        const db = admin.firestore();
        let subscriptionSnapshot = await db.collectionGroup('subscription')
            .where('transaction_id', '==', originalTransactionId)
            .limit(1)
            .get();

        if (subscriptionSnapshot.empty) {
          subscriptionSnapshot = await db.collectionGroup('subscription')
              .where('original_transaction_id', '==', originalTransactionId)
              .limit(1)
              .get();
        }

        if (subscriptionSnapshot.empty) {
          console.warn(`appleServerNotification: No user found for txId=${originalTransactionId}`);
          res.status(200).send('OK');
          return;
        }

        const subscriptionRef = subscriptionSnapshot.docs[0].ref;
        const userId = subscriptionRef.parent.parent.id;

        const now = admin.firestore.Timestamp.now();

        switch (notificationType) {
          case 'SUBSCRIBED':
          case 'DID_RENEW': {
            const expiresDateMs = transactionInfo?.expiresDate;
            const endDate = expiresDateMs ?
              admin.firestore.Timestamp.fromMillis(Number(expiresDateMs)) :
              null;
            await updateUserSubscription(userId, {
              plan: 'premium',
              status: 'active',
              end_date: endDate,
              auto_renewal: true,
              transaction_id: originalTransactionId,
              original_transaction_id: originalTransactionId,
              updated_at: now,
            });
            console.log(`appleServerNotification: ${notificationType} → premium userId=${userId} end_date=${endDate?.toDate()}`);
            break;
          }

          case 'EXPIRED':
          case 'GRACE_PERIOD_EXPIRED': {
            await updateUserSubscription(userId, {
              plan: 'free',
              status: 'expired',
              auto_renewal: false,
              updated_at: now,
            });
            console.log(`appleServerNotification: ${notificationType} → free userId=${userId}`);
            break;
          }

          case 'DID_FAIL_TO_RENEW': {
            await subscriptionRef.set({status: 'grace_period', updated_at: now}, {merge: true});
            console.log(`appleServerNotification: DID_FAIL_TO_RENEW → grace_period userId=${userId}`);
            break;
          }

          case 'REFUND':
          case 'REVOKE': {
            await updateUserSubscription(userId, {
              plan: 'free',
              status: 'free',
              auto_renewal: false,
              updated_at: now,
            });
            console.log(`appleServerNotification: ${notificationType} → free (revoked) userId=${userId}`);
            break;
          }

          default:
            console.log(`appleServerNotification: Unhandled type=${notificationType}, skipping`);
        }

        res.status(200).send('OK');
      } catch (error) {
        console.error('appleServerNotification: Error processing notification', error);
        res.status(200).send('OK');
      }
    },
);

/**
 * Google Play のリアルタイム デベロッパー通知（RTDN）を Pub/Sub で受け取り、Firestoreを即座に更新する
 *
 * Play Console での設定:
 *   収益化の設定 → リアルタイム デベロッパー通知 → トピック名 projects/my-character-app/topics/play-rtdn
 *   （トピックには google-play-developer-notifications@system.gserviceaccount.com のパブリッシャー権限が必要）
 *
 * 通知は「何か変わった」という合図としてだけ使い、状態は毎回 subscriptionsv2.get で Google に確かめる。
 * そのため通知の重複・順番の入れ替わりがあっても結果は変わらない。
 *   subscriptionNotification     - 購入・更新・解約・猶予期間・保留・期限切れなど → Google に問い合わせて反映
 *   voidedPurchaseNotification   - 返金・取り消し → 無料に戻す
 *   testNotification             - Play Console の「テスト通知を送信」→ ログのみ
 *
 * 購入トークンの持ち主が見つからないとき（購入の確認より先に通知が届いた等）は何もしない。
 * 直後の validateGooglePlayReceipt が正しい状態を書き込む。
 */
exports.googlePlayNotification = onMessagePublished(
    {topic: 'play-rtdn', region: 'asia-northeast1', memory: '256MiB', timeoutSeconds: 60},
    async (event) => {
      const notification = event.data.message.json;
      if (!notification || notification.packageName !== googlePlay.PACKAGE_NAME) {
        console.warn(`googlePlayNotification: ignored package=${notification?.packageName}`);
        return;
      }

      if (notification.testNotification) {
        console.log('googlePlayNotification: test notification received');
        return;
      }

      const db = admin.firestore();
      const now = admin.firestore.Timestamp.now();

      const voided = notification.voidedPurchaseNotification;
      if (voided) {
        const doc = await googlePlay.findSubscriptionByToken(db, voided.purchaseToken, null);
        if (!doc) {
          console.warn('googlePlayNotification: voided purchase for unknown token');
          return;
        }
        await googlePlay.writeSubscription(doc.ref, {
          plan: 'free',
          status: 'expired',
          auto_renewal: false,
          google_play_state: 'VOIDED',
          updated_at: now,
        });
        console.log(`googlePlayNotification: voided → free path=${doc.ref.path}`);
        return;
      }

      const subscriptionNotification = notification.subscriptionNotification;
      if (!subscriptionNotification?.purchaseToken) {
        console.warn('googlePlayNotification: unsupported notification', Object.keys(notification));
        return;
      }

      const purchaseToken = subscriptionNotification.purchaseToken;
      // エラーを投げると Pub/Sub が再送しないため（リトライ未設定）、ここでの失敗はログに残し日次チェックに任せる
      let purchase;
      try {
        purchase = await googlePlay.getSubscriptionPurchase(purchaseToken);
      } catch (error) {
        console.error('googlePlayNotification: Google Play lookup failed', error.message);
        return;
      }

      const doc = await googlePlay.findSubscriptionByToken(db, purchaseToken, purchase.linkedPurchaseToken);
      if (!doc) {
        console.warn(`googlePlayNotification: no user for token type=${subscriptionNotification.notificationType}`);
        return;
      }

      const info = googlePlay.toSubscriptionInfo(purchase, purchaseToken, now);
      await googlePlay.writeSubscription(doc.ref, info);
      console.log(`googlePlayNotification: type=${subscriptionNotification.notificationType} ` +
        `state=${purchase.subscriptionState} → ${info.status} path=${doc.ref.path}`);
    },
);
