import 'package:darias/data/models/announcement_model.dart';
import 'package:flutter_test/flutter_test.dart';

Announcement _a(String body, List<String?> images) => Announcement(
      id: 'x',
      kind: 'info',
      title: 't',
      body: body,
      createdAt: DateTime(2026, 12, 6),
      imageUrls: images,
    );

List<String> _describe(Announcement a) =>
    a.bodyParts.map((p) => p.imageUrl != null ? 'img:${p.imageUrl}' : 'text:${p.text}').toList();

void main() {
  group('本文の画像の差し込み', () {
    test('[画像N] の場所に N 枚目の画像を入れる', () {
      final a = _a('はじめに\n[画像2]\nまんなか\n[画像1]\nおわり', ['u1', 'u2']);
      expect(_describe(a), ['text:はじめに', 'img:u2', 'text:まんなか', 'img:u1', 'text:おわり']);
    });
    test('本文で使っていない画像は最後に並べる', () {
      final a = _a('本文だけ', ['u1', 'u2']);
      expect(_describe(a), ['text:本文だけ', 'img:u1', 'img:u2']);
    });
    test('無い番号や読めない画像の印は消す', () {
      final a = _a('A[画像3]B[画像1]C', [null, 'u2']);
      expect(_describe(a), ['text:A', 'text:B', 'text:C', 'img:u2']);
    });
  });
}
