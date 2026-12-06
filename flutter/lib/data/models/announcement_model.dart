import 'package:cloud_firestore/cloud_firestore.dart';

/// 運営からのお知らせ（Firestore `announcements/{id}`）
///
/// 運営ダッシュボードから書く。アプリは公開中（visible == true）のものだけ読む。
/// 仕様: shared/docs/functions/お知らせ機能仕様書.md
class Announcement {
  final String id;

  /// 'info'（お知らせ） / 'update'（アップデート） / 'issue'（不具合）
  final String kind;
  final String title;
  final String body;
  final DateTime createdAt;

  /// サムネイル（一覧の小さい画像・本文の上の見出し画像）。無ければ null
  final String? thumbnailUrl;

  /// 本文の下に並べる画像（6枚まで）
  final List<String> imageUrls;

  const Announcement({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    this.thumbnailUrl,
    this.imageUrls = const [],
  });

  factory Announcement.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    final created = d['createdAt'];
    // 画像は {url, path} の形で入っている（運営ダッシュボードが Storage に置いたもの）
    String? urlOf(Object? m) {
      final url = m is Map ? m['url'] : null;
      return url is String && url.startsWith('https://') ? url : null;
    }
    final images = d['images'];
    return Announcement(
      id: doc.id,
      kind: d['kind'] is String ? d['kind'] as String : 'info',
      title: d['title'] is String ? d['title'] as String : '',
      body: d['body'] is String ? d['body'] as String : '',
      createdAt: created is Timestamp ? created.toDate() : DateTime.fromMillisecondsSinceEpoch(0),
      thumbnailUrl: urlOf(d['thumbnail']),
      imageUrls: images is List ? images.map(urlOf).whereType<String>().toList() : const [],
    );
  }

  /// 一覧・詳細に出す種類の名前
  String get kindLabel => switch (kind) {
        'update' => 'アップデート',
        'issue' => '不具合',
        _ => 'お知らせ',
      };
}
