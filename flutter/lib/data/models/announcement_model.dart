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

  const Announcement({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
  });

  factory Announcement.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    final created = d['createdAt'];
    return Announcement(
      id: doc.id,
      kind: d['kind'] is String ? d['kind'] as String : 'info',
      title: d['title'] is String ? d['title'] as String : '',
      body: d['body'] is String ? d['body'] as String : '',
      createdAt: created is Timestamp ? created.toDate() : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  /// 一覧・詳細に出す種類の名前
  String get kindLabel => switch (kind) {
        'update' => 'アップデート',
        'issue' => '不具合',
        _ => 'お知らせ',
      };
}
