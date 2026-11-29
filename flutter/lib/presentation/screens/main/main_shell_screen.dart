import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_app_badger/flutter_app_badger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/services/bgm_player.dart';
import '../../providers/auth_provider.dart';
import '../../router/app_router.dart';
import '../../providers/theme_provider.dart';
import '../home/home_screen.dart';
import '../character/character_detail_screen.dart';
import '../settings/settings_screen.dart';
import '../friend/friend_screen.dart';
import '../meeting/meeting_screen.dart';
import '../settings/volume_settings_screen.dart';
import '../../providers/friend_provider.dart';
import '../../providers/diary_provider.dart';
import '../../providers/character_provider.dart';
import '../../providers/subscription_provider.dart';
import '../../../data/services/analytics_service.dart';
import '../../providers/badge_provider.dart';

/// タブのインデックス。IndexedStack の children の並びと、
/// タブバーに並べる _TabItem の順序をこの順に揃えること。
const int homeTabIndex = 0;
const int characterTabIndex = 1;
const int friendTabIndex = 2;
const int meetingTabIndex = 3;
const int settingsTabIndex = 4;

/// 現在選択されているタブのインデックス
final selectedTabProvider = StateProvider<int>((ref) => homeTabIndex);

/// iOS版と同じ5タブ構成のメイン画面
class MainShellScreen extends ConsumerStatefulWidget {
  const MainShellScreen({super.key});

