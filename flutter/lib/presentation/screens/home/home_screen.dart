import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import '../../widgets/app_review_dialog.dart';
import '../../../data/services/app_review_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_links.dart';
import '../../../core/theme/app_colors.dart';
import '../../providers/auth_provider.dart';
import '../../providers/theme_provider.dart';
import '../../providers/chat_provider.dart';
import '../main/main_shell_screen.dart';
import '../../../data/services/ad_service.dart';
import '../../providers/ad_provider.dart';
import '../../providers/character_provider.dart';
import '../../providers/badge_provider.dart';
import '../../widgets/badge_sheet.dart';
import '../../../core/constants/badges.dart';
import '../../providers/announcement_provider.dart';
import '../../providers/diary_provider.dart';
import '../../providers/dream_provider.dart';
import '../../widgets/dream_select_sheet.dart';
import '../../widgets/ads/banner_ad_widget.dart';
import '../../../data/services/notification_service.dart';
import '../../../data/services/voice_service.dart';
import '../../providers/subscription_provider.dart';
import '../../widgets/character/element_effect_widget.dart';
import '../../providers/daily_mission_provider.dart';
import '../../widgets/daily_mission_sheet.dart';
import '../../../data/models/daily_mission_model.dart';
import 'chat_opener.dart';
import '../../../data/services/analytics_service.dart';
import '../announcement/announcement_screen.dart';
import '../history/unified_history_screen.dart';

/// iOS版HomeViewと同じデザインのホーム画面
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with WidgetsBindingObserver {
  final TextEditingController _chatController = TextEditingController();
  bool _isWaitingForReply = false;
  late String _displayedMessage;
  Timer? _loadingDotsTimer;
  int _loadingDotsCount = 1;
  // ダイアログ表示中フラグ（多重表示防止）
  bool _isShowingDialog = false;
  bool _isShowingEvolutionDialog = false;
  bool _isShowingFirstDreamDialog = false;
  bool _isShowingDreamProposalDialog = false;
  bool _isPlayingVoice = false;
  bool _isCharacterReply = false;
  bool _showMeetingBanner = false;
  bool _openerLoaded = false;
  // バッジの質問に答えられたときの知らせ（バッジのバーの上に少しの間だけ出す）
  BadgeTurnResult? _badgeNotice;
  Timer? _badgeNoticeTimer;
  /// 成長段階が上がったときの知らせ（上がった先の段階）
  int? _growthNotice;
  Timer? _growthNoticeTimer;
  // オープナーをロードした日付（日付をまたいだ再ロード判定用）
  String _openerLoadedDate = '';
  // 会話のきっかけテキスト（AIに文脈として渡す）
  String? _openerContext;
  // 通知タップの監視（dispose で外すため保持する）
  late final VoidCallback _notificationListener;


  /// 初期メッセージリスト
  static const List<String> _initialMessages = [
    // 機能案内
    '私の質問に答えてバッジを集めると、あなたの元素が決まるよ！',
    'キャラクター詳細画面でどんな性格か確認してみてね',
    'アプリの使い方がわからないことがあったら何でも話しかけてみて！できる限り答えるよ',
    '日記は毎日自動で書かれるよ。履歴ボタンから確認してみてね！',
    '自分会議では6人の私があなたの悩みを多角的に議論するよ。悩みがあったら試してみてね！',
    'アプリでわからないことや欲しい機能があれば設定画面の問い合わせから開発者に連絡してね！',
    '画面の背景の色は自由に変えられるから設定画面から好みの色に変えてね！',
    'BGMの大きさは設定画面で変えられるよ',
    // キャラクターの感情・雑談
    'あなたに興味があるからあなたの性格が写っちゃいそうだよ。もう1人の自分だと思って接してね！',
    '私の夢はあなたの夢にもなるのかな？',
    'あなたのこと、もっと知りたいな',
    '毎日ここに来てくれると嬉しいな',
    '悩みがあったらいつでも話しかけてね',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 暫定メッセージ（オープナーがロードされるまで表示）
    final hour = DateTime.now().hour;
    final useGreeting = Random().nextInt(3) == 0;
    if (useGreeting) {
      if (hour >= 5 && hour < 12) {
        _displayedMessage = 'おはよう！今日も一緒に頑張ろうね';
      } else if (hour >= 12 && hour < 18) {
        _displayedMessage = 'お昼ごはんちゃんと食べた？';
      } else {
        _displayedMessage = '今日もお疲れさま！ゆっくり休んでね';
      }
    } else {
      _displayedMessage = _initialMessages[Random().nextInt(_initialMessages.length)];
    }
    // 通知タップの遷移。アプリ起動中のタップはリスナーで、
    // 通知から起動した場合は下のポストフレームで拾う。
    _notificationListener = () => _handleTappedNotification();
    NotificationService.tappedNotificationType.addListener(_notificationListener);

    // スマートオープナーをポストフレームで非同期ロード
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _handleTappedNotification();
      await _loadChatOpener();
      await _checkAnnouncementPopup();
      await _checkAndShowDailyMission();
    });
  }

  bool _announcementPopupChecking = false;

  /// まだ見ていない「開いたときに表示」のお知らせがあれば、ポップアップで1件だけ出す
  ///
  /// 起動したときと、アプリに戻ってきたときに確かめる。ホームの上に別の画面やダイアログが
  /// 開いているときは出さない（次に開いたときに出す）。仕様: お知らせ機能仕様書.md
  Future<void> _checkAnnouncementPopup() async {
    if (_announcementPopupChecking || !mounted) return;
    _announcementPopupChecking = true;
    try {
      const wait = Duration(seconds: 5);
      final latest = await ref.read(latestAnnouncementsProvider.future).timeout(wait);
      final state = await ref.read(announcementUserStateProvider.future).timeout(wait);
      if (!mounted || state == null) return;
      final a = pickAnnouncementPopup(
        latest: latest,
        state: state,
        accountCreatedAt: ref.read(firebaseAuthProvider).currentUser?.metadata.creationTime,
        now: DateTime.now(),
      );
      if (a == null || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      await showAnnouncementPopup(context, ref, a);
    } catch (e) {
      debugPrint('⚠️ お知らせのポップアップの確認に失敗: $e');
    } finally {
      _announcementPopupChecking = false;
    }
  }

  /// 通知タップの遷移先へ移動する
  ///
  /// - `diary`（日記を書きました） → 履歴画面の日記タブ
  /// - `weekly`（今週のふりかえり） → ホーム画面（タブを戻すだけ）
  /// - `announcement`（運営からのお知らせ） → お知らせの一覧
  ///
  /// 遷移を NotificationService 側でやらないのは、アプリ終了状態から通知で
  /// 起動したときにまだ Navigator も Riverpod のスコープも無いため。
  Future<void> _handleTappedNotification() async {
    final type = NotificationService.tappedNotificationType.value;
    if (type == null || type.isEmpty || !mounted) return;
    // 同じ通知で二度遷移しないよう、先に消費する
    NotificationService.tappedNotificationType.value = null;

    // どの通知から来てもまずホームタブに戻す
    ref.read(selectedTabProvider.notifier).state = homeTabIndex;

    if (type == 'announcement') {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const AnnouncementListScreen()));
      return;
    }
    if (type != 'diary') return;

    final characterId = await _waitForCharacterId();
    if (!mounted || characterId.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UnifiedHistoryScreen(
          characterId: characterId,
          initialTab: 2,
        ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _checkAnnouncementPopup();
    final now = DateTime.now();
    final today = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    // 日付が変わっていたらオープナーを再ロード
    if (_openerLoadedDate != today) {
      _openerLoaded = false;
      _loadChatOpener();
    }
  }

  Future<void> _loadChatOpener() async {
    if (!mounted || _openerLoaded) return;
    _openerLoaded = true;
    final now = DateTime.now();
    _openerLoadedDate = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final userId = ref.read(currentUserIdProvider) ?? '';
    // 記憶から作られたオープナーを読むために characterId が要る
    final characterId = await _waitForCharacterId();
    if (!mounted) return;
    final opener = await computeChatOpener(
      userId: userId,
      characterId: characterId,
      fetchBadgeQuestion: () =>
          ref.read(badgeServiceProvider).startQuestion(source: 'opener'),
    );
    if (mounted) {
      setState(() {
        _displayedMessage = opener.text;
        _isCharacterReply = true;
        _openerContext = opener.text;
      });
      await _saveOpenerIfNeeded(opener.text);
    }
  }

  Future<void> _checkAndShowDailyMission() async {
    if (!mounted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final today = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final lastShown = prefs.getString('daily_mission_last_shown') ?? '';
      if (lastShown == today) return;
      await prefs.setString('daily_mission_last_shown', today);

      // ログイン達成
      await ref.read(dailyMissionProvider.notifier).markLogin();

      if (mounted) {
        showDailyMissionSheet(context);
      }
    } catch (e) {
      debugPrint('⚠️ _checkAndShowDailyMission error: $e');
    }
  }

  /// userDocProvider のロードを最大3秒待って characterId を返す
  ///
  /// 起動直後は userDoc がまだ届いていないことがある。取れなければ空文字を返し、
  /// 呼び出し側はその処理を諦める（次の起動でやり直す）。
  Future<String> _waitForCharacterId() async {
    String characterId = ref.read(userDocProvider).valueOrNull?.characterId ?? '';
    if (characterId.isNotEmpty) return characterId;
    for (int i = 0; i < 6 && mounted; i++) {
      await Future.delayed(const Duration(milliseconds: 500));
      characterId = ref.read(userDocProvider).valueOrNull?.characterId ?? '';
      if (characterId.isNotEmpty) break;
    }
    return characterId;
  }

  Future<void> _saveOpenerIfNeeded(String openerText) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final today = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final savedDate = prefs.getString('chat_opener_saved_date') ?? '';
      if (savedDate == today) return;

      final characterId = await _waitForCharacterId();
      if (characterId.isEmpty) return;

      await ref.read(chatControllerProvider.notifier).saveOpener(
        characterId: characterId,
        openerText: openerText,
      );
      await prefs.setString('chat_opener_saved_date', today);
    } catch (e) {
      debugPrint('⚠️ _saveOpenerIfNeeded error: $e');
    }
  }

  @override
  void dispose() {
    _loadingDotsTimer?.cancel();
    _badgeNoticeTimer?.cancel();
    _growthNoticeTimer?.cancel();
    NotificationService.tappedNotificationType
        .removeListener(_notificationListener);
    WidgetsBinding.instance.removeObserver(this);
    _chatController.dispose();
    super.dispose();
  }

  void _startLoadingDots() {
    _loadingDotsTimer?.cancel();
    _loadingDotsCount = 1;
    _loadingDotsTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      setState(() {
        _loadingDotsCount = (_loadingDotsCount % 3) + 1;
        _displayedMessage = '・' * _loadingDotsCount;
      });
    });
  }

  void _stopLoadingDots() {
    _loadingDotsTimer?.cancel();
    _loadingDotsTimer = null;
  }

