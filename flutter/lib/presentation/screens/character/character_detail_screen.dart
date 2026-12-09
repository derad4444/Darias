import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/character_traits.dart';
import '../../widgets/character/element_effect_widget.dart';
import '../../providers/auth_provider.dart';
import '../../providers/badge_provider.dart';
import '../../widgets/badge_sheet.dart';
import '../main/main_shell_screen.dart';
import '../../providers/dream_provider.dart';
import '../../providers/theme_provider.dart';
import '../../widgets/dream_select_sheet.dart';
import '../../widgets/ads/banner_ad_widget.dart';
import '../../providers/ad_provider.dart';
import '../../../data/services/ad_service.dart';
import 'personality_history_screen.dart';

/// Big5解析カテゴリー
enum Big5AnalysisCategory {
  career('career', '仕事・キャリアスタイル', '💼'),
  romance('romance', '恋愛・人間関係の特徴', '💕'),
  stress('stress', 'ストレス対処・感情管理', '🧘‍♀️'),
  learning('learning', '学習・成長アプローチ', '📚'),
  decision('decision', '意思決定・問題解決スタイル', '🎯');

  final String value;
  final String displayName;
  final String icon;

  const Big5AnalysisCategory(this.value, this.displayName, this.icon);
}

/// Big5詳細解析データ
class Big5DetailedAnalysis {
  final Big5AnalysisCategory category;
  final String personalityType;
  final String detailedText;
  final List<String> keyPoints;

  Big5DetailedAnalysis({
    required this.category,
    required this.personalityType,
    required this.detailedText,
    required this.keyPoints,
  });

  factory Big5DetailedAnalysis.fromMap(Map<String, dynamic> data, Big5AnalysisCategory category) {
    return Big5DetailedAnalysis(
      category: category,
      personalityType: data['personality_type'] as String? ?? '',
      detailedText: data['detailed_text'] as String? ?? '',
      keyPoints: (data['key_points'] as List<dynamic>?)?.cast<String>() ?? [],
    );
  }
}

/// Big5解析データ
class Big5AnalysisData {
  final String personalityKey;
  final Map<Big5AnalysisCategory, Big5DetailedAnalysis>? analysis100;

  Big5AnalysisData({
    required this.personalityKey,
    this.analysis100,
  });
}

/// キャラクター詳細データ（iOS版と同じフィールド）
class CharacterDetailData {
  final String? favoriteColor;
  final String? favoritePlace;
  final String? favoriteWord;
  final String? wordTendency;
  final String? strength;
  final String? weakness;
  final String? skill;
  final String? hobby;
  final String? aptitude;
  final String? dream;
  final String? gender;
  final int analysisLevel;
  final Map<String, double>? confirmedBig5Scores;
  final Map<String, double>? convertedBig5Scores;
  final Map<String, double>? axisScores;
  final String? personalityKey;
  final String? element;
  final String? typeName;
  final String? personalityNarrative;

  /// 得意・好き／苦手・注意の属性（キー → 値）。キーは [kCharacterTraits] と同じ
  final Map<String, String> traitValues;

  /// 属性ごとの理由（キー → 理由）。拡張前に作られたデータには無い
  final Map<String, String> traitReasons;

  CharacterDetailData({
    this.favoriteColor,
    this.favoritePlace,
    this.favoriteWord,
    this.wordTendency,
    this.strength,
    this.weakness,
    this.skill,
    this.hobby,
    this.aptitude,
    this.dream,
    this.gender,
    this.analysisLevel = 0,
    this.confirmedBig5Scores,
    this.convertedBig5Scores,
    this.axisScores,
    this.personalityKey,
    this.element,
    this.typeName,
    this.personalityNarrative,
    this.traitValues = const {},
    this.traitReasons = const {},
  });

