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
/// 各お知らせは×（または左へスワイプ）でそのユーザーの一覧から消せる（端末ごと）
/// 仕様: shared/docs/functions/お知らせ機能仕様書.md
class AnnouncementListScreen extends ConsumerWidget {
  const AnnouncementListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backgroundGradient = ref.watch(backgroundGradientProvider);
    final accentColor = ref.watch(accentColorProvider);
    final textColor = ref.watch(colorSettingsProvider).textColor;
    final listAsync = ref.watch(shownAnnouncementsProvider);
    final read = ref.watch(readAnnouncementIdsProvider);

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
          child: listAsync.when(
            loading: () => Center(child: CircularProgressIndicator(color: accentColor)),
            error: (e, st) => _Message(text: 'お知らせを読み込めませんでした', textColor: textColor),
            data: (list) {
              if (list.isEmpty) return _Message(text: 'お知らせはまだありません', textColor: textColor);
              return ListView.separated(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final a = list[i];
                  void dismiss() {
                    // 消したものは既読にもしておく（未読の数に残さない）
                    ref.read(readAnnouncementIdsProvider.notifier).add(a.id);
                    ref.read(dismissedAnnouncementIdsProvider.notifier).add(a.id);
                  }
                  return Dismissible(
                    key: ValueKey(a.id),
                    direction: DismissDirection.endToStart,
                    onDismissed: (_) => dismiss(),
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 20),
                      child: Icon(Icons.delete_outline, color: textColor.withValues(alpha: 0.6)),
                    ),
                    child: _AnnouncementTile(
                      announcement: a,
                      unread: isAnnouncementUnread(a, read),
                      accentColor: accentColor,
                      textColor: textColor,
                      onDismiss: dismiss,
                      onTap: () {
                        ref.read(readAnnouncementIdsProvider.notifier).add(a.id);
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => AnnouncementDetailScreen(announcement: a)),
                        );
                      },
                    ),
                  );
                },
              );
            },
          ),
        ),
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

class _AnnouncementTile extends StatelessWidget {
  final Announcement announcement;
  final bool unread;
  final Color accentColor;
  final Color textColor;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  const _AnnouncementTile({
    required this.announcement,
    required this.unread,
    required this.accentColor,
    required this.textColor,
    required this.onTap,
    required this.onDismiss,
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
            Column(
              children: [
                // 一覧から消す（このユーザーにだけ。端末ごと）
                Semantics(
                  button: true,
                  label: 'このお知らせを一覧から消す',
                  child: GestureDetector(
                    onTap: onDismiss,
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8, bottom: 6),
                      child: Icon(Icons.close_rounded, size: 18, color: textColor.withValues(alpha: 0.5)),
                    ),
                  ),
                ),
                if (unread)
                  Container(
                    margin: const EdgeInsets.only(left: 8),
                    width: 9,
                    height: 9,
                    decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// お知らせの本文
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
            ],
          ),
        ),
      ),
    );
  }
}
