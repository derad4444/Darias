import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'core/theme/app_colors.dart';
import 'data/services/ad_service.dart';
import 'data/services/analytics_service.dart';
import 'data/services/bgm_player.dart';
import 'data/services/notification_service.dart';
import 'firebase_options.dart';
import 'presentation/providers/auth_provider.dart';
import 'presentation/providers/notification_provider.dart';
import 'presentation/providers/theme_provider.dart';
import 'presentation/router/app_router.dart';
import 'presentation/widgets/force_update_gate.dart';
import 'dart:async' show unawaited;
import 'data/services/app_review_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // アプリ評価の判定に使う初回起動日を記録する（未記録なら今日）。
  // インストール直後のユーザーには評価を聞かないための基準。
  unawaited(AppReviewService().markFirstLaunch());

  // Firebase初期化
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // App Check初期化（不正なCloud Functions呼び出しを防止）
  await FirebaseAppCheck.instance.activate(
    providerApple: kDebugMode
        ? const AppleDebugProvider(debugToken: '41A8B019-00F7-4E17-9816-994CDAC7B61B')
        : const AppleAppAttestWithDeviceCheckFallbackProvider(),
    providerWeb: kDebugMode
        ? WebDebugProvider(
            debugToken: const String.fromEnvironment('WEB_APP_CHECK_DEBUG_TOKEN'),
          )
        : ReCaptchaV3Provider('6Lfsb9UsAAAAAIVWwRXMfZbzaILBvB8F7exqsYBT'),
  );

  // デバッグビルド（iOS）では activate() 直後にトークンを強制取得してキャッシュに乗せる。
  // シミュレーターでは起動直後の DeviceCheck バックグラウンド交換が進行中の場合があり、
  // forceRefresh=true でも既存 promise を再利用する（TODO#42）ため、失敗したらリトライする。
  if (kDebugMode && !kIsWeb) {
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        await FirebaseAppCheck.instance.getToken(true);
        debugPrint('🔐 App Check token pre-warmed (attempt ${attempt + 1})');
        break;
      } catch (e) {
        debugPrint('⚠️ App Check pre-warm attempt ${attempt + 1} failed: $e');
        if (attempt < 2) {
          await Future.delayed(const Duration(milliseconds: 200));
        }
      }
    }
  }

  // 利用状況の分析（Firebase Analytics）を明示的に有効化する。
  // 送信内容は AnalyticsService に集約しており、本文などの内容は一切送らない。
  await AnalyticsService.instance.initialize();

  // Web版ではログイン状態をローカルストレージに永続化
  if (kIsWeb) {
    await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
  }

  if (!kIsWeb) {
    // バックグラウンドメッセージハンドラを設定
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    // 広告SDK初期化
    await AdService().initialize();

    // 通知サービス初期化
    await NotificationService().initialize();
  }

  // Web ではブラウザのネイティブ context menu を無効化し
  // Flutter のローカライズ済みメニュー（日本語）を使用する
  if (kIsWeb) {
    BrowserContextMenu.disableContextMenu();
  }

  // 日本語ロケールの日付フォーマット初期化
  await initializeDateFormatting('ja');

  runApp(
    const ProviderScope(
      child: DariasApp(),
    ),
  );
}

class DariasApp extends ConsumerWidget {
  const DariasApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final colorSeed = ref.watch(colorSeedProvider);

    // ログイン状態変化時にFCMトークンをFirestoreへ同期
    ref.watch(fcmTokenSyncProvider);
    // ログイン状態変化時に lastLoginAt をFirestoreへ同期
    ref.watch(lastLoginAtSyncProvider);

