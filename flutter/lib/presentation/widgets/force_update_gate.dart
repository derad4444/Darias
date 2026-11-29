import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// 最低限必要なバージョンを下回る古い版で、アプリを使えなくしてアップデートを促す
///
/// Firestore `system/app_version` の `minVersion.ios` / `minVersion.android`（例 '3.15.0'）を、
/// 起動時とアプリに戻ってきたときに読む。下回っていたら、閉じられない画面を一番上に重ねる。
/// 値は運営者が Firebase Console で変える（アプリからは書けない。firestore.rules の system）。
/// 読めなかったとき（オフラインなど）は止めない（アップデート画面のせいで使えなくなる事故を避ける）。
/// 設計: shared/docs/functions/成長5段階_設計書.md「7-1」
class ForceUpdateGate extends StatefulWidget {
  final Widget child;

  const ForceUpdateGate({super.key, required this.child});

  @override
  State<ForceUpdateGate> createState() => _ForceUpdateGateState();
}

class _ForceUpdateGateState extends State<ForceUpdateGate> with WidgetsBindingObserver {
  static const _iosStoreUrl = 'https://apps.apple.com/jp/app/id6753144594';
  static const _androidStoreUrl = 'https://play.google.com/store/apps/details?id=com.darias.darias';

  bool _mustUpdate = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (kIsWeb) return;
    try {
      final doc = await FirebaseFirestore.instance.collection('system').doc('app_version').get();
      final minVersion = (doc.data()?['minVersion'] as Map?)?[Platform.isIOS ? 'ios' : 'android'];
      if (minVersion is! String || minVersion.isEmpty) return;
      final current = (await PackageInfo.fromPlatform()).version;
      final mustUpdate = isVersionLower(current, minVersion);
      if (mounted && mustUpdate != _mustUpdate) setState(() => _mustUpdate = mustUpdate);
    } catch (e) {
      debugPrint('⚠️ 最低バージョンの確認に失敗（そのまま使わせる）: $e');
    }
  }

  Future<void> _openStore() async {
    final url = Uri.parse(Platform.isIOS ? _iosStoreUrl : _androidStoreUrl);
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('⚠️ ストアを開けなかった: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_mustUpdate)
          Positioned.fill(
            // 戻る操作でも閉じられないようにする
            child: PopScope(
              canPop: false,
              child: Material(
                color: Colors.white,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Image.asset('assets/images/app_logo.png', width: 200, height: 140, fit: BoxFit.contain),
                        const SizedBox(height: 24),
                        const Text(
                          '新しいバージョンが出ています',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF333333)),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'このバージョンはご利用いただけなくなりました。\nストアからアップデートしてください。',
                          style: TextStyle(fontSize: 14, height: 1.6, color: Color(0xFF666666)),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 32),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _openStore,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                            ),
                            child: const Text('アップデートする', style: TextStyle(fontSize: 16)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// [current] が [minimum] より古いか（'3.14.3' と '3.15.0' のような「数字.数字.数字」を比べる）
bool isVersionLower(String current, String minimum) {
  List<int> parse(String v) =>
      v.split('+').first.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final a = parse(current);
  final b = parse(minimum);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x < y;
  }
  return false;
}