  factory CharacterDetailData.fromMap(Map<String, dynamic> data) {
    Map<String, double>? scores;
    final scoresMap = data['confirmedBig5Scores'] as Map<String, dynamic>?;
    if (scoresMap != null) {
      scores = {
        'openness': (scoresMap['openness'] as num?)?.toDouble() ?? 3.0,
        'conscientiousness': (scoresMap['conscientiousness'] as num?)?.toDouble() ?? 3.0,
        'extraversion': (scoresMap['extraversion'] as num?)?.toDouble() ?? 3.0,
        'agreeableness': (scoresMap['agreeableness'] as num?)?.toDouble() ?? 3.0,
        'neuroticism': (scoresMap['neuroticism'] as num?)?.toDouble() ?? 3.0,
      };
    }

    Map<String, double>? convertedScores;
    final convertedScoresMap = data['convertedBig5Scores'] as Map<String, dynamic>?;
    if (convertedScoresMap != null) {
      convertedScores = {
        'openness': (convertedScoresMap['openness'] as num?)?.toDouble() ?? 3.0,
        'conscientiousness': (convertedScoresMap['conscientiousness'] as num?)?.toDouble() ?? 3.0,
        'extraversion': (convertedScoresMap['extraversion'] as num?)?.toDouble() ?? 3.0,
        'agreeableness': (convertedScoresMap['agreeableness'] as num?)?.toDouble() ?? 3.0,
        'neuroticism': (convertedScoresMap['neuroticism'] as num?)?.toDouble() ?? 3.0,
      };
    }

    Map<String, double>? axisScores;
    final rawAxisScores = data['axisScores'] as Map<String, dynamic>?;
    if (rawAxisScores != null) {
      axisScores = rawAxisScores.map((k, v) => MapEntry(k, (v as num).toDouble()));
    }

    final traitValues = <String, String>{};
    final traitReasons = <String, String>{};
    for (final trait in kCharacterTraits) {
      final value = (data[trait.key] as String?)?.trim() ?? '';
      if (value.isEmpty || value == '未設定') continue;
      traitValues[trait.key] = value;
      final reason = (data[trait.reasonKey] as String?)?.trim() ?? '';
      if (reason.isNotEmpty) traitReasons[trait.key] = reason;
    }

    return CharacterDetailData(
      traitValues: traitValues,
      traitReasons: traitReasons,
      favoriteColor: data['favorite_color'] as String?,
      favoritePlace: data['favorite_place'] as String?,
      favoriteWord: data['favorite_word'] as String?,
      wordTendency: data['word_tendency'] as String?,
      strength: data['strength'] as String?,
      weakness: data['weakness'] as String?,
      skill: data['skill'] as String?,
      hobby: data['hobby'] as String?,
      aptitude: data['aptitude'] as String?,
      dream: data['dream'] as String?,
      gender: data['gender'] as String?,
      analysisLevel: (data['analysis_level'] as num?)?.toInt() ?? 0,
      confirmedBig5Scores: scores,
      convertedBig5Scores: convertedScores,
      axisScores: axisScores,
      personalityKey: data['personalityKey'] as String?,
      element: data['element'] as String?,
      typeName: data['typeName'] as String?,
      personalityNarrative: data['personalityNarrative'] as String?,
    );
  }

  String _scoreToLevel(double score) {
    if (score <= 2.0) return 'L';
    if (score <= 3.0) return 'M';
    return 'H';
  }

  /// convertedBig5Scores（新システム）を優先し、なければ confirmedBig5Scores（旧システム）を使用
  String? get personalityImageFileName {
    final s = convertedBig5Scores ?? (analysisLevel > 0 ? confirmedBig5Scores : null);
    if (s == null) return null;

    final o = _scoreToLevel(s['openness'] ?? 3.0);
    final c = _scoreToLevel(s['conscientiousness'] ?? 3.0);
    final e = _scoreToLevel(s['extraversion'] ?? 3.0);
    final a = _scoreToLevel(s['agreeableness'] ?? 3.0);
    final n = _scoreToLevel(s['neuroticism'] ?? 3.0);

    final genderPrefix = gender == '男性' ? 'Male' : 'Female';
    return '${genderPrefix}_$o$c$e$a$n';
  }
}

/// 特定キャラクターの詳細プロバイダー
final characterDetailDataProvider = StreamProvider.family<CharacterDetailData?, String>((ref, characterId) {
  final userId = ref.watch(currentUserIdProvider);

  if (userId == null) {
    return Stream.value(null);
  }

  final firestore = ref.watch(firestoreProvider);

  return firestore
      .collection('users')
      .doc(userId)
      .collection('characters')
      .doc(characterId)
      .collection('details')
      .doc('current')
      .snapshots()
      .map((doc) {
    if (!doc.exists || doc.data() == null) return null;
    return CharacterDetailData.fromMap(doc.data()!);
  });
});

