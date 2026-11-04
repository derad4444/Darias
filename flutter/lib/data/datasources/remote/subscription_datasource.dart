import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../models/subscription_model.dart';

/// サブスクリプション関連のFirestore操作を行うデータソース（読み取り専用）
///
/// subscription/current はサーバー（レシート検証・ストアの通知）だけが書く。firestore.rules で本人の書き込みは禁止
class SubscriptionDatasource {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  SubscriptionDatasource({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  /// 現在のユーザーID
  String? get _userId => _auth.currentUser?.uid;

  /// サブスクリプションドキュメントへの参照
  DocumentReference<Map<String, dynamic>>? get _subscriptionRef {
    final userId = _userId;
    if (userId == null) return null;
    return _firestore
        .collection('users')
        .doc(userId)
        .collection('subscription')
        .doc('current');
  }

  /// サブスクリプション状態を取得
  Future<SubscriptionModel> getSubscription() async {
    final ref = _subscriptionRef;
    if (ref == null) {
      return SubscriptionModel.free();
    }

    try {
      final doc = await ref.get();
      if (!doc.exists || doc.data() == null) {
        return SubscriptionModel.free();
      }
      return SubscriptionModel.fromFirestore(doc.data()!);
    } catch (e) {
      print('❌ SubscriptionDatasource: Failed to get subscription - $e');
      return SubscriptionModel.free();
    }
  }

  /// サブスクリプション状態をリアルタイムで監視
  Stream<SubscriptionModel> watchSubscription() {
    final ref = _subscriptionRef;
    if (ref == null) {
      return Stream.value(SubscriptionModel.free());
    }

    return ref.snapshots().map((doc) {
      if (!doc.exists || doc.data() == null) {
        return SubscriptionModel.free();
      }
      return SubscriptionModel.fromFirestore(doc.data()!);
    }).handleError((error) {
      print('❌ SubscriptionDatasource: Stream error - $error');
      return SubscriptionModel.free();
    });
  }
}
