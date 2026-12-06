import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/announcement_model.dart';
import 'auth_provider.dart';

/// 一覧に出すお知らせの数（新しい順）
const int kAnnouncementListLimit = 30;

/// 未読として数えるのは、この日数以内に出たお知らせだけ
/// （はじめて使う人に、昔のお知らせまで未読で並べないため）
const int kAnnouncementUnreadDays = 30;

/// 公開中のお知らせ（新しい順）。運営がダッシュボードで出す・直す・隠すと、すぐ反映される
final announcementsProvider = StreamProvider<List<Announcement>>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return Stream.value(const []);
  return FirebaseFirestore.instance
      .collection('announcements')
      .where('visible', isEqualTo: true)
      .orderBy('createdAt', descending: true)
      .limit(kAnnouncementListLimit)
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
  // 保存するIDの上限（一覧に出る数より多ければよい）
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

/// 未読のお知らせの数（ホームのベルの赤丸）
final unreadAnnouncementCountProvider = Provider<int>((ref) {
  final list = ref.watch(announcementsProvider).valueOrNull ?? const [];
  final read = ref.watch(readAnnouncementIdsProvider);
  return list.where((a) => isAnnouncementUnread(a, read)).length;
});

/// お知らせが未読かどうか（一覧の印）
bool isAnnouncementUnread(Announcement a, Set<String> read) {
  final since = DateTime.now().subtract(const Duration(days: kAnnouncementUnreadDays));
  return !read.contains(a.id) && a.createdAt.isAfter(since);
}