/// Big5解析データプロバイダー（Firestoreをリアルタイム監視。生成完了時に自動更新）
final big5AnalysisDataProvider = StreamProvider.family<Big5AnalysisData?, String>((ref, personalityKey) {
  if (personalityKey.isEmpty) return Stream.value(null);

  final firestore = ref.watch(firestoreProvider);

  return firestore.collection('Big5Analysis').doc(personalityKey).snapshots().map((doc) {
    if (!doc.exists || doc.data() == null) return null;

    final data = doc.data()!;
    final analysis100Data = data['analysis_100'] as Map<String, dynamic>?;

    Map<Big5AnalysisCategory, Big5DetailedAnalysis>? analysis100;
    if (analysis100Data != null) {
      analysis100 = {};
      for (final category in Big5AnalysisCategory.values) {
        final categoryData = analysis100Data[category.value] as Map<String, dynamic>?;
        if (categoryData != null) {
          analysis100[category] = Big5DetailedAnalysis.fromMap(categoryData, category);
        }
      }
    }

    return Big5AnalysisData(
      personalityKey: personalityKey,
      analysis100: analysis100,
    );
  });
});

/// iOS版CharacterDetailViewと同じデザインのキャラクター詳細画面
class CharacterDetailScreen extends ConsumerStatefulWidget {
  final String characterId;

  const CharacterDetailScreen({
    super.key,
    required this.characterId,
  });

  @override
  ConsumerState<CharacterDetailScreen> createState() => _CharacterDetailScreenState();
}

class _CharacterDetailScreenState extends ConsumerState<CharacterDetailScreen> {
  @override
  Widget build(BuildContext context) {
    final characterId = widget.characterId;
    final detailAsync = ref.watch(characterDetailDataProvider(characterId));
    final backgroundGradient = ref.watch(backgroundGradientProvider);
    final colorSettings = ref.watch(colorSettingsProvider);
    final textColor = colorSettings.textColor;
    final accentColor = colorSettings.accentColor;
    final shouldShowBannerAd = ref.watch(shouldShowBannerAdProvider);

    return Container(
      decoration: BoxDecoration(gradient: backgroundGradient),
      child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(
          icon: Icon(Icons.history, color: textColor),
          tooltip: '性格変動履歴',
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PersonalityHistoryScreen(characterId: characterId),
            ),
          ),
        ),
        title: Text('キャラ詳細', style: TextStyle(color: textColor)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            icon: Icon(Icons.help_outline, color: textColor),
            tooltip: '元素について',
            onPressed: () => showElementGuideDialog(context),
          ),
        ],
      ),
      body: detailAsync.when(
        data: (detail) => detail != null
            ? _CharacterDetailBody(
                characterId: characterId,
                detail: detail,
                textColor: textColor,
                accentColor: accentColor,
                shouldShowBannerAd: shouldShowBannerAd,
              )
            : Center(
                child: Text(
                  'キャラクターが見つかりません',
                  style: TextStyle(color: textColor),
                ),
              ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, st) => Center(
          child: Text(
            'エラー: $e',
            style: TextStyle(color: textColor),
          ),
        ),
      ),
      ),
    );
  }
}

class _CharacterDetailBody extends ConsumerWidget {
  final String characterId;
  final CharacterDetailData detail;
  final Color textColor;
  final Color accentColor;
  final bool shouldShowBannerAd;

