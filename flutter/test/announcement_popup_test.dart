import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:darias/data/models/announcement_model.dart';
import 'package:darias/presentation/providers/announcement_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 10, 12);
  Announcement a(String id, int daysAgo, {bool popup = true}) => Announcement(
        id: id,
        kind: 'update',
        title: id,
        body: '',
        createdAt: now.subtract(Duration(days: daysAgo)),
        popup: popup,
      );
  Announcement? pick(List<Announcement> latest,
          {AnnouncementUserState state = const AnnouncementUserState(), DateTime? created}) =>
      pickAnnouncementPopup(latest: latest, state: state, accountCreatedAt: created, now: now);

  test('「開いたときに表示」付きのうち一番新しい1件だけ出す', () {
    expect(pick([a('n', 0, popup: false), a('b', 1), a('c', 2)])?.id, 'b');
  });

  test('見たポップアップと、それより前のものは出さない', () {
    final seen = AnnouncementUserState(popupSeenAt: now.subtract(const Duration(days: 1)));
    expect(pick([a('b', 1), a('c', 2)], state: seen), isNull);
    expect(pick([a('x', 0), a('b', 1)], state: seen)?.id, 'x');
  });

  test('読んだものは飛ばす・30日より前と登録より前のものは出さない', () {
    expect(pick([a('b', 1), a('c', 2)], state: const AnnouncementUserState(readIds: ['b']))?.id, 'c');
    expect(pick([a('old', 31)]), isNull);
    expect(pick([a('b', 3)], created: now.subtract(const Duration(days: 1))), isNull);
  });

  test('記録は Firestore の形から読める', () {
    final s = AnnouncementUserState.fromMap({'readIds': ['a', 1], 'popupSeenAt': Timestamp.fromDate(now)});
    expect(s.readIds, ['a']);
    expect(s.popupSeenAt, now);
    expect(AnnouncementUserState.fromMap(null).readIds, isEmpty);
  });
}
