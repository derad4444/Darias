import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/announcement_model.dart';
import '../../providers/announcement_provider.dart';
import '../../providers/theme_provider.dart';

/// サムネイルの縦横比（横3:縦1）。運営ダッシュボードもこの比率で切り抜いて上げる
const double kAnnouncementThumbAspect = 3;

/// 種類ごとの印の色（不具合は目立つ色）
Color announcementKindColor(String kind, Color accentColor) => switch (kind) {
      'issue' => const Color(0xFFE5533D),
      'update' => const Color(0xFF2E9E5B),
      _ => accentColor,
    };

String _two(int n) => n.toString().padLeft(2, '0');
String _formatDate(DateTime d) => '${d.year}/${_two(d.month)}/${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';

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
    final state = ref.watch(announcementUserStateProvider).valueOrNull ?? const AnnouncementUserState();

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
              unread: isAnnouncementUnread(a, state),
              accentColor: accentColor,
              textColor: textColor,
              onTap: () {
                markAnnouncementRead(ref, a.id);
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [color.withValues(alpha: 0.75), color]),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white)),
    );
  }
}

/// 未読・既読の印（未読は赤い「NEW」、既読は薄い「既読」）
class _ReadMark extends StatelessWidget {
  final bool unread;
  final Color textColor;

  const _ReadMark({required this.unread, required this.textColor});

  @override
  Widget build(BuildContext context) {
    if (!unread) {
      return Text('既読', style: TextStyle(fontSize: 11, color: textColor.withValues(alpha: 0.45)));
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: const Color(0xFFFF3B30), borderRadius: BorderRadius.circular(8)),
      child: const Text('NEW', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white)),
    );
  }
}

/// ネットの画像（読み込み中・失敗のときは薄い枠だけ出す）
///
/// 本文の画像（fitWidth）は高さが決まっていないので、読み込み中の枠は高さ160にする
class _NetImage extends StatelessWidget {
  final String url;
  final BoxFit fit;

  const _NetImage({required this.url, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      height: fit == BoxFit.fitWidth ? 160 : null,
      color: Colors.white.withValues(alpha: 0.2),
    );
    return CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      width: double.infinity,
      placeholder: (_, _) => placeholder,
      errorWidget: (_, _, _) => placeholder,
    );
  }
}

/// 一覧のカード。サムネイルがあればカードの上に横長で大きく出し、その下に種類・日時・タイトル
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
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: unread ? 0.55 : 0.35),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: a.kind == 'issue'
                ? announcementKindColor(a.kind, accentColor).withValues(alpha: 0.6)
                : Colors.white.withValues(alpha: 0.5),
          ),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 8, offset: const Offset(0, 3)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (a.thumbnailUrl != null)
              AspectRatio(
                aspectRatio: kAnnouncementThumbAspect,
                child: _NetImage(url: a.thumbnailUrl!),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _KindChip(kind: a.kind, label: a.kindLabel, accentColor: accentColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _formatDate(a.createdAt),
                          style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.6)),
                        ),
                      ),
                      _ReadMark(unread: unread, textColor: textColor),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    a.title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: unread ? FontWeight.bold : FontWeight.w500,
                      color: textColor.withValues(alpha: unread ? 1 : 0.8),
                    ),
                  ),
                ],
              ),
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
                  child: AspectRatio(
                    aspectRatio: kAnnouncementThumbAspect,
                    child: _NetImage(url: a.thumbnailUrl!),
                  ),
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
              // 本文の [画像N] の場所に画像を入れる（Announcement.bodyParts）
              for (final part in a.bodyParts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: part.imageUrl != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: _NetImage(url: part.imageUrl!, fit: BoxFit.fitWidth),
                        )
                      : SelectableText(
                          part.text!,
                          style: TextStyle(fontSize: 15, height: 1.7, color: textColor),
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// アプリを開いたときのお知らせのポップアップ（後ろの画面が透けるダイアログ）
///
/// サムネイル・種類・日時・タイトル・本文の書き出し。「詳しく見る」で本文を開いて既読にする。
/// どちらのボタンで閉じても、このお知らせ（とそれより前のポップアップ）は二度と出さない
Future<void> showAnnouncementPopup(BuildContext context, WidgetRef ref, Announcement a) async {
  // 出した時点で見たことにする（閉じる前にアプリを落としても、次に開いたときに同じものを出さない）
  markAnnouncementPopupSeen(ref, a);
  final openDetail = await showDialog<bool>(
    context: context,
    builder: (_) => _AnnouncementPopup(announcement: a),
  );
  if (openDetail != true || !context.mounted) return;
  markAnnouncementRead(ref, a.id);
  // 本文を閉じるまで待つ（このあとホームが出すデイリーミッションが本文の上に重ならないように）
  await Navigator.push(context, MaterialPageRoute(builder: (_) => AnnouncementDetailScreen(announcement: a)));
}

class _AnnouncementPopup extends ConsumerWidget {
  final Announcement announcement;

  const _AnnouncementPopup({required this.announcement});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accentColor = ref.watch(accentColorProvider);
    const textColor = Color(0xFF333333);
    final a = announcement;
    // 本文の書き出し（画像の印は除く）
    final preview = a.bodyParts.where((p) => p.text != null).map((p) => p.text!).join('\n').trim();

    return Dialog(
      backgroundColor: Colors.white,
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (a.thumbnailUrl != null)
            AspectRatio(aspectRatio: kAnnouncementThumbAspect, child: _NetImage(url: a.thumbnailUrl!)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _KindChip(kind: a.kind, label: a.kindLabel, accentColor: accentColor),
                    const SizedBox(width: 8),
                    Text(_formatDate(a.createdAt),
                        style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.6))),
                  ],
                ),
                const SizedBox(height: 10),
                Text(a.title,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: textColor)),
                if (preview.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    preview,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, height: 1.6, color: textColor.withValues(alpha: 0.85)),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    style: TextButton.styleFrom(foregroundColor: textColor.withValues(alpha: 0.7)),
                    child: const Text('閉じる'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    style: FilledButton.styleFrom(backgroundColor: accentColor),
                    child: const Text('詳しく見る', style: TextStyle(color: Colors.white)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