  @override
  ConsumerState<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends ConsumerState<MainShellScreen> {
  /// タブごとの画面スタック。タブの中から開いた画面もタブバーの上に載せるため、
  /// 各タブに専用の Navigator を持たせている。
  /// （root の Navigator に積むと画面が全面を覆い、タブバーが消えてしまう）
  final List<GlobalKey<NavigatorState>> _tabNavigatorKeys =
      List.generate(5, (_) => GlobalKey<NavigatorState>());

  /// タブの中身を、そのタブ専用の Navigator の最初のルートとして表示する。
  /// タブ1つ分。選ばれているタブだけ TickerMode を有効にする
  Widget _tab(int selectedTab, int index, Widget child) {
    return TickerMode(
      enabled: selectedTab == index,
      child: _tabNavigator(index, child),
    );
  }

  Widget _tabNavigator(int index, Widget child) {
    return Navigator(
      key: _tabNavigatorKeys[index],
      onGenerateRoute: (settings) => MaterialPageRoute(
        settings: settings,
        builder: (_) => child,
      ),
    );
  }

  /// タブをタップしたとき。同じタブをもう一度押したら、そのタブの最初の画面まで戻す。
  void _onTabTapped(int index) {
    if (ref.read(selectedTabProvider) == index) {
      _tabNavigatorKeys[index].currentState?.popUntil((route) => route.isFirst);
      return;
    }
    ref.read(selectedTabProvider.notifier).state = index;
  }

  /// Android の戻る操作。まず今いるタブの中を戻り、戻れなければホームタブへ、
  /// ホームタブの最初の画面まで来ていたらアプリを閉じる。
  void _handleSystemBack(int selectedTab) {
    final navigator = _tabNavigatorKeys[selectedTab].currentState;
    if (navigator != null && navigator.canPop()) {
      navigator.pop();
      return;
    }
    if (selectedTab != homeTabIndex) {
      ref.read(selectedTabProvider.notifier).state = homeTabIndex;
      return;
    }
    SystemNavigator.pop();
  }

  @override
  void initState() {
    super.initState();
    // iOSのRootView.onAppearと同様にBGMを開始
    BGMPlayer.shared.playBGM('assets/audio/DARIAS BGM.mp3');
    // Analyticsのセグメントを初期化する。
    // ref.listen は初期値では発火しないため、ポストフレームで一度だけ補完する。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncAnalyticsSegment();
      _showOnboardingIfNeeded();
    });
    // 音量設定プロバイダーを早期初期化してミュート状態をロードしておく
    ref.read(volumeSettingsProvider);
  }

  /// 初回ユーザーにはホームの上へオンボーディングをダイアログとして重ねる。
  /// ホームを下に敷いたまま出すため、go ではなく push で開く。
  void _showOnboardingIfNeeded() {
    if (!ref.read(needsOnboardingProvider)) return;
    ref.read(needsOnboardingProvider.notifier).state = false;
    context.push('/onboarding');
  }

  void _updateAppBadge(WidgetRef ref) {
    final friendRequests = ref.read(pendingFriendRequestCountProvider);
    final unreadDiaries = ref.read(unreadDiaryCountProvider).valueOrNull ?? 0;
    FlutterAppBadger.updateBadgeCount(friendRequests + unreadDiaries);
  }


  @override
  void dispose() {
    super.dispose();
  }

  /// タブを開いたことを Analytics に送る。
  ///
  /// 自分会議はロック中（性格タイプが決まる前）かどうかで画面名を分ける。
  /// ロック画面で止まっている人と、実際に会議を始められる人を別々に数えるため。
  void _logTabView(int index) {
    const names = {
      homeTabIndex: 'home',
      characterTabIndex: 'character',
      friendTabIndex: 'friend',
      meetingTabIndex: 'meeting',
      settingsTabIndex: 'settings',
    };
    var name = names[index];
    if (name == null) return;
    if (index == meetingTabIndex && (ref.read(growthLevelProvider).valueOrNull ?? 0) < kUnlockLevel) {
      name = 'meeting_locked';
    }
    AnalyticsService.instance.logTabView(name);
  }

  /// Analyticsのユーザープロパティ（元素・成長段階・課金状態）を最新化する。
  ///
  /// 送るのは区分値のみで、uid や本文などの個人・内容に関わる情報は含めない。
  void _syncAnalyticsSegment() {
    AnalyticsService.instance.setUserSegment(
      element: ref.read(characterDetailsProvider).valueOrNull?.element,
      growthLevel: ref.read(growthLevelProvider).valueOrNull,
      badgeAnswered: ref.read(badgeStateProvider).valueOrNull?.answeredSlots.length,
      isPremium: ref.read(effectiveIsPremiumProvider),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedTab = ref.watch(selectedTabProvider);
    final accentColor = ref.watch(accentColorProvider);
    final pendingFriendCount = ref.watch(friendTabBadgeCountProvider);

    // タブを開いたら screen_view を送る（タブの切り替えはルート遷移ではないため自動では記録されない）
    ref.listen<int>(selectedTabProvider, (prev, next) {
      if (prev != next) _logTabView(next);
    });

    // 元素の確定・成長段階の変化・課金状態の変化に追従してセグメントを更新する
    ref.listen(growthLevelProvider, (_, __) => _syncAnalyticsSegment());
    ref.listen(badgeStateProvider, (_, __) => _syncAnalyticsSegment());
    ref.listen(characterDetailsProvider, (_, __) => _syncAnalyticsSegment());
    ref.listen(effectiveIsPremiumProvider, (_, __) => _syncAnalyticsSegment());

    // アプリアイコンバッジ更新（iOS only）
    if (!kIsWeb) {
      ref.listen<int>(pendingFriendRequestCountProvider, (_, __) => _updateAppBadge(ref));
      ref.listen<AsyncValue<int>>(unreadDiaryCountProvider, (_, __) => _updateAppBadge(ref));
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleSystemBack(selectedTab);
      },
      child: Scaffold(
      body: IndexedStack(
        index: selectedTab,
        // 見えていないタブは TickerMode を切る。IndexedStack は全タブを作ったまま保持するため、
        // 切らないと見えていないタブのバナー広告まで読み込まれる（BannerAdWidget が TickerMode を見て読み込みを止める）
        children: [
          // homeTabIndex: ホーム
          _tab(selectedTab, homeTabIndex, const HomeScreen()),
          // characterTabIndex: 詳細（キャラクター詳細）
          _tab(selectedTab, characterTabIndex, const _CharacterTabRoot()),
          // friendTabIndex: フレンド
          _tab(selectedTab, friendTabIndex, const FriendScreen()),
          // meetingTabIndex: 自分会議
          _tab(selectedTab, meetingTabIndex, const MeetingScreen()),
          // settingsTabIndex: 設定
          _tab(selectedTab, settingsTabIndex, const SettingsScreen()),
        ],
      ),
      // iOS風の半透明タブバー
      bottomNavigationBar: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? Colors.black.withValues(alpha: 0.8)
                  : Colors.white.withValues(alpha: 0.8),
              border: Border(
                top: BorderSide(
                  color: Colors.grey.withValues(alpha: 0.2),
                  width: 0.5,
                ),
              ),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _TabItem(
                      icon: Icons.home_outlined,
                      selectedIcon: Icons.home,
                      label: 'ホーム',
                      isSelected: selectedTab == homeTabIndex,
                      accentColor: accentColor,
                      onTap: () => _onTabTapped(homeTabIndex),
                    ),
                    _TabItem(
                      icon: Icons.person_outline,
                      selectedIcon: Icons.person,
                      label: '詳細',
                      isSelected: selectedTab == characterTabIndex,
                      accentColor: accentColor,
                      onTap: () => _onTabTapped(characterTabIndex),
                    ),
                    _TabItem(
                      icon: Icons.people_outline,
                      selectedIcon: Icons.people,
                      label: 'フレンド',
                      isSelected: selectedTab == friendTabIndex,
                      accentColor: accentColor,
                      badgeCount: pendingFriendCount,
                      onTap: () => _onTabTapped(friendTabIndex),
                    ),
                    _TabItem(
                      icon: Icons.groups_outlined,
                      selectedIcon: Icons.groups,
                      label: '自分会議',
                      isSelected: selectedTab == meetingTabIndex,
                      accentColor: accentColor,
                      onTap: () => _onTabTapped(meetingTabIndex),
                    ),
                    _TabItem(
                      icon: Icons.settings_outlined,
                      selectedIcon: Icons.settings,
                      label: '設定',
                      isSelected: selectedTab == settingsTabIndex,
                      accentColor: accentColor,
                      onTap: () => _onTabTapped(settingsTabIndex),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// 詳細タブの中身。
///
/// タブ内 Navigator の最初のルートは一度しか作られないため、
/// ログイン中ユーザーの変化に追従できるようウィジェットとして切り出している。
class _CharacterTabRoot extends ConsumerWidget {
  const _CharacterTabRoot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(userDocProvider);
    return userAsync.when(
      data: (user) => CharacterDetailScreen(
        characterId: user?.characterId ?? '',
      ),
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => const Center(child: Text('エラー')),
    );
  }
}

/// タブアイテムウィジェット
class _TabItem extends StatelessWidget {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool isSelected;
  final Color accentColor;
  final VoidCallback onTap;
  final int badgeCount;

  const _TabItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.isSelected,
    required this.accentColor,
    required this.onTap,
    this.badgeCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final hasBadge = badgeCount > 0;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      isSelected ? selectedIcon : icon,
                      color: isSelected ? accentColor : AppColors.textLight,
                      size: 24,
                    ),
                    if (hasBadge)
                      Positioned(
                        top: -4,
                        right: -6,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: const BoxDecoration(
                            color: Colors.red,
                            shape: BoxShape.circle,
                          ),
                          child: badgeCount > 0
                              ? Text(
                                  badgeCount > 99 ? '99+' : '$badgeCount',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    height: 1.6,
                                  ),
                                  textAlign: TextAlign.center,
                                )
                              : const SizedBox(width: 8, height: 8),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.w500 : FontWeight.normal,
                color: isSelected ? accentColor : AppColors.textLight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