/// 会議後フォローアップ: 結論をAIに送信してレスポンスを表示
  void _triggerMeetingFollowup(String conclusion) async {
    if (!mounted) return;
    setState(() {
      _displayedMessage = '・';
      _isCharacterReply = false;
      _isWaitingForReply = true;
    });
    _startLoadingDots();

    try {
      final characterId = ref.read(userDocProvider).valueOrNull?.characterId ?? '';
      debugPrint('🔄 _triggerMeetingFollowup: characterId=$characterId, conclusion=${conclusion.length}chars');
      final growthLevel = ref.read(growthLevelProvider).valueOrNull ?? 0;
      final result = await ref.read(chatControllerProvider.notifier).sendMessage(
        characterId: characterId,
        message: '【自分会議の結論】$conclusion',
        phase: _calcPhase(growthLevel, ref.read(sessionChatCountProvider)),
      );
      // 返答が20文字未満でも例外にならないよう長さを見てから切る
      final reply = result?.reply ?? '';
      debugPrint('✅ _triggerMeetingFollowup: reply=${reply.substring(0, reply.length < 20 ? reply.length : 20)}');
      _stopLoadingDots();
      if (mounted) {
        setState(() {
          _displayedMessage = result?.reply ?? '会議お疲れ様！続きがあれば話しかけてね';
          _isWaitingForReply = false;
          _isCharacterReply = true;
        });
        if (result != null) saveLastQuestion(result.reply, ref.read(currentUserIdProvider) ?? '');
      }
    } catch (e, st) {
      debugPrint('❌ _triggerMeetingFollowup error: $e\n$st');
      if (mounted) {
        setState(() {
          _displayedMessage = '会議お疲れ様！続きがあれば話しかけてね';
          _isWaitingForReply = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // デイリーミッション: 画面遷移要求を監視
    ref.listen<DailyMissionNavigation>(dailyMissionNavigationProvider, (prev, next) {
      if (next == DailyMissionNavigation.goToYesterdaySheet) {
        // 「日記を確認する」→ 履歴画面の日記タブ（index 2）を開く。
        ref.read(dailyMissionNavigationProvider.notifier).state = DailyMissionNavigation.none;
        final characterId = ref.read(userDocProvider).valueOrNull?.characterId ?? '';
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UnifiedHistoryScreen(
              characterId: characterId,
              initialTab: 2,
            ),
          ),
        );
      }
    });

    // キャラクター詳細などでバッジが選ばれたら、ここで質問を出す
    ref.listen<String?>(requestedBadgeKeyProvider, (prev, next) {
      if (next == null) return;
      ref.read(requestedBadgeKeyProvider.notifier).state = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _askBadgeQuestion(next));
    });

    // 会議後フォローアップの監視
    ref.listen<String?>(meetingFollowupConclusionProvider, (prev, next) {
      if (next != null) {
        ref.read(meetingFollowupConclusionProvider.notifier).state = null;
        _triggerMeetingFollowup(next);
      }
    });

    // 成長段階が上がったら知らせる（起動直後の読み込みでは出さない）
    ref.listen<AsyncValue<int>>(growthLevelProvider, (prev, next) {
      final before = prev?.valueOrNull;
      final after = next.valueOrNull;
      if (before == null || after == null || after <= before || !mounted) return;
      _growthNoticeTimer?.cancel();
      setState(() => _growthNotice = after);
      _growthNoticeTimer = Timer(const Duration(milliseconds: 3500), () {
        if (mounted) setState(() => _growthNotice = null);
      });
    });

    // 性格タイプ変化の監視
    ref.listen<AsyncValue<TypeChangeData?>>(pendingTypeChangeProvider, (prev, next) {
      final data = next.valueOrNull;
      if (data != null && !_isShowingEvolutionDialog) {
        _isShowingEvolutionDialog = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _showEvolutionDialog(data));
      }
    });

    // 初回の夢選択の監視（初回は性格確定の通知が無く、夢を選ぶ機会がなかった）
    ref.listen<AsyncValue<bool>>(pendingFirstDreamSelectionProvider, (prev, next) {
      if (next.valueOrNull == true && !_isShowingFirstDreamDialog) {
        _isShowingFirstDreamDialog = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _showFirstDreamDialog());
      }
    });

    // 夢の新しい候補ができたときの監視
    //
    // 進化ダイアログの中にも提案があるが、そちらはタイプ名が変わったときしか
    // 開かない。タイプ名が変わらないまま性格キーだけ動いた場合は表示経路が
    // 無くなるため、pendingDreamProposal を直接見て単独のダイアログを出す。
    ref.listen<AsyncValue<DreamState?>>(dreamProvider, (prev, next) {
      final dream = next.valueOrNull;
      if (dream == null || !dream.pendingProposal || !dream.hasOptions) return;
      // 初回選択・進化ダイアログが出ているときは、そちらに任せて重ねない
      if (_isShowingDreamProposalDialog ||
          _isShowingFirstDreamDialog ||
          _isShowingEvolutionDialog) {
        return;
      }
      _isShowingDreamProposalDialog = true;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _showDreamProposalDialog(dream));
    });

    final backgroundGradient = ref.watch(backgroundGradientProvider);
    final accentColor = ref.watch(accentColorProvider);
    final userAsync = ref.watch(userDocProvider);
    final characterId = userAsync.valueOrNull?.characterId ?? '';
    final characterDetailsAsync = ref.watch(characterDetailsProvider);
    final shouldShowBannerAd = ref.watch(shouldShowBannerAdProvider);
    final isPremium = ref.watch(effectiveIsPremiumProvider);
    final growthLevel = ref.watch(growthLevelProvider).valueOrNull ?? 0;
    // 未読の日記の件数を履歴ボタンの右上にバッジ表示する
    final unreadDiaryCount = ref.watch(unreadDiaryCountProvider).valueOrNull ?? 0;
    // 未読のお知らせの件数をお知らせボタンにバッジ表示する
    final unreadAnnouncementCount = ref.watch(unreadAnnouncementCountProvider);
    final size = MediaQuery.of(context).size;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Container(
        decoration: BoxDecoration(gradient: backgroundGradient),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final availH = constraints.maxHeight;
              final availW = constraints.maxWidth;
              final charW = availW * 1.3;
              final charH = availH * 0.8;
              // iOS版に合わせてキャラクター中心をY=60%に配置
              final charTop = availH * 0.6 - charH / 2;

              return Stack(
            clipBehavior: Clip.none,
            children: [
              // キャラクター画像（背景レイヤー、iOSと同じ位置・サイズ）
              Positioned(
                left: -(charW - availW) / 2,
                top: charTop,
                child: characterDetailsAsync.when(
                  data: (details) {
                    if (details == null) {
                      return SizedBox(
                        width: charW,
                        height: charH,
                        child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                      );
                    }
                    return _CharacterDisplay(
                      key: ValueKey('$growthLevel-${details.element}-${details.gender}'),
                      width: charW,
                      height: charH,
                      growthLevel: growthLevel,
                      element: details.element,
                      gender: details.gender,
                    );
                  },
                  loading: () => SizedBox(width: charW, height: charH,
                    child: const Center(child: CircularProgressIndicator(strokeWidth: 2))),
                  error: (err, stack) => _CharacterDisplay(
                    width: charW,
                    height: charH,
                    growthLevel: 0,
                    gender: userAsync.valueOrNull?.characterGender,
                  ),
                ),
              ),

              // 下部UI（操作エリア）
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 自分会議提案バナー
                    AnimatedSize(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOut,
                      child: _showMeetingBanner
                          ? _MeetingSuggestionBanner(
                              accentColor: accentColor,
                              onOpen: () {
                                setState(() => _showMeetingBanner = false);
                                ref.read(selectedTabProvider.notifier).state =
                                    meetingTabIndex;
                              },
                              onDismiss: () => setState(() => _showMeetingBanner = false),
                            )
                          : const SizedBox.shrink(),
                    ),

                    // アクションボタン行
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          // 運営からのお知らせ（メールのマーク。バッジのバーの上・左端。未読の件数を赤丸で出す）
                          _AnnouncementButton(
                            unreadCount: unreadAnnouncementCount,
                            accentColor: accentColor,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const AnnouncementListScreen()),
                            ),
                          ),
                          const Spacer(),
                          // デイリーミッションボタン
                          ref.watch(dailyMissionProvider).maybeWhen(
                            data: (mission) => GestureDetector(
                              onTap: () => showDailyMissionSheet(context),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: mission.allCompleted
                                      ? Colors.amber
                                      : Colors.amber.shade400,
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.amber.withValues(alpha: 0.4),
                                      blurRadius: 6,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.star_rounded, size: 16, color: Colors.white),
                                    const SizedBox(width: 4),
                                    Text(
                                      '${mission.completedCount}/${DailyMission.total}',
                                      style: const TextStyle(
                                        fontSize: 14,
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            orElse: () => const SizedBox.shrink(),
                          ),
                          const SizedBox(width: 8),
                          // 履歴ボタン（未読の日記の件数をバッジ表示）
                          _ActionButton(
                            icon: Icons.history,
                            label: '履歴',
                            accentColor: accentColor,
                            isOutlined: true,
                            badgeCount: unreadDiaryCount,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    UnifiedHistoryScreen(characterId: characterId),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 6),

                    // 成長段階が上がったときの知らせ
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 400),
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(
                          scale: CurvedAnimation(parent: anim, curve: Curves.elasticOut),
                          child: child,
                        ),
                      ),
                      child: _growthNotice == null
                          ? const SizedBox.shrink()
                          : Padding(
                              key: ValueKey('growth$_growthNotice'),
                              padding: const EdgeInsets.only(bottom: 6),
                              child: _GrowthNotice(level: _growthNotice!),
                            ),
                    ),

                    // バッジの質問に答えられたときの知らせ
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(scale: anim, child: child),
                      ),
                      child: _badgeNotice == null
                          ? const SizedBox.shrink()
                          : Padding(
                              key: ValueKey(_badgeNotice),
                              padding: const EdgeInsets.only(bottom: 6),
                              child: _BadgeEarnedNotice(
                                result: _badgeNotice!,
                                accentColor: accentColor,
                              ),
                            ),
                    ),

                    // バッジの集まり具合（タップでバッジ一覧）。1行にまとめてチャット欄と見分けやすくする
                    BadgeProgressCard(
                      accentColor: accentColor,
                      onTap: _openBadgeSheet,
                      compact: true,
                    ),

                    const SizedBox(height: 12),

                    // チャット入力
                    _ChatInputArea(
                      controller: _chatController,
                      isWaitingForReply: _isWaitingForReply,
                      accentColor: accentColor,
                      onSend: _sendMessage,
                    ),

                    // バナー広告（無料ユーザーのみ）
                    if (shouldShowBannerAd) ...[
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: BannerAdContainer(adUnitId: AdConfig.homeScreenBannerAdUnitId),
                      ),
                    ],

                    const SizedBox(height: 12),
                  ],
                ),
              ),

              // 吹き出し（キャラクター画像の前面に表示）
              // キャラクターの頭の上に置き、しっぽで頭を指す。新しいメッセージは1文字ずつ出す
              if (_displayedMessage.isNotEmpty)
                Positioned(
                  left: 16,
                  right: 16,
                  top: size.height * 0.1,
                  child: Dismissible(
                    key: ValueKey(_displayedMessage),
                    direction: DismissDirection.up,
                    onDismissed: (_) => setState(() => _displayedMessage = ''),
                    child: _SpeechBubble(
                      message: _displayedMessage,
                      maxWidth: size.width * 0.86,
                      accentColor: accentColor,
                      animate: _isCharacterReply,
                      trailing: _isCharacterReply
                          ? GestureDetector(
                              onTap: _isPlayingVoice ? null : () {
                                if (isPremium) {
                                  _playVoice();
                                } else {
                                  context.push('/premium?source=voice');
                                }
                              },
                              child: _isPlayingVoice
                                  ? SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: accentColor,
                                      ),
                                    )
                                  : Icon(
                                      Icons.volume_up_rounded,
                                      size: 20,
                                      color: accentColor.withValues(alpha: 0.8),
                                    ),
                            )
                          : null,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
        ),
      ),
    );
  }

  /// バッジ一覧を開き、選んだバッジの質問に話題を変える
  Future<void> _openBadgeSheet() async {
    if (_isWaitingForReply) return;
    final accentColor = ref.read(accentColorProvider);
    final badgeKey = await showBadgeSheet(context, accentColor: accentColor);
    if (badgeKey == null || !mounted) return;
    await _askBadgeQuestion(badgeKey);
  }

  /// 選ばれたバッジの質問に、確認してから話題を変える
  Future<void> _askBadgeQuestion(String badgeKey) async {
    if (_isWaitingForReply || !mounted) return;
    final badge = TierBadge.fromKey(badgeKey);
    if (badge == null) return;

    final state = ref.read(badgeStateProvider).valueOrNull ?? const BadgeState();
    final isRetake = state.isTierBadgeEarned(badge);
    final ok = await confirmBadgeTopicChange(context, badge, isRetake: isRetake);
    if (!ok || !mounted) return;

    setState(() {
      _isWaitingForReply = true;
      _displayedMessage = '・';
      _isCharacterReply = false;
    });
    _startLoadingDots();
    final question = await ref
        .read(badgeServiceProvider)
        .startQuestion(
          source: 'badge',
          badgeKey: badge.roundKey,
          // 取れたバッジは、その段階の1問だけを答え直す
          slotKey: isRetake ? state.retakeSlotOf(badge) : null,
        );
    _stopLoadingDots();
    if (!mounted) return;
    setState(() {
      _isWaitingForReply = false;
      _isCharacterReply = true;
      _displayedMessage = question?.displayText ?? 'ごめん、質問をうまく用意できなかった。もう一度試してみて？';
      if (question != null) _openerContext = question.displayText;
    });
    if (question == null) return;
    final characterId = await _waitForCharacterId();
    if (characterId.isEmpty) return;
    try {
      await ref.read(chatControllerProvider.notifier).saveOpener(
            characterId: characterId,
            openerText: question.displayText,
          );
    } catch (e) {
      debugPrint('⚠️ バッジ質問の保存に失敗: $e');
    }
  }

  /// バッジの質問に答えられたことを小さく知らせる
  ///
  /// スナックバーはタブバーの裏に隠れて見えないため、バッジのバーの上に重ねて出す。
  void _showBadgeEarned(BadgeTurnResult badge) {
    if (kBadges[badge.earnedBadgeKey] == null || !mounted) return;
    _badgeNoticeTimer?.cancel();
    setState(() => _badgeNotice = badge);
    _badgeNoticeTimer = Timer(const Duration(milliseconds: 2800), () {
      if (mounted) setState(() => _badgeNotice = null);
    });
  }

  Future<void> _playVoice() async {
    if (_isPlayingVoice || _displayedMessage.isEmpty) return;
    final gender = ref.read(characterDetailsProvider).valueOrNull?.gender ?? '女性';
    setState(() => _isPlayingVoice = true);
    await VoiceService.shared.generateAndPlay(
      text: _displayedMessage,
      gender: gender,
      onError: (_) {
        if (mounted) setState(() => _isPlayingVoice = false);
      },
    );
    if (mounted) setState(() => _isPlayingVoice = false);
  }

  void _showWebPremiumDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('プレミアム機能'),
        content: const Text('チャット機能はアプリ版またはプレミアムプランでご利用いただけます。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('閉じる'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.push('/premium?source=web_chat_limit');
            },
            child: const Text('プレミアムへ'),
          ),
        ],
      ),
    );
  }

  void _sendMessage() async {
    final message = _chatController.text.trim();
    if (message.isEmpty || _isWaitingForReply) return;

    if (kIsWeb && !ref.read(effectiveIsPremiumProvider)) {
      _showWebPremiumDialog();
      return;
    }

    if (message.contains('性格診断') || message.contains('性格解析')) {
      setState(() {
        _displayedMessage = '性格は、私の質問に答えてバッジを集めると分かるよ！下のバッジをタップすると、好きなバッジの質問から答えられるよ。';
        _isCharacterReply = true;
        _chatController.clear();
      });
      return;
    }

    ref.read(sessionChatCountProvider.notifier).state += 1;
    final growthLevel = ref.read(growthLevelProvider).valueOrNull ?? 0;
    final phase = _calcPhase(growthLevel, ref.read(sessionChatCountProvider));
    final badgeAnswered =
        ref.read(badgeStateProvider).valueOrNull?.answeredSlots.length ?? 0;

    setState(() {
      _isWaitingForReply = true;
      _showMeetingBanner = false;
      _chatController.clear();
      _displayedMessage = '・';
      _isCharacterReply = false;
    });
    _startLoadingDots();

    try {
      final characterId = ref.read(userDocProvider).valueOrNull?.characterId ?? '';
      final result = await ref.read(chatControllerProvider.notifier).sendMessage(
        characterId: characterId,
        message: message,
        phase: phase,
        openerContext: _openerContext,
      );
      if (mounted) {
        _stopLoadingDots();
        final badge = result?.badge;
        final nextQuestion = badge?.nextQuestion;
        setState(() {
          final reply = result?.reply ?? '';
          final shown = reply.isNotEmpty ? reply : 'お返事がありませんでした';
          // 話が落ち着いたら、締めの返答に続けて次のバッジ質問を出す
          _displayedMessage =
              nextQuestion == null ? shown : '$shown\n\n${nextQuestion.displayText}';
          if (nextQuestion != null) _openerContext = nextQuestion.displayText;
          _isWaitingForReply = false;
          _isCharacterReply = true;
          final isMeetingUnlocked = (ref.read(growthLevelProvider).valueOrNull ?? 0) >= kUnlockLevel;
          _showMeetingBanner = (result?.meetingSuggested ?? false) && isMeetingUnlocked;
        });
        if (badge?.earnedBadgeKey != null) _showBadgeEarned(badge!);
        // バッジの質問に答えている間の深掘りの問いは、次回の「前回の問い」にしない
        if (result != null && badge == null) {
          saveLastQuestion(result.reply, ref.read(currentUserIdProvider) ?? '');
        }
        // チャットミッション進捗を更新
        if (result != null) {
          await ref.read(dailyMissionProvider.notifier).incrementChat();
          // 送信の成立を計測する（本文は送らず、送信時点の進捗区分のみ）。
          // 自分会議の結論を自動送信する _triggerMeetingFollowup では送らない
          // （ユーザーの発話ではないため）。
          await AnalyticsService.instance
              .logChatMessageSent(badgeAnswered: badgeAnswered, phase: phase);
        }
      }
      // チャット消費 & リワード広告チェック（5回ごと、非プレミアムのみ）
      await ref.read(adControllerProvider.notifier).consumeChat();
      if (mounted && ref.read(shouldShowVideoAdProvider) && !_isShowingDialog) {
        _showRewardedAdDialog();
      }
    } catch (e) {
      _stopLoadingDots();
      if (mounted) {
        setState(() {
          _displayedMessage = 'エラーが発生しました。もう一度試してください。';
          _isWaitingForReply = false;
        });
      }
    }
  }

  /// リワード広告ダイアログを表示（5チャットごと）
  void _showRewardedAdDialog() {
    _isShowingDialog = true;
    final accentColor = ref.read(accentColorProvider);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('📺 動画を見て続けよう', textAlign: TextAlign.center),
        content: const Text(
          '動画広告を視聴すると、チャットが続けられます。',
          textAlign: TextAlign.center,
        ),
        actions: [
          ElevatedButton.icon(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              final success = await ref.read(adControllerProvider.notifier).showRewardedAd();
              if (success && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('🎁 ありがとう！チャットを続けられます')),
                );
              }
            },
            icon: const Icon(Icons.play_circle, color: Colors.white),
            label: const Text('動画を見る', style: TextStyle(color: Colors.white)),
            style: ElevatedButton.styleFrom(backgroundColor: accentColor),
          ),
        ],
      ),
    ).whenComplete(() => _isShowingDialog = false);
  }

  /// 成長段階とセッション内ターン数からフェーズを算出
  /// 幼少期になる前（元素なし・仮の元素）: Phase 1固定（仮の元素は変わりやすいので性格を言い当てない）
  /// 幼少期から: turn1=P1, turn2-4=P2, turn5+=P3
  int _calcPhase(int growthLevel, int sessionTurn) {
    if (growthLevel < kUnlockLevel) return 1;
    if (sessionTurn <= 1) return 1;
    if (sessionTurn <= 4) return 2;
    return 3;
  }


  Future<void> _showEvolutionDialog(TypeChangeData data) async {
    final growthLevel = ref.read(growthLevelProvider).valueOrNull ?? 1;
    final details = ref.read(characterDetailsProvider).valueOrNull;
    final gender = details?.gender;
    final userId = ref.read(currentUserIdProvider);

    await showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      pageBuilder: (ctx, anim, secAnim) => _TypeEvolutionDialog(
        newElement: data.newElement,
        newTypeName: data.newTypeName,
        growthLevel: growthLevel,
        gender: gender,
        onConfirm: () async {
          if (userId != null) {
            try {
              await ref.read(firestoreProvider)
                  .collection('users').doc(userId)
                  .collection('personalityMeta').doc('current')
                  .update({'pendingTypeChangeNotification': false});
            } catch (_) {}
          }
        },
      ),
    );

    // 性格タイプの進化は「使い続けた結果、自分が変わった」と最も実感する瞬間。
    // 元々レアなので追加条件は付けず、共通条件だけで聞く。
    if (mounted) {
      final svc = AppReviewService();
      if (await svc.shouldAsk()) {
        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted) {
          await showAppReviewDialog(
            context,
            emoji: '✨',
            headline: 'あなたの変化が見えました',
            achievement: '「${data.newTypeName}」へと性格タイプが変わりました。\n続けてきたからこその変化です。',
            service: svc,
          );
        }
      }
    }
    if (mounted) setState(() => _isShowingEvolutionDialog = false);
  }

  /// 初回に性格が確定して夢の候補ができたときのダイアログ
  ///
  /// 性格タイプ変化の進化ダイアログは初回には出ない（`axisCalculator` の通知条件が
  /// `prevElement !== undefined` のため）ので、初回はこちらで知らせる。
  /// 夢の新しい候補ができたことを知らせるダイアログ
  ///
  /// 今の夢は自動で差し替えない。ユーザーが「候補を見る」を選んだときだけ
  /// 選択シートを開く。「このまま」を選んだ場合はフラグだけ下ろす。
  Future<void> _showDreamProposalDialog(DreamState dream) async {
    if (!mounted) return;

    // 選択シートで「戻る」を押した場合はこのダイアログに戻し、
    // 「このまま」を選び直せるようにする（選ばずに閉じると行き場がなくなるため）
    while (mounted) {
      final decided = await _askDreamProposal(dream);
      if (decided) break;
    }

    if (mounted) setState(() => _isShowingDreamProposalDialog = false);
    return;
  }

  /// 夢の提案ダイアログを1回表示する
  ///
  /// 戻り値が false のときは「候補を見たが選ばずに戻った」状態で、
  /// 呼び出し側がもう一度このダイアログを出す。
  Future<bool> _askDreamProposal(DreamState dream) async {
    final dreamService = ref.read(dreamServiceProvider);

    final wantsToChange = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('✨ 新しい夢の候補', textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '性格の変化に合わせて、夢の候補を考え直しました。',
              textAlign: TextAlign.center,
            ),
            if (!dream.isUnset) ...[
              const SizedBox(height: 12),
              Text(
                '今の夢\n「${dream.dream}」',
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'そのままでも、選び直しても大丈夫です。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('このまま'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('候補を見る'),
          ),
        ],
      ),
    );

    if (!mounted) return true;

    if (wantsToChange != true) {
      // 「このまま」またはダイアログを閉じた場合は今の夢を維持して終了
      await dreamService.dismissProposal();
      return true;
    }

    final selected = await DreamSelectSheet.show(
      context,
      options: dream.dreamOptions,
      currentDream: dream.dream,
      title: dream.isUnset ? '夢を選ぶ' : '夢を変更する',
      subtitle: '性格に合わせて考えた候補です。自分の言葉で入力もできます。',
    );

    // 夢を選んだ場合は selectDream 側でフラグが下りている
    if (selected != null) return true;

    // 「戻る」または閉じた場合は、このままを選べるダイアログへ戻す
    return false;
  }

  Future<void> _showFirstDreamDialog() async {
    // 候補がまだ書き込まれていないことがあるため、ここで一度読み直す
    final dream = await ref.read(dreamProvider.future);
    final details = ref.read(characterDetailsProvider).valueOrNull;

    if (!mounted) return;
    if (dream == null || !dream.hasOptions) {
      setState(() => _isShowingFirstDreamDialog = false);
      return;
    }

    final typeName = details?.typeName;
    final dreamService = ref.read(dreamServiceProvider);

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('✨ 性格が決まりました', textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (typeName != null && typeName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  typeName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            const Text(
              'あなたに合いそうな夢を考えました。\nこの中から選ぶか、自分の言葉で入力できます。',
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await dreamService.deferSelection(dream.dreamOptions);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('あとで選ぶ'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('夢を選ぶ'),
          ),
        ],
      ),
    ).then((_) async {
      if (!mounted) return;
      // 「あとで選ぶ」でフラグが下りていれば選択シートは出さない
      final latest = ref.read(dreamProvider).valueOrNull;
      if (latest != null && latest.isUnset) {
        await DreamSelectSheet.show(
          context,
          options: dream.dreamOptions,
          currentDream: '',
          title: '夢を選ぶ',
          subtitle: '性格に合わせて考えた候補です。自分の言葉で入力もできます。',
        );
      }
    });

    if (mounted) setState(() => _isShowingFirstDreamDialog = false);
  }
}

