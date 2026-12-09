import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/growth_level.dart';
import '../../data/models/badge_model.dart';
import 'auth_provider.dart';

export '../../core/constants/growth_level.dart';
export '../../data/models/badge_model.dart';

final badgeStateProvider = StreamProvider<BadgeState>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return Stream.value(const BadgeState());
  return ref
      .watch(firestoreProvider)
      .collection('users')
      .doc(userId)
      .collection('personalityBadges')
      .doc('current')
      .snapshots()
      .map((doc) => BadgeState.fromMap(doc.data()));
});

/// ホーム以外（キャラクター詳細・自分会議）でバッジが選ばれたときに、
/// ホーム画面へ質問を出してもらうための受け渡し。ホームが読んだら null に戻す
final requestedBadgeKeyProvider = StateProvider<String?>((ref) => null);

/// 成長段階（0〜4。`growthLevelLabel` 参照）。`users/{uid}.growthLevel`
///
/// 5軸に1問ずつ答えるごとに1段階上がる（Cloud Function が保存する）。
/// 元素の表示・相性診断と自分会議の解放・返答の深さはこれで判定する。
/// growthLevel が無い人（付け替え前）は growthStage から換算する（`growthLevelFromUserData`）
final growthLevelProvider = StreamProvider<int>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return Stream.value(0);
  return ref
      .watch(firestoreProvider)
      .collection('users')
      .doc(userId)
      .snapshots()
      .map((doc) => growthLevelFromUserData(doc.data()));
});

/// 幼少期に上がって相性診断がひらいたことを示すフラグ（`personalityMeta/current.pendingCompatibilityUnlock`）
///
/// サーバーが幼少期に上がったときに立てる。相性診断を初めて開いたときに解放の演出を出し、
/// [clearCompatibilityUnlock] で戻す。
final pendingCompatibilityUnlockProvider = StreamProvider<bool>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return Stream.value(false);
  return ref
      .watch(firestoreProvider)
      .collection('users')
      .doc(userId)
      .collection('personalityMeta')
      .doc('current')
      .snapshots()
      .map((doc) => (doc.data()?['pendingCompatibilityUnlock'] as bool?) ?? false);
});

/// 相性診断の解放の演出を出したので、フラグを戻す
Future<void> clearCompatibilityUnlock(WidgetRef ref) async {
  final userId = ref.read(currentUserIdProvider);
  if (userId == null) return;
  try {
    await ref
        .read(firestoreProvider)
        .collection('users')
        .doc(userId)
        .collection('personalityMeta')
        .doc('current')
        .set({'pendingCompatibilityUnlock': false}, SetOptions(merge: true));
  } catch (e) {
    debugPrint('⚠️ 相性診断の解放フラグを戻せなかった: $e');
  }
}

/// バッジの質問を出してもらう（Cloud Function `startBadgeQuestion`）
class BadgeService {
  final FirebaseFunctions _functions;

  BadgeService(this._functions);

  /// [source] は 'opener'（ホームの最初の話題）か 'badge'（バッジ画面から）
  /// [slotKey] は1問だけ答え直すときの枠（`r1_energy_b` の形）
  Future<BadgeQuestion?> startQuestion({required String source, String? badgeKey, String? slotKey}) async {
    try {
      final result = await _functions.httpsCallable('startBadgeQuestion').call<Map<String, dynamic>>({
        'source': source,
        'badgeKey': ?badgeKey,
        'slotKey': ?slotKey,
      });
      return BadgeQuestion.fromMap(result.data['question']);
    } catch (e) {
      debugPrint('⚠️ startBadgeQuestion error: $e');
      return null;
    }
  }
}

final badgeServiceProvider = Provider<BadgeService>((ref) {
  return BadgeService(FirebaseFunctions.instanceFor(region: 'asia-northeast1'));
});
