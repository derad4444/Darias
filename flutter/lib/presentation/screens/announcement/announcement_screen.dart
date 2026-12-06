import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/announcement_model.dart';
import '../../providers/announcement_provider.dart';
import '../../providers/theme_provider.dart';

/// 種類ごとの印の色（不具合は目立つ色）
Color announcementKindColor(String kind, Color accentColor) => switch (kind) {
      'issue' => const Color(0xFFE5533D),
      'update' => const Color(0xFF2E9E5B),
      _ => accentColor,
    };

String _formatDate(DateTime d) =>
    '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

/// 運営からのお知らせの一覧（ホームのお知らせボタンから開く）
///
/// 新しい順に1ページ10件（[kAnnouncementPageSize]）。下の「前へ」「次へ」でページを切り替える。
/// ページは Firestore のカーソル（前のページの最後の文書）で読む。読んだページは画面を閉じるまで覚えておく
/// 仕様: shared/docs/functions/お知らせ機能仕様書.md
class AnnouncementListScreen extends ConsumerStatefulWidget {
  const AnnouncementListScreen({super.key});

  @override
  ConsumerState<AnnouncementListScreen> createState() => _AnnouncementListScreenState();
}

class _AnnouncementListScreenState extends ConsumerState<AnnouncementListScreen> {
  // 読んだページ（0始まり）と、各ページの最後の文書（次のページを読む起点）
  final List<List<Announcement>> _pages = [];
  final List<DocumentSnapshot<Map<String, dynamic>>> _pageEnds = [];
  int _page = 0;
  bool _hasNext = false;
  // ページごとに、その次のページがあるか
  final Map<int, bool> _hasNextAfter = {};
  bool _loading = true;
  bool _error = false;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _loadPage(0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadPage(int page) async {
    // 読んだことのあるページは読み直さない
    if (page < _pages.length) {
      setState(() {
        _page = page;
        _hasNext = _hasNextAfter[page] ?? false;
      });
      _scrollToTop();
      return;
    }
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      var q = announcementsQuery().limit(kAnnouncementPageSize + 1);
      if (page > 0) q = q.startAfterDocument(_pageEnds[page - 1]);
      final snap = await q.get();
      final docs = snap.docs;
      final hasNext = docs.length > kAnnouncementPageSize;
      final pageDocs = hasNext ? docs.sublist(0, kAnnouncementPageSize) : docs;
      if (!mounted) return;
      setState(() {
        _pages.add(pageDocs.map(Announcement.fromDoc).toList());
        if (pageDocs.isNotEmpty) _pageEnds.add(pageDocs.last);
        _hasNextAfter[page] = hasNext;
        _page = page;
        _hasNext = hasNext;
        _loading = false;
      });
      _scrollToTop();
    } catch (e) {
      debugPrint('⚠️ お知らせの読み込みに失敗: $e');
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  void _scrollToTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final backgroundGradient = ref.watch(backgroundGradientProvider);
    final accentColor = ref.watch(accentColorProvider);
    final textColor = ref.watch(colorSettingsProvider).textColor;
    final read = ref.watch(readAnnouncementIdsProvider);

    Widget body;
    if (_loading && _page >= _pages.length) {
      body = Center(child: CircularProgressIndicator(color: accentColor));
    } else if (_error && _page >= _pages.length) {
      body = _Message(text: 'お知らせを読み込めませんでした', textColor: textColor);
    } else if (_pages.isEmpty || (_page == 0 && _pages[0].isEmpty)) {
      body = _Message(text: 'お知らせはまだありません', textColor: textColor);
    } else {
      final list = _pages[_page];
      final showPager = _page > 0 || _hasNext;
      body = ListView(
        controller: _scroll,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          for (final a in list) ...[
            _AnnouncementTile(
              announcement: a,
              unread: isAnnouncementUnread(a, read),
              accentColor: accentColor,
              textColor: textColor,
              onTap: () {
                ref.read(readAnnouncementIdsProvider.notifier).markRead(a.id);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => AnnouncementDetailScreen(announcement: a)),
                );
              },
            ),
            const SizedBox(height: 10),
          ],
          if (showPager)
            _Pager(
              page: _page,
              hasPrev: _page > 0,
              hasNext: _hasNext,
              loading: _loading,
              accentColor: accentColor,
              textColor: textColor,
              onPrev: () => _loadPage(_page - 1),
              onNext: () => _loadPage(_page + 1),
            ),
        ],
      );
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: textColor),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('お知らせ', style: TextStyle(color: textColor)),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: Container(
        decoration: BoxDecoration(gradient: backgroundGradient),
        child: SafeArea(child: body),
      ),
    );
  }
}