  const _CharacterDetailBody({
    required this.characterId,
    required this.detail,
    required this.textColor,
    required this.accentColor,
    required this.shouldShowBannerAd,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Big5解析データを取得
    final big5AnalysisAsync = detail.personalityKey != null
        ? ref.watch(big5AnalysisDataProvider(detail.personalityKey!))
        : const AsyncValue<Big5AnalysisData?>.data(null);
    final growthLevel = ref.watch(growthLevelProvider).valueOrNull ?? 0;
    final badges = ref.watch(badgeStateProvider).valueOrNull ?? const BadgeState();

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
              SizedBox(height: MediaQuery.of(context).padding.top),

              // 1つ目のバナー広告（キャラクター画像の上）
              if (shouldShowBannerAd)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: BannerAdWidget(adUnitId: AdConfig.characterDetailTopBannerAdUnitId),
                ),

              const SizedBox(height: 16),

              // 性格タイプカード（常に表示。データ収集中/確定済みで切り替わる）
              _PersonalityTypeCard(detail: detail, textColor: textColor),

              const SizedBox(height: 16),

              // キャラクター画像（成長段階）
              _CharacterImage(
                growthLevel: growthLevel,
                element: detail.element,
                gender: detail.gender,
              ),

              const SizedBox(height: 8),

              // バッジの集まり具合（タップでバッジ一覧。選んだらホームで質問する）
              BadgeProgressCard(
                accentColor: accentColor,
                solidBackground: false,
                textColor: textColor,
                onTap: () async {
                  final badgeKey = await showBadgeSheet(context, accentColor: accentColor);
                  if (badgeKey == null) return;
                  ref.read(selectedTabProvider.notifier).state = homeTabIndex;
                  ref.read(requestedBadgeKeyProvider.notifier).state = badgeKey;
                },
              ),

              const SizedBox(height: 16),

              // 人格解析（少年期から表示。幼少期は鍵のカード。仮の元素の段階は下の鍵のカードにまとめる）
              if (growthLevel >= kAnalysisUnlockLevel && detail.element != null)
                big5AnalysisAsync.when(
                  data: (analysisData) => _Big5AnalysisSection(
                    textColor: textColor,
                    accentColor: accentColor,
                    analysisData: analysisData,
                  ),
                  loading: () => _Big5AnalysisSection(
                    textColor: textColor,
                    accentColor: accentColor,
                    analysisData: null,
                    isLoading: true,
                  ),
                  error: (_, _s) => _Big5AnalysisSection(
                    textColor: textColor,
                    accentColor: accentColor,
                    analysisData: null,
                  ),
                )
              else if (growthLevel >= kUnlockLevel && detail.element != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: _LockedTraitsCard(
                    textColor: textColor,
                    message: '✨ 人格解析は\n少年期になると見られるよ',
                    remaining: badges.questionsToReach(kAnalysisUnlockLevel),
                  ),
                ),

              // 得意・好き／苦手・注意のタブ（値がある項目だけ表示）
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _TraitTabsSection(
                  detail: detail,
                  textColor: textColor,
                  accentColor: accentColor,
                  // 仮の元素の段階は軽く見せる（上から5行だけ。残りの項目・夢は幼少期から）
                  previewOnly: growthLevel == kProvisionalLevel,
                  remainingToUnlock: badges.questionsToReach(kUnlockLevel),
                ),
              ),

              // 2つ目のバナー広告（性格表示の一番下）
              if (shouldShowBannerAd)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: BannerAdWidget(adUnitId: AdConfig.characterDetailBottomBannerAdUnitId),
                ),

              const SizedBox(height: 16),
            ],
      ),
    );
  }
}

/// キャラクター画像ウィジェット
/// キャラクター成長段階画像ウィジェット
class _CharacterImage extends StatelessWidget {
  final int growthLevel;
  final String? element;
  final String? gender;

  const _CharacterImage({
    required this.growthLevel,
    required this.element,
    required this.gender,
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
      width: 220,
      height: 220,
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
            width: 180,
            height: 180,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) =>
                const Center(child: Icon(Icons.person, size: 80)),
          ),
        ],
      ),
    );
  }
}

/// 得意・好き／苦手・注意のタブと、各項目のアコーディオンカード
class _TraitTabsSection extends StatefulWidget {
  final CharacterDetailData detail;
  final Color textColor;
  final Color accentColor;

  /// 仮の元素の段階。並びの上から [kPreviewTraitRows] 行だけ見せ、残りは鍵のカードにする
  final bool previewOnly;

  /// 幼少期（全部見られる段階）まであと何問か
  final int remainingToUnlock;

  const _TraitTabsSection({
    required this.detail,
    required this.textColor,
    required this.accentColor,
    this.previewOnly = false,
    this.remainingToUnlock = 0,
  });

  @override
  State<_TraitTabsSection> createState() => _TraitTabsSectionState();
}

class _TraitTabsSectionState extends State<_TraitTabsSection> {
  TraitTab _tab = TraitTab.positive;

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;

    // 仮の元素の段階で属性がまだ届いていない（作っている途中）ときも、夢は出さず鍵のカードだけにする
    if (widget.previewOnly && detail.traitValues.isEmpty) {
      return _LockedTraitsCard(
        textColor: widget.textColor,
        message: _kPreviewLockMessage,
        remaining: widget.remainingToUnlock,
      );
    }

    // 性格が確定する前は属性が無い。夢の行だけ従来どおり出す（夢も無ければ行ごと隠れる）
    if (detail.traitValues.isEmpty) {
      return _DreamRow(
        textColor: widget.textColor,
        accentColor: widget.accentColor,
        legacyDream: detail.dream,
      );
    }

    final isCaution = _tab == TraitTab.caution;
    final hasCaution = kCharacterTraits.any(
        (t) => t.tab == TraitTab.caution && detail.traitValues.containsKey(t.key));

