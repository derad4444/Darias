import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/announcement_model.dart';
import 'auth_provider.dart';

/// 一覧の1ページに出すお知らせの数（新しい順）
const int kAnnouncementPageSize = 10;

/// 未読として数えるのは、この日数以内に出たお知らせだけ
/// （はじめて使う人に、昔のお知らせまで未読で並べないため）
const int kAnnouncementUnreadDays = 30;

/// 公開中のお知らせのクエリ（新しい順）
Query<Map<String, dynamic>> announcementsQuery() => FirebaseFirestore.instance
    .collection('announcements')
    .where('visible', isEqualTo: true)
    .orderBy('createdAt', descending: true);

/// 最新のお知らせ（1ページ分）。未読の数に使う。運営が出す・直す・隠すとすぐ反映される
final latestAnnouncementsProvider = StreamProvider<List<Announcement>>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return Stream.value(const []);
  return announcementsQuery()
      .limit(kAnnouncementPageSize)
      .snapshots()
      .map((s) => s.docs.map(Announcement.fromDoc).toList());
});

/// このユーザーのお知らせの記録（読んだお知らせ・ポップアップをどこまで見たか）
///
/// Firestore `users/{uid}/announcementState/current` に置く（機種変更しても残るように、端末ではなくユーザーごと）
class AnnouncementUserState {
  /// 読んだお知らせのID（古い順。最大 [kAnnouncementMaxReadIds] 件）
  final List<String> readIds;

  /// ここまでに出たポップアップは見た（見たお知らせの createdAt）。無ければまだ1回も見ていない
  final DateTime? popupSeenAt;

  const AnnouncementUserState({this.readIds = const [], this.popupSeenAt});

  factory AnnouncementUserState.fromMap(Map<String, dynamic>? d) {
    final ids = d?['readIds'];
    final seen = d?['popupSeenAt'];
    return AnnouncementUserState(
      readIds: ids is List ? ids.whereType<String>().toList() : const [],
      popupSeenAt: seen is Timestamp ? seen.toDate() : null,
    );
  }

  bool isRead(String id) => readIds.contains(id);
}

/// 読んだお知らせのIDを残す上限（未読として数える範囲より十分多ければよい）
const int kAnnouncementMaxReadIds = 100;

DocumentReference<Map<String, dynamic>> _stateDoc(String userId) => FirebaseFirestore.instance
    .collection('users')
    .doc(userId)
    .collection('announcementState')
    .doc('current');

/// このユーザーのお知らせの記録。読み込み中は null
final announcementUserStateProvider = StreamProvider<AnnouncementUserState?>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return Stream.value(null);
  return _stateDoc(userId).snapshots().map((s) => AnnouncementUserState.fromMap(s.data()));
});

/// お知らせを読んだことにする（一覧のカード・ポップアップの「詳しく見る」）
Future<void> markAnnouncementRead(WidgetRef ref, String id) async {
  final userId = ref.read(currentUserIdProvider);
  final state = ref.read(announcementUserStateProvider).valueOrNull;
  if (userId == null || state == null || state.isRead(id)) return;
  final next = [...state.readIds, id];
  final trimmed = next.length > kAnnouncementMaxReadIds ? next.sublist(next.length - kAnnouncementMaxReadIds) : next;
  try {
    await _stateDoc(userId).set({'readIds': trimmed}, SetOptions(merge: true));
  } catch (e) {
    debugPrint('⚠️ お知らせの既読の保存に失敗: $e');
  }
}

/// ポップアップを見たことにする（そのお知らせより前のポップアップもまとめて見たことになる）
Future<void> markAnnouncementPopupSeen(WidgetRef ref, Announcement a) async {
  final userId = ref.read(currentUserIdProvider);
  if (userId == null) return;
  try {
    await _stateDoc(userId).set({'popupSeenAt': Timestamp.fromDate(a.createdAt)}, SetOptions(merge: true));
  } catch (e) {
    debugPrint('⚠️ お知らせのポップアップの記録に失敗: $e');
  }
}

/// アプリを開いたときにポップアップで出すお知らせ（無ければ null）
///
/// [latest] は新しい順。「開いたときに表示」付きで、まだ見ていない・読んでいないもののうち一番新しい1件。
/// 出てから [kAnnouncementUnreadDays] 日を過ぎたもの・登録より前に出たものは出さない
Announcement? pickAnnouncementPopup({
  required List<Announcement> latest,
  required AnnouncementUserState state,
  required DateTime? accountCreatedAt,
  required DateTime now,
}) {
  final since = now.subtract(const Duration(days: kAnnouncementUnreadDays));
  for (final a in latest) {
    if (!a.popup) continue;
    // 新しい順なので、ここより後はもっと古い
    if (!a.createdAt.isAfter(since)) return null;
    if (state.popupSeenAt != null && !a.createdAt.isAfter(state.popupSeenAt!)) return null;
    if (accountCreatedAt != null && a.createdAt.isBefore(accountCreatedAt)) return null;
    if (state.isRead(a.id)) continue;
    return a;
  }
  return null;
}

/// 未読のお知らせの数（ホームのお知らせボタンの赤丸）。最新の1ページ分から数える。記録の読み込み中は0
final unreadAnnouncementCountProvider = Provider<int>((ref) {
  final list = ref.watch(latestAnnouncementsProvider).valueOrNull ?? const [];
  final state = ref.watch(announcementUserStateProvider).valueOrNull;
  if (state == null) return 0;
  return list.where((a) => isAnnouncementUnread(a, state)).length;
});

/// お知らせが未読かどうか（一覧の印）
bool isAnnouncementUnread(Announcement a, AnnouncementUserState state) {
  final since = DateTime.now().subtract(const Duration(days: kAnnouncementUnreadDays));
  return !state.isRead(a.id) && a.createdAt.isAfter(since);
}