    return GestureDetector(
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
        // Webの自動再生ポリシーでブロックされたBGMをユーザー操作後に再生
        BGMPlayer.shared.resumeIfPending();
      },
      child: MaterialApp.router(
      title: 'DARIAS',
      debugShowCheckedModeBanner: false,
      // 日本語ロケール設定
      locale: const Locale('ja', 'JP'),
      supportedLocales: const [Locale('ja', 'JP')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // iOS風の動作を有効化
      theme: _buildLightTheme(colorSeed),
      darkTheme: _buildDarkTheme(colorSeed),
      themeMode: themeMode,
      routerConfig: router,
      // 最低限必要なバージョンを下回る古い版では、閉じられないアップデート画面を重ねる
      builder: (context, child) => ForceUpdateGate(child: child ?? const SizedBox.shrink()),
      // iOS風のスクロール動作
      scrollBehavior: const CupertinoScrollBehavior(),
    ),
    );
  }

  /// iOS版と同じライトテーマを構築
  ThemeData _buildLightTheme(Color colorSeed) {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: colorSeed,
        brightness: Brightness.light,
        primary: colorSeed,
        secondary: AppColors.secondaryLavender,
      ),
      // iOS風のプラットフォーム設定
      platform: TargetPlatform.iOS,
      // タップ波紋を無効化（iOS風）
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      // 日本語フォント設定
      fontFamily: 'Hiragino Sans',
      // AppBar設定（iOS風の透明ナビゲーションバー）
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white.withValues(alpha: 0.8),
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: true,
        titleTextStyle: const TextStyle(
          fontFamily: 'Hiragino Sans',
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
      ),
      // BottomNavigationBar（タブバー）設定
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.white.withValues(alpha: 0.8),
        selectedItemColor: colorSeed,
        unselectedItemColor: AppColors.textLight,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        selectedLabelStyle: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w500,
        ),
        unselectedLabelStyle: const TextStyle(
          fontSize: 10,
        ),
      ),
      // スナックバー：黒い帯ではなく、白地にアクセントカラーの縁取りの角丸カードにする
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.white,
        elevation: 4,
        contentTextStyle: const TextStyle(
          fontFamily: 'Hiragino Sans',
          fontSize: 14,
          color: AppColors.textPrimary,
        ),
        actionTextColor: colorSeed,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colorSeed.withValues(alpha: 0.5), width: 1.5),
        ),
      ),
      // Card設定
      cardTheme: CardThemeData(
        color: AppColors.cardBackground,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        shadowColor: AppColors.cardShadow,
      ),
      // ElevatedButton設定（グラデーションボタン風）
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colorSeed,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      ),
      // OutlinedButton設定
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colorSeed,
          side: BorderSide(color: colorSeed),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      ),
      // TextButton設定
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colorSeed,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        ),
      ),
      // FloatingActionButton設定
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colorSeed,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      // TextField/InputDecoration設定
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.2),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.4)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorSeed),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      // ListTile設定
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      ),
      // Divider設定
      dividerTheme: DividerThemeData(
        color: Colors.grey.withValues(alpha: 0.2),
        thickness: 0.5,
      ),
      // ProgressIndicator設定
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colorSeed,
      ),
    );
  }

  /// ダークテーマを構築
  ThemeData _buildDarkTheme(Color colorSeed) {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      // スナックバー：ライトテーマと同じ角丸カード（暗い地にアクセントカラーの縁取り）
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF2A2A35),
        elevation: 4,
        contentTextStyle: const TextStyle(
          fontFamily: 'Hiragino Sans',
          fontSize: 14,
          color: Colors.white,
        ),
        actionTextColor: colorSeed,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colorSeed.withValues(alpha: 0.5), width: 1.5),
        ),
      ),
      colorScheme: ColorScheme.fromSeed(
        seedColor: colorSeed,
        brightness: Brightness.dark,
        primary: colorSeed,
        secondary: AppColors.secondaryLavender,
      ),
      platform: TargetPlatform.iOS,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      fontFamily: 'Hiragino Sans',
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.black.withValues(alpha: 0.8),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: true,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.black.withValues(alpha: 0.8),
        selectedItemColor: colorSeed,
        unselectedItemColor: Colors.grey,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: Colors.grey[900],
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }
}

/// iOS風のスクロール動作
class CupertinoScrollBehavior extends ScrollBehavior {
  const CupertinoScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics();
  }
}