    return Column(
      children: [
        _TraitTabSwitcher(
          selected: _tab,
          textColor: widget.textColor,
          accentColor: widget.accentColor,
          onChanged: (tab) => setState(() => _tab = tab),
        ),
        const SizedBox(height: 12),
        // 苦手・注意の項目は 2026-10 の拡張で増えたため、作り直し前のデータには無い
        if (isCaution && !hasCaution)
          const _TraitPlaceholder()
        else
          for (final (positiveKey, cautionKey)
              in widget.previewOnly ? kTraitPairs.take(kPreviewTraitRows) : kTraitPairs)
            _buildPairRow(positiveKey, cautionKey),
        if (widget.previewOnly)
          _LockedTraitsCard(
            textColor: widget.textColor,
            message: _kPreviewLockMessage,
            remaining: widget.remainingToUnlock,
          ),
      ],
    );
  }

  /// 対になる2項目のうち、選択中のタブ側を表示する
  ///
  /// 反対側のカードを見えない状態で重ねておき、行の高さを2枚のうち高いほうに揃える。
  /// これでタブを切り替えても、対の項目が同じ高さに並ぶ。
  Widget _buildPairRow(String positiveKey, String cautionKey) {
    final isCaution = _tab == TraitTab.caution;
    final active = isCaution ? _cautionCard(cautionKey) : _positiveCard(positiveKey);
    final other = isCaution ? _positiveCard(positiveKey, ghost: true) : _cautionCard(cautionKey, ghost: true);
    if (active == null && other == null) return const SizedBox.shrink();

    return Stack(
      children: [
        if (other != null)
          Visibility(
            visible: false,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: other,
          ),
        ?active,
      ],
    );
  }

  /// 得意・好き側のカード（夢は専用の行）
  Widget? _positiveCard(String key, {bool ghost = false}) {
    final detail = widget.detail;
    if (key == kDreamPairKey) {
      return _DreamRow(
        key: ValueKey('${ghost ? 'ghost' : 'card'}:dream'),
        textColor: widget.textColor,
        accentColor: widget.accentColor,
        legacyDream: detail.dream,
      );
    }
    return _traitCard(key, ghost: ghost, dark: false);
  }

  /// 苦手・注意側のカード
  Widget? _cautionCard(String key, {bool ghost = false}) =>
      _traitCard(key, ghost: ghost, dark: true);

  Widget? _traitCard(String key, {required bool ghost, required bool dark}) {
    final detail = widget.detail;
    final value = detail.traitValues[key];
    final trait = traitDefinitionOf(key);
    if (value == null || trait == null) return null;
    return _TraitCard(
      // タブを切り替えたときに開閉状態を持ち越さない
      key: ValueKey('${ghost ? 'ghost' : 'card'}:$key'),
      label: trait.label,
      value: value,
      reason: detail.traitReasons[key] ?? '',
      textColor: widget.textColor,
      dark: dark,
    );
  }
}

/// 仮の元素の段階で見せる、得意・好き／苦手・注意の行の数（画面の並びの上から）
const int kPreviewTraitRows = 5;

/// 仮の元素の段階の鍵のカードの文
const String _kPreviewLockMessage = 'ほかの項目と夢は\n幼少期になると見られるよ';

/// まだ見られない項目の代わりに出す鍵のカード（仮の元素の段階の残りの項目・夢と、幼少期の人格解析）
class _LockedTraitsCard extends StatelessWidget {
  final Color textColor;
  final String message;
  final int remaining;

  const _LockedTraitsCard({required this.textColor, required this.message, required this.remaining});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Icon(Icons.lock_outline, color: textColor.withValues(alpha: 0.8), size: 22),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.5, color: textColor),
          ),
          if (remaining > 0) ...[
            const SizedBox(height: 4),
            Text(
              'あと$remaining問',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.7)),
            ),
          ],
        ],
      ),
    );
  }
}

/// 「苦手・注意」タブの色（得意・好きと見分けがつくよう暗いスレート色にする）
const Color _kCautionColor = Color(0xFF3A3D52);

/// 「得意・好き」「苦手・注意」の切り替え
class _TraitTabSwitcher extends StatelessWidget {
  final TraitTab selected;
  final Color textColor;
  final Color accentColor;
  final ValueChanged<TraitTab> onChanged;

  const _TraitTabSwitcher({
    required this.selected,
    required this.textColor,
    required this.accentColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget tab(TraitTab value, String label) {
      final isSelected = selected == value;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onChanged(value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: isSelected
                  ? (value == TraitTab.caution ? _kCautionColor : accentColor)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? Colors.white : textColor.withValues(alpha: 0.75),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          tab(TraitTab.positive, '得意・好き'),
          tab(TraitTab.caution, '苦手・注意'),
        ],
      ),
    );
  }
}