class _Pager extends StatelessWidget {
  final int page;
  final bool hasPrev;
  final bool hasNext;
  final bool loading;
  final Color accentColor;
  final Color textColor;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  const _Pager({
    required this.page,
    required this.hasPrev,
    required this.hasNext,
    required this.loading,
    required this.accentColor,
    required this.textColor,
    required this.onPrev,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final style = TextButton.styleFrom(foregroundColor: accentColor);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          TextButton.icon(
            style: style,
            onPressed: hasPrev && !loading ? onPrev : null,
            icon: const Icon(Icons.chevron_left_rounded),
            label: const Text('前へ'),
          ),
          const SizedBox(width: 12),
          Text('${page + 1}ページ', style: TextStyle(fontSize: 14, color: textColor)),
          const SizedBox(width: 12),
          // 次へは「アイコンが右」にする
          TextButton(
            style: style,
            onPressed: hasNext && !loading ? onNext : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('次へ'),
                if (loading)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: accentColor),
                    ),
                  )
                else
                  const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  final Color textColor;

  const _Message({required this.text, required this.textColor});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(text, style: TextStyle(fontSize: 14, color: textColor.withValues(alpha: 0.7))),
    );
  }
}

class _KindChip extends StatelessWidget {
  final String kind;
  final String label;
  final Color accentColor;

  const _KindChip({required this.kind, required this.label, required this.accentColor});

  @override
  Widget build(BuildContext context) {
    final color = announcementKindColor(kind, accentColor);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color)),
    );
  }
}

/// ネットの画像（読み込み中・失敗のときは薄い枠だけ出す）
class _NetImage extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;

  const _NetImage({required this.url, this.fit = BoxFit.cover, this.width, this.height});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(width: width, height: height, color: Colors.white.withValues(alpha: 0.2));
    return CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      width: width,
      height: height,
      placeholder: (_, _) => placeholder,
      errorWidget: (_, _, _) => placeholder,
    );
  }
}

class _AnnouncementTile extends StatelessWidget {
  final Announcement announcement;
  final bool unread;
  final Color accentColor;
  final Color textColor;
  final VoidCallback onTap;

  const _AnnouncementTile({
    required this.announcement,
    required this.unread,
    required this.accentColor,
    required this.textColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final a = announcement;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: unread ? 0.25 : 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: a.kind == 'issue'
                ? announcementKindColor(a.kind, accentColor).withValues(alpha: 0.5)
                : Colors.white.withValues(alpha: 0.2),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (a.thumbnailUrl != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: _NetImage(url: a.thumbnailUrl!, width: 64, height: 64),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _KindChip(kind: a.kind, label: a.kindLabel, accentColor: accentColor),
                      const SizedBox(width: 8),
                      Text(
                        _formatDate(a.createdAt),
                        style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.6)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    a.title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: unread ? FontWeight.bold : FontWeight.w500,
                      color: textColor,
                    ),
                  ),
                  if (a.body.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      a.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, height: 1.4, color: textColor.withValues(alpha: 0.75)),
                    ),
                  ],
                ],
              ),
            ),
            if (unread)
              Container(
                margin: const EdgeInsets.only(left: 8, top: 4),
                width: 9,
                height: 9,
                decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
              ),
          ],
        ),
      ),
    );
  }
}

/// お知らせの本文（サムネイル → 種類・日付 → タイトル → 本文 → 本文の画像）
class AnnouncementDetailScreen extends ConsumerWidget {
  final Announcement announcement;

  const AnnouncementDetailScreen({super.key, required this.announcement});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backgroundGradient = ref.watch(backgroundGradientProvider);
    final accentColor = ref.watch(accentColorProvider);
    final textColor = ref.watch(colorSettingsProvider).textColor;
    final a = announcement;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: textColor),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('お知らせ', style: TextStyle(color: textColor)),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: Container(
        decoration: BoxDecoration(gradient: backgroundGradient),
        child: SafeArea(
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              if (a.thumbnailUrl != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: _NetImage(url: a.thumbnailUrl!, fit: BoxFit.fitWidth),
                ),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  _KindChip(kind: a.kind, label: a.kindLabel, accentColor: accentColor),
                  const SizedBox(width: 8),
                  Text(
                    _formatDate(a.createdAt),
                    style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.6)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                a.title,
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: textColor),
              ),
              const SizedBox(height: 16),
              SelectableText(
                a.body,
                style: TextStyle(fontSize: 15, height: 1.7, color: textColor),
              ),
              for (final url in a.imageUrls) ...[
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: _NetImage(url: url, fit: BoxFit.fitWidth),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