/// キャラクター成長段階表示
class _CharacterDisplay extends StatelessWidget {
  final double width;
  final double height;
  final int growthLevel;
  final String? element;
  final String? gender;

  const _CharacterDisplay({
    super.key,
    required this.width,
    required this.height,
    required this.growthLevel,
    this.element,
    this.gender,
  });

  @override
  Widget build(BuildContext context) {
    final assetPath = characterGrowthAssetPath(
      growthLevel: growthLevel,
      element: element,
      gender: gender,
    );
    final elementType = growthLevel >= kProvisionalLevel ? elementTypeFromString(element) : null;

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (elementType != null)
            Positioned.fill(
              child: ElementEffectWidget(
                element: elementType,
                pattern: elementType.defaultPattern,
              ),
            ),
          Image.asset(
            assetPath,
            width: width * 1.5,
            height: height * 1.5,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Icon(
              Icons.person_outline,
              size: width * 0.3,
              color: AppColors.textLight.withValues(alpha: 0.5),
            ),
          ),
        ],
      ),
    );
  }
}

/// 吹き出し
///
/// 目に入りやすいよう、アクセントカラーの縁取り・影・キャラクターを指すしっぽを付ける。
/// [animate] が true のとき、新しいメッセージを1文字ずつ表示する（返答が来たことに気づきやすくするため）。
class _SpeechBubble extends StatefulWidget {
  final String message;
  final double maxWidth;
  final Color accentColor;
  final bool animate;