/// 属性のカード。タップで理由が開く（理由が無い項目は開かない）
class _TraitCard extends StatefulWidget {
  final String label;
  final String value;
  final String reason;
  final Color textColor;

  /// 値の色（未設定の表示などで薄くするとき）
  final Color? valueColor;

  /// 枠線の色（未設定を目立たせるときなど）
  final Color? borderColor;

  /// 右端に置くボタンなど
  final Widget? trailing;

  /// 暗い背景で表示する（苦手・注意タブ）
  final bool dark;

  const _TraitCard({
    super.key,
    required this.label,
    required this.value,
    required this.reason,
    required this.textColor,
    this.valueColor,
    this.borderColor,
    this.trailing,
    this.dark = false,
  });

  @override
  State<_TraitCard> createState() => _TraitCardState();
}

class _TraitCardState extends State<_TraitCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final hasReason = widget.reason.isNotEmpty;
    // 暗い背景（苦手・注意）では背景の明度に関係なく白い文字にする
    final textColor = widget.dark ? Colors.white : widget.textColor;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: widget.dark
            ? _kCautionColor.withValues(alpha: 0.88)
            : Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: widget.borderColor ??
              Colors.white.withValues(alpha: widget.dark ? 0.12 : 0.3),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: hasReason ? () => setState(() => _expanded = !_expanded) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.label,
                            style: TextStyle(
                              fontSize: 12,
                              color: textColor.withValues(alpha: 0.7),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.value,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: widget.valueColor ?? textColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.trailing != null) widget.trailing!,
                    // 閉じていても開けることが分かるよう、丸い背景の付いた矢印を出す
                    if (hasReason)
                      Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: _expanded ? 0.3 : 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: AnimatedRotation(
                          turns: _expanded ? 0.5 : 0,
                          duration: const Duration(milliseconds: 200),
                          child: Icon(
                            Icons.expand_more,
                            size: 18,
                            color: textColor.withValues(alpha: 0.8),
                          ),
                        ),
                      ),
                  ],
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  alignment: Alignment.topCenter,
                  child: _expanded && hasReason
                      ? Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: widget.dark ? 0.1 : 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.lightbulb_outline,
                                  size: 16,
                                  color: textColor.withValues(alpha: 0.7),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    widget.reason,
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 1.5,
                                      color: textColor.withValues(alpha: 0.9),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 苦手・注意の項目がまだ無いときの案内
class _TraitPlaceholder extends StatelessWidget {
  const _TraitPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      decoration: BoxDecoration(
        color: _kCautionColor.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '性格が更新されると表示されます',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: Colors.white.withValues(alpha: 0.75)),
      ),
    );
  }
}

/// 夢の行（他の属性と違い、ユーザーが候補から選び直せる）
///
/// 夢は本人限定の `characters/{characterId}/dream/current` に保存されるため、
/// `details/current` ではなく専用のプロバイダーから読む。AIの候補から選んだ夢には理由がある。
class _DreamRow extends ConsumerWidget {
  final Color textColor;
  final Color accentColor;

  /// 旧保存先 `details/current.dream` の値
  ///
  /// `dream/current` はキャラクター詳細が再生成されたときに作られるため、
  /// それまでの既存ユーザーはこちらにしか夢を持たない。Cloud Functions 側の
  /// `getDream` と同じフォールバックをクライアントでも行う。
  final String? legacyDream;

  const _DreamRow({
    super.key,
    required this.textColor,
    required this.accentColor,
    this.legacyDream,
  });

