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

  /// アプリを開いたときにポップアップで出すか（運営ダッシュボードの「アプリを開いたときに表示する」）
  final bool popup;

  /// サムネイル（一覧のカードの上と、本文の上に大きく出す横長の画像）。無ければ null
  final String? thumbnailUrl;

  /// 本文の画像（6枚まで）。本文の `[画像1]` が1枚目を指す。読めない画像は null（番号をずらさないため）
  final List<String?> imageUrls;

  const Announcement({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    this.popup = false,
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
      popup: d['popup'] == true,
      thumbnailUrl: urlOf(d['thumbnail']),
      imageUrls: images is List ? images.map(urlOf).toList() : const [],
    );
  }

  /// 本文を文章と画像に分ける。本文の `[画像N]` の場所に N 枚目の画像を入れる。
  /// 本文で使っていない画像は最後に順に並べる。無い番号の `[画像N]` は消す
  List<AnnouncementBodyPart> get bodyParts {
    final parts = <AnnouncementBodyPart>[];
    final used = <int>{};
    var last = 0;
    void addText(String t) {
      final trimmed = t.replaceAll(RegExp(r'^\n+|\n+$'), '');
      if (trimmed.trim().isNotEmpty) parts.add(AnnouncementBodyPart.text(trimmed));
    }
    for (final m in kAnnouncementImageToken.allMatches(body)) {
      addText(body.substring(last, m.start));
      last = m.end;
      final i = int.parse(m.group(1)!) - 1;
      final url = i >= 0 && i < imageUrls.length ? imageUrls[i] : null;
      if (url != null) {
        parts.add(AnnouncementBodyPart.image(url));
        used.add(i);
      }
    }
    addText(body.substring(last));
    for (var i = 0; i < imageUrls.length; i++) {
      final url = imageUrls[i];
      if (url != null && !used.contains(i)) parts.add(AnnouncementBodyPart.image(url));
    }
    return parts;
  }

  /// 一覧・詳細に出す種類の名前
  String get kindLabel => switch (kind) {
        'update' => 'アップデート',
        'issue' => '不具合',
        _ => 'お知らせ',
      };
}

/// 本文の中の画像の場所の印（運営ダッシュボードの「本文に画像を入れる」が入れる）
final RegExp kAnnouncementImageToken = RegExp(r'\[画像(\d+)\]');

/// 本文の一部（文章か画像のどちらか）
class AnnouncementBodyPart {
  final String? text;
  final String? imageUrl;

  const AnnouncementBodyPart.text(String this.text) : imageUrl = null;
  const AnnouncementBodyPart.image(String this.imageUrl) : text = null;
}