  /// 吹き出しの右下に置くもの（音声再生ボタン）
  final Widget? trailing;

  const _SpeechBubble({
    required this.message,
    required this.maxWidth,
    required this.accentColor,
    this.animate = false,
    this.trailing,
  });

  @override
  State<_SpeechBubble> createState() => _SpeechBubbleState();
}

class _SpeechBubbleState extends State<_SpeechBubble> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
    _start();
  }

  @override
  void didUpdateWidget(_SpeechBubble old) {
    super.didUpdateWidget(old);
    if (old.message != widget.message) _start();
  }

  void _start() {
    if (!widget.animate) {
      _controller.value = 1;
      return;
    }
    // 1文字30ms、長い文でも1.8秒で出し切る
    final ms = (widget.message.length * 30).clamp(300, 1800);
    _controller
      ..duration = Duration(milliseconds: ms)
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const textStyle = TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w500,
      color: AppColors.textPrimary,
      height: 1.5,
    );
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            constraints: BoxConstraints(maxWidth: widget.maxWidth),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: widget.accentColor.withValues(alpha: 0.7), width: 2),
              boxShadow: [
                BoxShadow(
                  color: widget.accentColor.withValues(alpha: 0.25),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final done = _controller.value >= 1;
                    if (done) {
                      return SelectableText(widget.message, style: textStyle, textAlign: TextAlign.center);
                    }
                    final count = (widget.message.length * _controller.value).ceil();
                    // 表示し終えたときの大きさを先に確保し、文字が増えても吹き出しが揺れないようにする
                    return Stack(
                      children: [
                        Opacity(
                          opacity: 0,
                          child: Text(widget.message, style: textStyle, textAlign: TextAlign.center),
                        ),
                        Positioned.fill(
                          child: Text(
                            widget.message.substring(0, count),
                            style: textStyle,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                if (widget.trailing != null)
                  Align(alignment: Alignment.centerRight, child: widget.trailing!),
              ],
            ),
          ),
          // キャラクターを指すしっぽ
          CustomPaint(
            size: const Size(26, 14),
            painter: _BubbleTailPainter(
              fill: Colors.white,
              border: widget.accentColor.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

/// 吹き出しの下に付けるしっぽ（下向きの三角）
class _BubbleTailPainter extends CustomPainter {
  final Color fill;
  final Color border;

  _BubbleTailPainter({required this.fill, required this.border});

  @override
  void paint(Canvas canvas, Size size) {
    // 吹き出しの縁（2px）と重ねて、縁が途切れて見えないようにする
    final path = Path()
      ..moveTo(0, -2)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, -2);
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    // 吹き出しとの境目の縁を白で消す
    canvas.drawLine(
      const Offset(2, -2),
      Offset(size.width - 2, -2),
      Paint()
        ..color = fill
        ..strokeWidth = 4,
    );
  }

  @override
  bool shouldRepaint(_BubbleTailPainter old) => old.fill != fill || old.border != border;
}

/// バッジの質問に答えられたことを知らせる小さなピル
class _BadgeEarnedNotice extends StatelessWidget {
  final BadgeTurnResult result;
  final Color accentColor;

  const _BadgeEarnedNotice({required this.result, required this.accentColor});

  @override
  Widget build(BuildContext context) {
    final def = kBadges[result.earnedBadgeKey]!;
    // 取れた段階（その軸に答えた数）。古いサーバーは返さないので弾と枠の数から出す
    final tier = (result.earnedTier ?? (def.round - 1) * 2 + result.earnedProgress).clamp(1, kBadgeTiers);
    final badge = TierBadge(def.axis, tier);
    final String text = result.earnedIsRetake
        ? '${badge.name}バッジを答え直しました'
        : '${badge.label}をゲット！';
    final color = badge.color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 10)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(def.icon, color: Colors.white, size: 18),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

/// 成長段階が上がったときの知らせ
class _GrowthNotice extends StatelessWidget {
  final int level;

  const _GrowthNotice({required this.level});

  String get _text {
    switch (level) {
      case 1:
        return '仮の元素が決まった！';
      case 2:
        return '幼少期に成長！元素がはっきりしたよ';
      case 3:
        return '少年期に成長！';
      default:
        return '大人に成長！';
    }
  }

  @override
  Widget build(BuildContext context) {
    const color = Color(0xFFFFB300);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFFFC107), Color(0xFFFF8F00)]),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 14)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.auto_awesome, color: Colors.white, size: 18),
          const SizedBox(width: 6),
          Text(_text, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

/// アクションボタン（自分会議・履歴）
class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color accentColor;
  final bool isOutlined;

  /// 0より大きいとき、ボタン右上にアプリアイコン風の件数バッジを出す
  final int badgeCount;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.accentColor,
    this.isOutlined = false,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        // バッジをボタンの枠外にはみ出させる
        clipBehavior: Clip.none,
        children: [
          _buildButton(),
          if (badgeCount > 0)
            Positioned(
              top: -6,
              right: -6,
              child: _CountBadge(count: badgeCount),
            ),
        ],
      ),
    );
  }

  Widget _buildButton() {
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isOutlined
              ? Colors.white.withValues(alpha: 0.3)
              : accentColor.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: isOutlined ? accentColor : Colors.white,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                color: isOutlined ? accentColor : Colors.white,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
    );
  }
}