  Future<void> _openSheet(
      BuildContext context, DreamState dream, String currentDream) async {
    final selected = await DreamSelectSheet.show(
      context,
      options: dream.dreamOptions,
      currentDream: currentDream,
      title: currentDream.isEmpty ? '夢を選ぶ' : '夢を変更する',
      subtitle: '性格に合わせて考えた候補です。自分の言葉で入力もできます。',
    );
    if (selected != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('夢を「$selected」にしました')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dream = ref.watch(dreamProvider).valueOrNull ?? const DreamState();

    // dream/current が未作成の既存ユーザーは details/current.dream を表示する
    final currentDream =
        dream.dream.isNotEmpty ? dream.dream : (legacyDream?.trim() ?? '');

    // 夢も候補も無い（＝まだ性格が確定していない）場合は行そのものを出さない
    if (currentDream.isEmpty && !dream.hasOptions) {
      return const SizedBox.shrink();
    }

    final isUnset = currentDream.isEmpty;
    final canChange = dream.hasOptions;

    return _TraitCard(
      // 夢を選び直したら理由の開閉状態を持ち越さない
      key: ValueKey('dream:$currentDream'),
      label: '夢',
      value: isUnset ? 'まだ決まっていません' : currentDream,
      reason: isUnset ? '' : dream.dreamReason,
      textColor: textColor,
      valueColor: isUnset ? textColor.withValues(alpha: 0.6) : null,
      borderColor: isUnset ? accentColor.withValues(alpha: 0.8) : null,
      trailing: canChange
          ? TextButton(
              onPressed: () => _openSheet(context, dream, currentDream),
              style: TextButton.styleFrom(
                foregroundColor: accentColor,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(isUnset ? '選ぶ' : '変更'),
            )
          : null,
    );
  }
}

/// Big5解析セクション（element != null の場合）
class _Big5AnalysisSection extends StatelessWidget {
  final Color textColor;
  final Color accentColor;
  final Big5AnalysisData? analysisData;
  final bool isLoading;

  const _Big5AnalysisSection({
    required this.textColor,
    required this.accentColor,
    required this.analysisData,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ヘッダー
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.3),
              ),
            ),
            child: Text(
              '✨ 人格解析',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
          ),
          // 解析カテゴリー一覧
          for (final category in Big5AnalysisCategory.values)
            _AnalysisRow(
              category: category,
              analysis: analysisData?.analysis100?[category],
              textColor: textColor,
              accentColor: accentColor,
              isLoading: isLoading || analysisData?.analysis100?[category] == null,
              onTap: () => _showAnalysisDetail(context, category),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  void _showAnalysisDetail(BuildContext context, Big5AnalysisCategory category) {
    final analysis = analysisData?.analysis100?[category];
    if (analysis == null) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _AnalysisDetailSheet(
        analysis: analysis,
        textColor: textColor,
        accentColor: accentColor,
      ),
    );
  }
}

/// 解析行ウィジェット
class _AnalysisRow extends StatelessWidget {
  final Big5AnalysisCategory category;
  final Big5DetailedAnalysis? analysis;
  final Color textColor;
  final Color accentColor;
  final bool isLoading;
  final VoidCallback onTap;

  const _AnalysisRow({
    required this.category,
    required this.analysis,
    required this.textColor,
    required this.accentColor,
    required this.isLoading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: analysis != null ? onTap : null,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          children: [
            Text(
              category.icon,
              style: const TextStyle(fontSize: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category.displayName,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: textColor,
                    ),
                  ),
                  if (analysis != null && analysis!.personalityType.isNotEmpty)
                    Text(
                      analysis!.personalityType,
                      style: TextStyle(
                        fontSize: 12,
                        color: textColor.withValues(alpha: 0.7),
                      ),
                    )
                  else if (isLoading)
                    Text(
                      'AI解析データ生成中...',
                      style: TextStyle(
                        fontSize: 12,
                        color: textColor.withValues(alpha: 0.7),
                      ),
                    ),
                ],
              ),
            ),
            if (isLoading)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(
                Icons.chevron_right,
                size: 16,
                color: textColor.withValues(alpha: 0.5),
              ),
          ],
        ),
      ),
    );
  }
}

/// 解析詳細シート（iOS版Big5AnalysisDetailViewと同じデザイン）
class _AnalysisDetailSheet extends ConsumerWidget {
  final Big5DetailedAnalysis analysis;
  final Color textColor;
  final Color accentColor;

