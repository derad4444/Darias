import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// 読んだお知らせのID（端末ごとに保存）
final readAnnouncementIdsProvider =
    StateNotifierProvider<ReadAnnouncementIdsNotifier, Set<String>>((ref) {
  return ReadAnnouncementIdsNotifier();
});

class ReadAnnouncementIdsNotifier extends StateNotifier<Set<String>> {
  static const _key = 'read_announcement_ids';
  // 保存するIDの上限（未読として数える範囲より十分多ければよい）
  static const _maxStored = 100;

  ReadAnnouncementIdsNotifier() : super(const {}) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = {...state, ...(prefs.getStringList(_key) ?? const [])};
  }

  Future<void> markRead(String id) async {
    if (state.contains(id)) return;
    final next = [...state, id];
    final trimmed = next.length > _maxStored ? next.sublist(next.length - _maxStored) : next;
    state = trimmed.toSet();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, trimmed);
  }
}

/// 未読のお知らせの数（ホームのお知らせボタンの赤丸）。最新の1ページ分から数える
final unreadAnnouncementCountProvider = Provider<int>((ref) {
  final list = ref.watch(latestAnnouncementsProvider).valueOrNull ?? const [];
  final read = ref.watch(readAnnouncementIdsProvider);
  return list.where((a) => isAnnouncementUnread(a, read)).length;
});

/// お知らせが未読かどうか（一覧の印）
bool isAnnouncementUnread(Announcement a, Set<String> read) {
  final since = DateTime.now().subtract(const Duration(days: kAnnouncementUnreadDays));
  return !read.contains(a.id) && a.createdAt.isAfter(since);
}