/// チャット入力エリア
class _ChatInputArea extends StatefulWidget {
  final TextEditingController controller;
  final bool isWaitingForReply;
  final Color accentColor;
  final VoidCallback onSend;

  const _ChatInputArea({
    required this.controller,
    required this.isWaitingForReply,
    required this.accentColor,
    required this.onSend,
  });

  @override
  State<_ChatInputArea> createState() => _ChatInputAreaState();
}

class _ChatInputAreaState extends State<_ChatInputArea> {
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.enter) {
          if (HardwareKeyboard.instance.isShiftPressed) {
            // Shift+Enter: 送信
            if (!widget.isWaitingForReply && widget.controller.text.trim().isNotEmpty) {
              widget.onSend();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  FocusScope.of(context).requestFocus(_focusNode);
                  widget.controller.clear();
                }
              });
            }
            return KeyEventResult.handled;
          } else {
            // Enter: 改行（デフォルト動作）
            return KeyEventResult.ignored;
          }
        }
        return KeyEventResult.ignored;
      },
    );
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, textValue, _) {
        final hasText = textValue.text.isNotEmpty;
        final length = textValue.text.length;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // テキスト入力
                  Expanded(
                    // チャット欄はアクセントカラーの縁取りと影で、上のバッジのバーと見分けられるようにする
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: widget.isWaitingForReply ? 0.7 : 1),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: widget.accentColor.withValues(alpha: 0.55),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: widget.controller,
                              focusNode: _focusNode,
                              enabled: !widget.isWaitingForReply,
                              maxLines: 3,
                              minLines: 1,
                              maxLength: 100,
                              decoration: InputDecoration(
                                hintText: widget.isWaitingForReply ? '返答を待っています...' : 'キャラクターに話しかける…',
                                hintStyle: const TextStyle(color: Colors.grey),
                                border: InputBorder.none,
                                prefixIcon: Icon(
                                  Icons.chat_bubble_outline_rounded,
                                  size: 20,
                                  color: widget.accentColor.withValues(alpha: 0.7),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 12,
                                ),
                                counterText: '',
                              ),
                            ),
                          ),
                          if (hasText)
                            GestureDetector(
                              onTap: () => widget.controller.clear(),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                child: Icon(
                                  Icons.cancel,
                                  color: Colors.grey.withValues(alpha: 0.6),
                                  size: 20,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // 送信ボタン
                  GestureDetector(
                    onTap: widget.isWaitingForReply ? null : () {
                      widget.onSend();
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          FocusScope.of(context).requestFocus(_focusNode);
                          widget.controller.clear();
                        }
                      });
                    },
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        // 入力前もアクセントカラー（薄め）にして、送信ボタンだと分かるようにする
                        color: !widget.isWaitingForReply && hasText
                            ? widget.accentColor
                            : widget.accentColor.withValues(alpha: 0.4),
                        shape: BoxShape.circle,
                        boxShadow: !widget.isWaitingForReply && hasText
                            ? [
                                BoxShadow(
                                  color: widget.accentColor.withValues(alpha: 0.3),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Icon(
                        widget.isWaitingForReply ? Icons.hourglass_empty : Icons.send,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Shift+Enter/Enter ヒント
                  Text(
                    'Shift+Enterで送信 / Enterで改行',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppColors.textLight.withValues(alpha: 0.5),
                    ),
                  ),
                  // 文字数カウント
                  Text(
                    '$length/100文字',
                    style: TextStyle(
                      fontSize: 11,
                      color: length >= 100
                          ? Colors.red
                          : AppColors.textLight.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────
// 自分会議提案バナー
// ─────────────────────────────────────────────
class _MeetingSuggestionBanner extends StatelessWidget {
  final Color accentColor;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  const _MeetingSuggestionBanner({
    required this.accentColor,
    required this.onOpen,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(Icons.psychology_outlined, size: 18, color: accentColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '自分会議で整理してみる？',
              style: TextStyle(
                fontSize: 13,
                color: accentColor,
                height: 1.4,
              ),
            ),
          ),
          GestureDetector(
            onTap: onOpen,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '開く',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: accentColor,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: onDismiss,
            child: Icon(Icons.close, size: 18, color: accentColor.withValues(alpha: 0.6)),
          ),
        ],
      ),
    );
  }
}

/// 進化ダイアログ：元素/性格タイプが変化したときに表示
class _TypeEvolutionDialog extends ConsumerStatefulWidget {
  final String newElement;
  final String newTypeName;
  final int growthLevel;
  final String? gender;
  final Future<void> Function() onConfirm;

  const _TypeEvolutionDialog({
    required this.newElement,
    required this.newTypeName,
    required this.growthLevel,
    required this.gender,
    required this.onConfirm,
  });

  @override
  ConsumerState<_TypeEvolutionDialog> createState() => _TypeEvolutionDialogState();
}

class _TypeEvolutionDialogState extends ConsumerState<_TypeEvolutionDialog>
    with TickerProviderStateMixin {
  late final AnimationController _glowController;
  late final AnimationController _contentController;
  final GlobalKey _shareButtonKey = GlobalKey();
  final GlobalKey _offscreenCardKey = GlobalKey();
  late final Animation<double> _glowAnim;
  late final Animation<double> _fadeAnim;
  late final Animation<double> _scaleAnim;
  bool _isSharing = false;

  static const _elementColors = {
    '炎': Color(0xFFFF6B35),
    '風': Color(0xFF64B5F6),
    '雷': Color(0xFFFFD54F),
    '光': Color(0xFFFFF9C4),
    '水': Color(0xFF42A5F5),
    '土': Color(0xFF8D6E63),
    '氷': Color(0xFF80DEEA),
    '闇': Color(0xFFCE93D8),
    '無': Color(0xFFB0BEC5),
  };

  static const _elementEmojis = {
    '炎': '🔥',
    '風': '💨',
    '雷': '⚡',
    '光': '✨',
    '水': '💧',
    '土': '🌿',
    '氷': '❄️',
    '闇': '🌑',
    '無': '⭐',
  };

  @override
  void initState() {
    super.initState();
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _contentController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..forward();

    _glowAnim = Tween<double>(begin: 0.4, end: 1.0).animate(
      CurvedAnimation(parent: _glowController, curve: Curves.easeInOut),
    );
    _fadeAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _contentController, curve: const Interval(0.0, 0.6, curve: Curves.easeOut)),
    );
    _scaleAnim = Tween<double>(begin: 0.7, end: 1.0).animate(
      CurvedAnimation(parent: _contentController, curve: const Interval(0.0, 0.7, curve: Curves.elasticOut)),
    );
  }

  @override
  void dispose() {
    _glowController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  /// アニメーション外の静的シェアカードをキャプチャして共有
  Future<void> _captureAndShare() async {
    if (_isSharing) return;
    setState(() => _isSharing = true);
    final shareText =
        'DARIASで「${widget.newTypeName}」になりました！ #DARIAS #性格診断\n${AppLinks.share}';
    try {
      final boundary = _offscreenCardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw Exception('boundary not found');

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw Exception('toByteData failed');

      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/darias_evolution.png');
      await file.writeAsBytes(byteData.buffer.asUint8List());

      final box = _shareButtonKey.currentContext?.findRenderObject() as RenderBox?;
      final origin = box != null ? box.localToGlobal(Offset.zero) & box.size : null;

      await Share.shareXFiles(
        [XFile(file.path)],
        text: shareText,
        sharePositionOrigin: origin,
      );
    } catch (e) {
      debugPrint('Image capture failed ($e), falling back to text share');
      try {
        final box2 = _shareButtonKey.currentContext?.findRenderObject() as RenderBox?;
        final origin2 = box2 != null ? box2.localToGlobal(Offset.zero) & box2.size : null;
        await Share.share(shareText, sharePositionOrigin: origin2);
      } catch (_) {}
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  /// アニメーションなしのシェアカード（画面外キャプチャ用）
  Widget _buildShareCard(Color elementColor, String elementEmoji) {
    return Container(
      width: 320,
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A2E),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: elementColor, width: 2),
        boxShadow: [
          BoxShadow(
            color: elementColor.withValues(alpha: 0.5),
            blurRadius: 32,
            spreadRadius: 8,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '性格タイプが変わりました',
            style: TextStyle(
              color: elementColor,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 20),
          Container(
            width: 100,
            height: 100,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: elementColor.withValues(alpha: 0.7),
                  blurRadius: 28,
                  spreadRadius: 6,
                ),
              ],
            ),
            child: ClipOval(
              child: Container(
                color: elementColor.withValues(alpha: 0.15),
                child: Center(
                  child: Text(elementEmoji, style: const TextStyle(fontSize: 48)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(elementEmoji, style: const TextStyle(fontSize: 20)),
          const SizedBox(height: 8),
          Text(
            '${widget.newElement}属性',
            style: TextStyle(color: elementColor, fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            '${widget.newTypeName} になりました！',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            'あなたの性格がより深く分析されました',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
          ),
          const SizedBox(height: 16),
          Text(
            'DARIAS',
            style: TextStyle(
              color: elementColor.withValues(alpha: 0.5),
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
          ),
        ],
      ),
    );
  }

  /// 性格が変わって夢の候補が作り直されたときの提案セクション
  ///
  /// ユーザーが選んだ夢は勝手に差し替えず、新しい候補ができたことだけを伝える。
  Widget _buildDreamProposal(Color elementColor) {
    final dream = ref.watch(dreamProvider).valueOrNull;
    if (dream == null || !dream.pendingProposal || !dream.hasOptions) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(top: 20),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: elementColor.withValues(alpha: 0.4)),
      ),
      child: Column(
        children: [
          if (!dream.isUnset)
            Text(
              '今の夢: 「${dream.dream}」',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          const SizedBox(height: 6),
          Text(
            '新しい性格に合わせた夢の候補もできました',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => ref.read(dreamServiceProvider).dismissProposal(),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white.withValues(alpha: 0.7),
                  ),
                  child: const Text('このまま'),
                ),
              ),
              Expanded(
                child: TextButton(
                  onPressed: () => DreamSelectSheet.show(
                    context,
                    options: dream.dreamOptions,
                    currentDream: dream.dream,
                    title: '夢を選び直す',
                    subtitle: '新しい性格に合わせた候補です。自分の言葉で入力もできます。',
                  ),
                  style: TextButton.styleFrom(foregroundColor: elementColor),
                  child: const Text('候補を見る'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final elementColor = _elementColors[widget.newElement] ?? const Color(0xFFB0BEC5);
    final elementEmoji = _elementEmojis[widget.newElement] ?? '⭐';

    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          // 画面外に静的シェアカードを配置（アニメーションレイヤー外でキャプチャするため）
          Positioned(
            left: -9999,
            top: 100,
            child: RepaintBoundary(
              key: _offscreenCardKey,
              child: _buildShareCard(elementColor, elementEmoji),
            ),
          ),

          // 表示用アニメーションダイアログ
          Center(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: ScaleTransition(
                scale: _scaleAnim,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 32),
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A1A2E),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: elementColor, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: elementColor.withValues(alpha: 0.3),
                        blurRadius: 24,
                        spreadRadius: 4,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '性格タイプが変わりました',
                        style: TextStyle(
                          color: elementColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 20),
                      AnimatedBuilder(
                        animation: _glowAnim,
                        builder: (_, __) => Container(
                          width: 100,
                          height: 100,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: elementColor.withValues(alpha: _glowAnim.value * 0.8),
                                blurRadius: 32 * _glowAnim.value,
                                spreadRadius: 8 * _glowAnim.value,
                              ),
                            ],
                          ),
                          child: ClipOval(
                            child: Container(
                              color: elementColor.withValues(alpha: 0.15),
                              child: Center(
                                child: Text(elementEmoji, style: const TextStyle(fontSize: 48)),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(elementEmoji, style: const TextStyle(fontSize: 20)),
                      const SizedBox(height: 8),
                      Text(
                        '${widget.newElement}属性',
                        style: TextStyle(color: elementColor, fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${widget.newTypeName} になりました！',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'あなたの性格がより深く分析されました',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
                      ),
                      _buildDreamProposal(elementColor),
                      const SizedBox(height: 24),
                      SizedBox(
                        key: _shareButtonKey,
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _isSharing ? null : _captureAndShare,
                          icon: _isSharing
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: elementColor,
                                  ),
                                )
                              : const Icon(Icons.share, size: 18),
                          label: Text(_isSharing ? '準備中...' : 'シェアする'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: elementColor,
                            side: BorderSide(color: elementColor.withValues(alpha: 0.6)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () async {
                            await widget.onConfirm();
                            // 夢の提案に触れずに閉じた場合もフラグを下ろす
                            // （このダイアログは性格変化時にしか出ないため、残すと出番がない）
                            final dream = ref.read(dreamProvider).valueOrNull;
                            if (dream != null && dream.pendingProposal) {
                              await ref.read(dreamServiceProvider).dismissProposal();
                            }
                            if (context.mounted) Navigator.of(context).pop();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: elementColor,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            '確認する',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// アプリアイコン風の件数バッジ（赤丸＋白抜き数字）
/// ホームのお知らせボタン（メールのマーク。バッジのバーの上・左端）
class _AnnouncementButton extends StatelessWidget {
  final int unreadCount;
  final Color accentColor;
  final VoidCallback onTap;

  const _AnnouncementButton({required this.unreadCount, required this.accentColor, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: unreadCount > 0 ? 'お知らせ 未読$unreadCount件' : 'お知らせ',
      child: GestureDetector(
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              // 右側の「履歴」ボタンと同じ高さにそろえる
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.3),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(
                unreadCount > 0 ? Icons.mark_email_unread_outlined : Icons.mail_outline_rounded,
                size: 22,
                color: accentColor,
              ),
            ),
            if (unreadCount > 0)
              Positioned(top: -4, right: -4, child: _CountBadge(count: unreadCount)),
          ],
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  final int count;

  const _CountBadge({required this.count});

  @override
  Widget build(BuildContext context) {
    final label = count > 99 ? '99+' : '$count';
    return Container(
      // 1桁なら円、2桁以上は横長のピル型になる
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFFF3B30),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.bold,
            height: 1.1,
          ),
        ),
      ),
    );
  }
}