  const _AnalysisDetailSheet({
    required this.analysis,
    required this.textColor,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backgroundGradient = ref.watch(backgroundGradientProvider);

    return DraggableScrollableSheet(
      initialChildSize: 1.0,
      minChildSize: 0.5,
      maxChildSize: 1.0,
      builder: (context, scrollController) => Container(
        decoration: BoxDecoration(
          gradient: backgroundGradient,
        ),
        child: SafeArea(
          minimum: const EdgeInsets.only(top: 24),
          child: Column(
          children: [
            // ヘッダー
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Text(
                    '✨ 人格解析',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(
                      Icons.close,
                      color: textColor.withValues(alpha: 0.6),
                    ),
                  ),
                ],
              ),
            ),

            // コンテンツ
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  // カテゴリーヘッダー
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(
                          analysis.category.icon,
                          style: const TextStyle(fontSize: 32),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                analysis.category.displayName,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: textColor,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                analysis.personalityType,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: accentColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // 詳細解析
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.2),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '📝 詳細解析',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          analysis.detailedText,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.6,
                            color: textColor,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // 特徴ポイント
                  if (analysis.keyPoints.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.2),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '⭐ 特徴ポイント',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: textColor,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ...analysis.keyPoints.asMap().entries.map((entry) {
                            final index = entry.key;
                            final point = entry.value;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: accentColor,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Center(
                                      child: Text(
                                        '${index + 1}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      point,
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: textColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),

                  const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

/// 性格タイプカード（元素が決まったらタイプ表示、決まる前はバッジの進み具合）
class _PersonalityTypeCard extends ConsumerWidget {
  final CharacterDetailData detail;
  final Color textColor;

  const _PersonalityTypeCard({
    required this.detail,
    required this.textColor,
  });

  static const Map<String, Color> _elementColors = {
    '炎': Color(0xFFE53935),
    '水': Color(0xFF1E88E5),
    '風': Color(0xFF43A047),
    '土': Color(0xFF8D6E63),
    '氷': Color(0xFF4FC3F7),
    '雷': Color(0xFFFDD835),
    '光': Color(0xFFFFB300),
    '闇': Color(0xFF6A1B9A),
    '無': Color(0xFF9E9E9E),
  };

  static String _generateDescription(Map<String, double> axisScores, String element) {
    final phrases = <String>[];
    final energy = axisScores['energy'] ?? 0;
    final judgment = axisScores['judgment'] ?? 0;
    final relationship = axisScores['relationship'] ?? 0;
    final lifestyle = axisScores['lifestyle'] ?? 0;
    final processing = axisScores['processing'] ?? 0;

    if (energy > 0.3) {
      phrases.add('外向的で');
    } else if (energy < -0.3) {
      phrases.add('内省的で');
    }

    if (judgment < -0.3) {
      phrases.add('感情豊かな');
    } else if (judgment > 0.3) {
      phrases.add('論理的な');
    }

    if (relationship > 0.3) {
      phrases.add('協調を大切にする');
    } else if (relationship < -0.3) {
      phrases.add('自分軸の強い');
    }

    if (lifestyle > 0.3) {
      phrases.add('計画的な');
    } else if (lifestyle < -0.3) {
      phrases.add('自由奔放な');
    }

    if (processing > 0.3) {
      phrases.add('分析的な');
    } else if (processing < -0.3) {
      phrases.add('直感的な');
    }

    final selected = phrases.take(3).toList();
    if (selected.isEmpty) return '$elementタイプ';
    return '${selected.join('')}$elementタイプ';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final growthLevel = ref.watch(growthLevelProvider).valueOrNull ?? 0;
    final hasType = growthLevel >= kProvisionalLevel && detail.element != null && detail.typeName != null;
    final badges = ref.watch(badgeStateProvider).valueOrNull ?? const BadgeState();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: hasType
          ? _buildTypeCard(
              provisional: isProvisionalLevel(growthLevel),
              remaining: badges.questionsToReach(kUnlockLevel),
            )
          : _buildProgressCard(badges.progressToNextLevel(0)),
    );
  }

  /// [provisional] は仮の元素の段階。タイプ名に「（仮）」を付け、はっきりするまでの問題数を添える
  Widget _buildTypeCard({required bool provisional, required int remaining}) {
    final element = detail.element!;
    final typeName = provisional ? '${detail.typeName!}（仮）' : detail.typeName!;
    final elementColor = _elementColors[element] ?? const Color(0xFF9E9E9E);
    final description = detail.axisScores != null
        ? _generateDescription(detail.axisScores!, element)
        : '$elementタイプ';

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 4,
              decoration: BoxDecoration(
                color: elementColor,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(12),
                  bottomLeft: Radius.circular(12),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      typeName,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: textColor.withValues(alpha: 0.8),
                      ),
                    ),
                    if (provisional && remaining > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        'あと$remaining問で元素がはっきりするよ',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: textColor.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                    if (detail.personalityNarrative != null) ...[
                      Divider(color: textColor.withValues(alpha: 0.2), height: 20),
                      Text(
                        detail.personalityNarrative!,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: textColor),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 元素が決まる前（赤ちゃん）。5軸のうち何軸答えたか（5軸そろうと仮の元素が決まる）
  Widget _buildProgressCard(int answered) {
    const total = kQuestionsPerLevel;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            '🔍 性格タイプを解析中',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: answered / total,
              backgroundColor: Colors.white.withValues(alpha: 0.2),
              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF9E9E9E)),
              minHeight: 8,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$answered / $total',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: textColor.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '下のバッジをタップして質問に答えると、あなたの性格タイプが決まります',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: textColor.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}

/// 詳細画面のサブタブ切替。
