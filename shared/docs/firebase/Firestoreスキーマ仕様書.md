# Firestore Database Schema (完全版)

> このドキュメントはFirestoreデータベースの完全なコレクション構造とフィールド定義を示しています。

**最終更新日**: 2026-12-09（`announcements.popup`（開いたときに表示）と `users/{userId}/announcementState/current`（お知らせの既読・ポップアップを見たところ。ユーザーごと）を追加）。2026-12-06（運営からのお知らせ `announcements` を追加。読めるのは公開中のものだけ、書けるのは運営者だけ）。2026-11-30（成長5段階: `users.growthLevel`・`users.updateNoticeAt`・`personalityMeta/current.pendingCompatibilityUnlock`・`personalityHistory.growthLevel`・`system/app_version` を追加。`growthStage` は古い版のアプリのために書き続ける。rules で本人は `growthLevel`・`growthStage` を0にしか書けないようにした）。2026-11-04（`subscription/**` と `users.subscriptionStatus` を本人が書けないようにした。`subscription/current` に `google_play_state` を追加し、`purchase_token`・`transaction_id`・`original_transaction_id` にコレクショングループの索引を追加。2026-10-27: `contacts` にAIの内容の報告を追加。2026-10-10: 運営ダッシュボードの `admin_metrics` を追加。2026-10-07: 性格の判定をバッジ診断に合わせ、`personalityBadges/current` を追加。`growthStage`・軸スコア・性格履歴・`personalityMeta` の記述と rules を更新）
**トップレベルコレクション**: 13

---

## 目次

1. [users](#users) - ユーザーデータ
2. [Big5Analysis](#big5analysis) - BIG5性格解析マスターデータ
3. [PersonalityStatsMetadata](#personalitystatsmetadata) - 性格統計メタデータ
4. [shared_meetings](#shared_meetings) - 自分会議の本体
5. [contacts](#contacts) - お問い合わせデータ
6. [system](#system) - システム設定
7. [compatibilityCache](#compatibilitycache) - 相性診断カテゴリ別キャッシュ
8. [admin_metrics](#admin_metrics) - 運営ダッシュボードの集計

---

## `users`

**用途**: ユーザー情報とサブコレクション
**ドキュメントID**: Firebase Auth UID

**フィールド:**

- **name**: `string` - ユーザー名
- **email**: `string` - メールアドレス
- **character_id**: `string` - 現在のキャラクターID
- **created_at**: `timestamp` - アカウント作成日時
- **updated_at**: `timestamp` - 最終更新日時
- **emailSent**: `boolean` - 登録確認メール送信済みフラグ
- **emailMessageId**: `string` - 送信メールID
- **emailSentAt**: `timestamp` - メール送信日時
- **subscriptionStatus**: `string` - サブスクリプション状態 (`"premium"` / `"free"`)。`subscription/current` と同期。Cloud Functions だけが書き込む（`firestore.rules` で本人は変更不可。新規作成時は無しか `free` のみ）
- **hasCompletedOnboarding**: `boolean` - キャラクター作成完了フラグ（アカウント登録時の初期セットアップ完了を示す。オンボーディングスライドの表示制御には使用しない）
- **hasSeenOnboardingSlides**: `boolean` - オンボーディングスライド視聴済みフラグ。`false` またはフィールドなしの場合、次回ログイン時にスライドを表示する。スキップ or 「始める！」ボタン押下時に `true` へ更新
- **characterGender**: `string` - キャラクター性別
- **growthLevel**: `number` - キャラクターの成長段階（0=赤ちゃん/1=仮の元素の赤ちゃん/2=幼少期/3=少年期/4=大人）。バッジ診断の5軸それぞれの回答数のうち最も少ない数（5問ごとに1段階）。`diagnoseFromAxisScores` が書き込み、今の値より下げない（性格のリセット時だけクライアントが0に戻す）。Flutter は `growthLevelProvider` で購読し、元素の表示・相性診断と自分会議の解放・返答フェーズ・アバター画像に使う。フレンドアバター表示・相性診断のサーバー側の確認（`diagnoseCompatibility`）にも使用。読むときは `growthLevelFromUserData`（Flutter）／`growthLevelOfUser`（Functions）を通す: フィールドが無い人は `growthStage` から換算し（1→2、2→4）、`growthStage` より進んでいたら（古い版で性格をリセットした）`growthStage` から換算する。仕様は [性格解析仕様書の成長段階](../functions/性格解析仕様書.md#成長段階)
- **growthStage**: `number` - 古い版のアプリ（3.14.3 まで）が読む成長ステージ（0=赤ちゃん/1=幼少期/2=大人）。`diagnoseFromAxisScores` が `growthLevel` と一緒に書く（`growthLevel` 0・1→0、2・3→1、4→2。今の値より下げない）。性格のリセット時はクライアントが `growthLevel` と一緒に0に戻す
- **updateNoticeAt**: `timestamp` - 古い版（`generateCharacterReply` に `appVersion` を送らない版）の人に、チャットの返答でアップデートを案内した最後の日時。24時間たつまで次の案内を出さない（`src/utils/updateNotice.js`）。Cloud Function だけが書く
- **usage_tracking**: `map` - 会議機能の利用回数追跡（プレミアムユーザーのみ書き込み）
  - **meeting_count_this_month**: `number` - 今月の会議利用回数
  - **last_meeting_month**: `string` - 最後に会議を利用した月（YYYY-MM形式）。現在月と異なる場合はカウントをリセット
- **lastLoginAt**: `timestamp` - 最終ログイン日時。アプリ起動時に Flutter クライアント（`lastLoginAtSyncProvider`）が `FieldValue.serverTimestamp()` で書き込む。`scheduledDiaryGeneration` が7日以上未更新のユーザーの日記生成をスキップする際に参照。フィールドなしの既存ユーザーはスキップ対象外
- **fcmToken**: `string` - Firebase Cloud Messaging デバイストークン。ログイン後・通知許可付与後に `notification_service.dart` の `saveFcmToken()` が書き込む。`scheduledDiaryGeneration` が日記生成後にFCMプッシュ通知を送信する際に参照。トークンはデバイス再インストールや OS の更新で変わるため `onTokenRefresh` で自動更新。フィールドなしの場合は通知を送信しない
- **diaryNotificationsEnabled**: `boolean` - **キャラクターからの通知**（日記・今週のふりかえり）のON/OFF設定。通知設定画面のトグルで書き込み（デフォルト: フィールドなし = 通知ON扱い）。`scheduledDiaryGeneration`（毎日23:50）と `generatePersonalityNarrative`（日曜9:00）が `false` の場合はFCM通知をスキップする。フィールド名は日記通知のみだった頃の互換のため据え置いている

**アクセス権限**: ユーザー自身のデータのみ読み書き可。ただし `subscriptionStatus` は本人が変更できない（作成時は無しか `free`）。`growthLevel`・`growthStage` は本人は0（性格のリセット）にしか書けない（作成時も無しか0）。段階で相性診断・自分会議が解放されるため、上げるのはサーバーだけ

---

### `users/{userId}/characters`

**用途**: ユーザーのキャラクター情報
**ドキュメントID**: キャラクターID（UUID）

**フィールド:**

- **id**: `string` - キャラクターID
- **name**: `string` - キャラクター名
- **gender**: `string` - 性別（male/female）
- **imageSource**: `string` - 画像ソース（local/remote/firebaseStorage）
- **isDefault**: `boolean` - デフォルトキャラクターフラグ

**サブコレクション:**

#### `users/{userId}/characters/{characterId}/details`

**ドキュメントID**: `current` (固定)
**用途**: キャラクターの詳細情報と性格分析結果

**フィールド:**

- **created_at**: `timestamp` - 作成日時
- **updated_at**: `timestamp` - 更新日時
- **gender**: `string` - 性別（"male", "female", "neutral"）
- **personalityKey**: `string` - 性格タイプキー（例: "O3_C3_E3_A4_N3_男性"）
- **analysis_level**: `number` - 分析レベル（0, 20, 50, 100）
- **points**: `number` - ポイント数
- **confirmedBig5Scores**: `map` - 確定BIG5スコア
  - **openness**: `number` (1-5) - 開放性
  - **conscientiousness**: `number` (1-5) - 誠実性
  - **extraversion**: `number` (1-5) - 外向性
  - **agreeableness**: `number` (1-5) - 協調性
  - **neuroticism**: `number` (1-5) - 神経症傾向
- **big5Scores**: `map` - 前バージョンのBIG5スコア（後方互換性）
- **strength**: `string` - 性格の強み
- **weakness**: `string` - 性格の弱み
- **aptitude**: `string` - 適性
- **hobby**: `string` - 趣味
- **skill**: `string` - スキル
- **favorite_place**: `string` - お気に入りの場所
- **favorite_color**: `string` - 好きな色
- **favorite_word**: `string` - 口癖。鉤括弧・引用符を含まない素のフレーズで保存する（12文字以内・独り言としても自然に使える言い切りの形）
- **favorite_entertainment_genre**: `string` - 好きなエンターテイメントジャンル
- **word_tendency**: `string` - 話し方の特徴
- **energizer**: `string` - 元気が出ること
- **uneasy_place**: `string` - 落ち着かない場所
- **trigger_word**: `string` - 言われるとモヤっとする言葉（鉤括弧・引用符を含まない）
- **disliked_approach**: `string` - 苦手な接し方
- **weak_task**: `string` - 苦手な作業
- **uninterested**: `string` - 興味が湧きにくいこと
- **unsuited_environment**: `string` - 向いていない環境・役割
- **feared_self**: `string` - なりたくない自分
- **dislike**: `string` - 嫌いなこと
- **stress_trigger**: `string` - ストレスを感じる瞬間
- **`<属性キー>_reason`**: `string` - 各属性の理由（30文字以内の1文。例 `strength_reason`）。`favorite_entertainment_genre` 以外の全属性に付く。2026-10-02 より前に作られたデータには無い

> 上記のキャラクター属性は `CharacterDetailsTemplate/{personalityKey}` から複製される（同じ性格キーのユーザー間で同一の値になる）。
>
> **夢（`dream`）はこのドキュメントには保存しない。** `details` は firestore.rules で認証済みユーザーの単体取得が許可されているため、ユーザーが自由入力できる夢は本人限定の `characters/{characterId}/dream/current` に置く。移行前に生成された既存ユーザーの `dream` は残存しており、読み取り側のフォールバックに使われる。

- **sixPersonalities**: `array<map>` - 6人会議用の6つの分身データ
  - **characterId**: `string` - キャラクターID（original/opposite/ideal/shadow/child/wise）
  - **name**: `string` - キャラクター名（今の自分/真逆の自分/理想の自分/本音の自分/子供の頃の自分/未来の自分）
  - その他性格パラメータ
- **generationStatus**: `map` - キャラクター生成ステータス
  - **stage**: `number` - 生成ステージ（0/1/2/3）
  - **status**: `string` - ステータス（not_started/generating/completed/failed）
  - **message**: `string` - ステータスメッセージ
  - **startedAt**: `timestamp` - 開始日時
  - **completedAt**: `timestamp` - 完了日時
  - **failedAt**: `timestamp` - 失敗日時
  - **updatedAt**: `timestamp` - 更新日時
- **axisScores**: `map` - バッジ診断の回答の点数から算出した5軸スコア（-1.0〜+1.0）。`diagnoseFromAxisScores` が第1弾がそろったとき・第2弾がそろったとき・答え直しが終わったときに書き込む
  - **energy**: `number` - エネルギー軸（正=外向・負=内向）
  - **lifestyle**: `number` - ライフスタイル軸（正=計画的・負=自発的）
  - **relationship**: `number` - 対人関係軸（正=協調・負=独立）
  - **processing**: `number` - 情報処理軸（正=論理・負=直感）
  - **judgment**: `number` - 判断基準軸（正=安定・負=感情）
- **element**: `string` - 元素タイプ（"炎"/"風"/"雷"/"光"/"水"/"土"/"氷"/"闇"/"無"）。軸スコアから決定
- **typeName**: `string` - タイプ名（例: "場を沸かす炎タイプ"）。element と relationship/lifestyle 軸で決定
- **convertedBig5Scores**: `map` - 軸スコアから変換したBIG5スコア（1.0〜5.0）。`confirmedBig5Scores`（質問形式の診断結果）とは別フィールド
- **axisUpdatedAt**: `timestamp` - 軸スコア最終更新日時
- **axisGeneratedAt**: `timestamp` - `generateCharacterDetails` を初回実行した日時。初めて診断したとき（このフィールドが無いとき）に `diagnoseFromAxisScores` が詳細を生成して1回だけ設定し、初回生成の重複を防ぐガードとして機能する（以降は性格タイプの変化、または性格キーがはっきり変わったときに再生成される）
- **personalityKey**: `string` - 丸めたBig5 5値＋性別（例 `O5_C3_E4_A2_N5_女性`）。`CharacterDetailsTemplate` と `Big5Analysis` の参照キーになる

> **保存されているキーとスコアはずれることがある**: `convertedBig5Scores` は診断のたびに更新されるが、`personalityKey` は再生成時にしか書き換わらない。ずれが一定以上になった時点で再生成される（判定は `hasDecisiveKeyChange()`。詳細は [性格解析仕様書](../functions/性格解析仕様書.md#性格キーの変化による再生成ヒステリシス付き)）。
>
> 2026-08-14 のバックフィル以前は、丸めずに保存された小数キー（`O4.77…_C2.46…_男性`）が混在していた。現在は解消済みだが、`parsePersonalityKey()` は互換のため小数キーと旧並び順（`O3_C3_A3_E3_N3`）も読める。

#### `users/{userId}/characters/{characterId}/dream`

**ドキュメントID**: `current` (固定)
**用途**: キャラクターの夢（本人限定）

**フィールド:**

- **dream**: `string` - 現在採用中の夢（最大40文字）
- **dreamOptions**: `array<string>` - AIが性格から生成した候補5個
- **dreamOptionReasons**: `array<string>` - 候補ごとの理由（`dreamOptions` と同じ並び。理由が無い候補は空文字）
- **dreamSource**: `string` - 夢の由来（`"user"` = ユーザーが選択・入力 / `"ai"` = 候補から暫定採用）
- **pendingDreamProposal**: `boolean` - 性格が変わって新しい候補ができたことを示すフラグ。進化ダイアログで提案し、確認後に `false` にする
- **dreamOptionsUpdatedAt**: `timestamp` - 候補の最終更新日時
- **dreamUpdatedAt**: `timestamp` - ユーザーが夢を選択・入力した日時
- **updated_at**: `timestamp` - 更新日時

**なぜ `details` と分けているか**: `details` は firestore.rules でフレンドのアバター表示のため認証済みユーザーの単体取得が許可されている。夢はユーザーが自由入力でき、かつ他ユーザーが参照する必要がないため、本人限定ルール（`users/{userId}/{collection}/{rest=**}`）が適用されるこのサブコレクションに置く。

**`dream` は再生成で上書きされない**: 性格タイプが変わって候補が作り直されても、ユーザーが選んだ夢はそのまま維持される。詳細は [性格解析仕様書の夢の選択フロー](../functions/性格解析仕様書.md#夢の選択フロー) を参照。

#### `users/{userId}/characters/{characterId}/memory`

**ドキュメントID**: `current` (固定)
**用途**: キャラクターが覚えていること（本人限定）。チャットに渡る会話履歴は直近2往復しかないため、昨日以前の話題はここでしか思い出せない

**フィールド:**

- **items**: `array<map>` - 記憶。**新しい順、最大10件**。超えた古い記憶は捨てる
  - **text**: `string` - 記憶の内容（最大40文字）
  - **date**: `string` - 記憶した日（`YYYY-MM-DD`・JST）
- **opener**: `string` - 翌朝ホーム画面でキャラクターが話しかける問いかけ（最大40文字）。例:「昨日言ってた面接、どうだった？」
- **openerDate**: `string` - `opener` を表示する日（`YYYY-MM-DD`・JST）。この日以外は表示しない
- **updated_at**: `timestamp` - 更新日時

**誰が書くか**: `generateDiary`（毎晩23:50 JST）のみ。日記と同じ1回のAI呼び出しで `ai_comment`・`memories`・`opener` を生成するため、**AI呼び出しは増えていない**。クライアントは読み取りのみ。

**なぜ `details` と分けているか**: 夢と同じ理由。`details` は認証済みユーザーの単体取得が許可されているが、記憶はユーザーの発言から作られる私的な内容のため、本人限定ルール（`users/{userId}/{collection}/{rest=**}`）が適用されるサブコレクションに置く。`firestore.rules` の変更は不要。

**件数が固定である理由**: 記憶はチャットのプロンプトに毎回載る（最大5件）。無制限に貯めるとプロンプトが伸び続けてコストが肥大化するため、保持10件・プロンプト5件で頭打ちにしている。詳細は [チャット機能仕様書のキャラクターの記憶](../functions/チャット機能仕様書.md#キャラクターの記憶) を参照。

#### `users/{userId}/characters/{characterId}/personalityHistory`

**用途**: 性格タイプの変動履歴。初回元素決定時（ふつうは仮の元素の段階）、およびタイプ変化のたびに `diagnoseFromAxisScores` が追記する。Flutter の `PersonalityHistoryScreen` で表示される

**フィールド（各ドキュメント）:**

- **element**: `string` - 変化後の元素タイプ（"炎"/"風" など）
- **typeName**: `string` - 変化後のタイプ名（例: "場を沸かす炎タイプ"）
- **gender**: `string` - 記録時のキャラクター性別（`details/current.gender`）
- **growthLevel**: `number` - 記録時の成長段階（0〜4）。`users/{userId}.growthLevel` と同じ値。仮の元素の段階（1）の記録は画面でタイプ名に「（仮）」を付ける
- **growthStage**: `number` - 記録時の古い版向けの成長段階（0=赤ちゃん/1=幼少期/2=大人）。`users/{userId}.growthStage` と同じ値
- **recordedAt**: `timestamp` - 記録日時（UIでは `recordedAt` 降順で表示）

`growthLevel` が無い記録は、Flutter の `PersonalityHistoryRecord._levelOf()` が `growthStage` から換算する（1→2、2→4）。さらに古い記録には `growthStage` も無く、代わりに `signalCount`（`number`）がある。`_stageOf()` は `growthStage` が無いとき `signalCount` から段階を求める（100以上=2、30以上=1、それ未満=0）。

**記録タイミング:**
1. 初回元素決定時（`details/current` に `element` がまだ無いとき。`prevElement === undefined`）
2. element または typeName が変化したとき（`typeChanged && prevElement !== undefined`）

**成長段階と画像（`characterGrowthAssetPath()`）:**
- `growthLevel` 0（または元素未確定） → 赤ちゃん期（`assets/images/character_growth/赤ちゃん.png`）
- `growthLevel` 1 → 赤ちゃん期・仮の元素（`赤ちゃん_{element}.png`。画像が入るまでは `赤ちゃん.png`）
- `growthLevel` 2 → 幼少期（`幼少期_{element}.png`）
- `growthLevel` 3 → 少年期（`少年期_{element}.png`。画像が入るまでは `幼少期_{element}.png`）
- `growthLevel` 4 → 成人（`成人_{gender}_{element}.png`）

---

#### `users/{userId}/personalityBadges`

**ドキュメントID**: `current` (固定)
**用途**: バッジ診断の状態（採点できた回答の点数、出した質問、答え直し中のバッジ、回答中のやり取り、各弾がそろった日時）

**フィールド:** `slots` / `assigned` / `askedQuestionIds` / `retake` / `active` / `round1CompletedAt` / `round2CompletedAt`。各フィールドの形と意味は [性格解析仕様書の `personalityBadges/current`](../functions/性格解析仕様書.md#usersuseridpersonalitybadgescurrent) を参照。日時はすべてミリ秒の数値。

**備考:**
- 書き込みは Cloud Function（`startBadgeQuestion`・`generateCharacterReply`。`src/personality/badgeStore.js` 経由）だけ。本人は読み取りと削除（性格のリセット）だけできる（`firestore.rules`）
- 回答の本文は回答中だけ `active.turns` に持ち、回答中が終わると消える。残るのは点数と日時だけ
- Flutter は `badgeStateProvider`（`lib/presentation/providers/badge_provider.dart`）で購読し、バッジのカード・バッジ一覧・自分会議のロック画面の進捗表示に使う
- 仕組みは [性格解析仕様書のバッジ診断](../functions/性格解析仕様書.md#バッジ診断) を参照

---

#### `users/{userId}/personalitySignals`

**用途**: 既存ユーザーの文書にだけ残っているコレクション（フィールド `tags` / `messageType` / `timestamp`）。どこからも書き込まれず、読み取られない。性格のリセット時に Flutter（`big5_datasource.dart`）が全件削除する

---

#### `users/{userId}/personalityMeta`

**ドキュメントID**: `current` (固定)
**用途**: 性格タイプの変化通知・初回の夢選択・相性診断の解放の演出のフラグを管理

**フィールド:**

- **pendingTypeChangeNotification**: `boolean` - 元素タイプが変化した際に立つフラグ（変化時のみ存在）
- **newElement**: `string` - 変化後の元素（変化時のみ）
- **newTypeName**: `string` - 変化後のタイプ名（変化時のみ）
- **typeChangedAt**: `timestamp` - タイプ変化日時（変化時のみ）
- **pendingFirstDreamSelection**: `boolean` - 初めて幼少期（`growthLevel` 2）に上がったとき、`firstDreamReadyAt` がまだ無ければ `diagnoseFromAxisScores` が立てるフラグ。ホーム画面が検知して夢の選択ダイアログを表示し、選択または「あとで選ぶ」で `false` にする
- **firstDreamReadyAt**: `timestamp` - 上記フラグを立てた日時
- **pendingCompatibilityUnlock**: `boolean` - 初めて幼少期に上がったとき `diagnoseFromAxisScores` が立てるフラグ。アプリが相性診断画面を開いたときに解放の演出を出し、本人が `false` に戻す（`clearCompatibilityUnlock`）

**備考:**
- 既存ユーザーの文書には `signalCount` / `lastSignalAt` が残っているが、書き込みも読み取りもしない
- 成長段階は `users/{userId}.growthLevel`、バッジの進捗は `personalityBadges/current` で持つ。`_Big5AnalysisSection`（✨人格解析欄）は `growthLevel >= 2`（幼少期から）かつ `element` があるときのみ表示される

---

#### `users/{userId}/characters/{characterId}/big5Progress`

**ドキュメントID**: `current` (固定)
**用途**: BIG5性格診断の進捗状況を追跡

**フィールド:**

- **currentQuestion**: `null` | `map` - 現在の質問（完了時はnull）
  - **id**: `string` - 質問ID（例: "E1", "A5"）
  - **question**: `string` - 質問文
  - **trait**: `string` - 特性（extraversion, agreeableness, conscientiousness, neuroticism, openness）
  - **direction**: `string` - 方向性（"positive", "negative"）
- **answeredQuestions**: `array<map>` - 回答済み質問リスト（最大100問）
  - **questionId**: `string` - 質問ID
  - **question**: `string` - 質問文
  - **trait**: `string` - 特性
  - **direction**: `string` - 方向性
  - **value**: `number` - 回答値（1-5）
  - **answeredAt**: `timestamp` - 回答日時
- **completed**: `boolean` - 完了フラグ（100問完了時にtrue）
- **completedAt**: `timestamp` - 完了日時（完了時のみ）
- **finalScores**: `map` - 最終BIG5スコア（完了時のみ）
- **lastAskedAt**: `timestamp` - 最終質問日時

**BIG5質問の段階:**
- 段階1: 1-20問（基本分析）各特性4問ずつ
- 段階2: 21-50問（詳細分析）各特性10問ずつ
- 段階3: 51-100問（総合分析）各特性20問ずつ

#### `users/{userId}/characters/{characterId}/posts`

**用途**: チャット履歴の保存
**ドキュメントID**: 自動生成

**フィールド:**

- **content**: `string` - ユーザーのメッセージ（最大100文字）。オープナー保存時は `""` （空文字）
- **analysis_result**: `string` - キャラクターの返答（AI生成）またはオープナーテキスト
- **timestamp**: `timestamp` - 投稿日時

**ドキュメント種別:**

| 種別 | content | analysis_result |
|------|---------|----------------|
| 通常チャット | ユーザーメッセージ（最大100文字） | AI生成の返答 |
| チャットオープナー | `""` （空文字） | オープナーテキスト（1日1回保存） |

**備考:**
- メモ・タスク・予定の検出メッセージは `posts` に保存されない（各コレクションに直接保存）
- 通常チャット: `ChatDatasource._savePost()` が書き込む
- オープナー: `ChatDatasource.saveOpenerPost()` が1日1回書き込む（`SharedPreferences` の `chat_opener_saved_date` で重複防止）
- 履歴画面では `content` が空のドキュメントはユーザーバブルを非表示にしてキャラクターバブルのみ表示する

#### `users/{userId}/characters/{characterId}/meeting_history`

**用途**: 6人会議の利用履歴
**ドキュメントID**: 自動生成UUID

**フィールド:**

- **sharedMeetingId**: `string` - 共有会議ID（shared_meetingsへの参照）
- **userConcern**: `string` - ユーザーの悩み内容
- **concernCategory**: `string` - 悩みカテゴリ
- **userBIG5**: `map` - 利用時のユーザーBIG5スコア
- **cacheHit**: `boolean` - キャッシュから取得したかどうか
- **createdAt**: `timestamp` - 利用日時

#### `users/{userId}/characters/{characterId}/diary`

**用途**: キャラクターごとの日記（毎日23:50 JSTにCloud Functionが自動生成）
**ドキュメントID**: 自動生成UUID

**フィールド:**

- **id**: `string` - 日記ID
- **date**: `timestamp` - 日記の日付
- **content**: `string` - 本文（従来型日記のみ。アクティビティ型は空文字）
- **user_comment**: `string` - ユーザーが追記したコメント
- **created_at**: `timestamp` - 作成日時
- **created_date**: `string` - 作成日（YYYY-MM-DD形式、JST）
- **diary_type**: `string` *(アクティビティ型のみ)* - 日記種別。`"activity"` 固定
- **facts**: `array<string>` *(アクティビティ型のみ)* - 当日の活動を事実ベースでまとめた箇条書きリスト。`generateDiary.js` が実データから組み立てるため件数は変動し、活動がない日は空配列になる
  - 例: `["タスク「報告書作成」を完了した", "メモ「アイデアメモ」を記録した"]`
- **ai_comment**: `string` *(アクティビティ型のみ)* - キャラクターが事実に基づいて生成した前向きな一言コメント（250〜350文字）。キャラクターの個性（口癖・話し方・夢・強み）とBIG5性格を反映する。口癖は語り口の参考として扱い、本文に必ず登場するとは限らない

**diary_type の種別:**

| diary_type | 説明 |
|------------|------|
| *(フィールドなし)* | 従来型：AIがキャラクターとして書いた日記本文（`content` フィールドに格納） |
| `"activity"` | アクティビティ型：当日の活動事実（`facts`）＋AIコメント（`ai_comment`）|

**収集データソース（アクティビティ型）:**

| データ | コレクション | 条件 |
|--------|------------|------|
| デイリーミッション | `users/{uid}/dailyMissions/{YYYY-MM-DD}` | JSTの当日。`loginDone && chatCount >= 6 && diaryRead` で達成を判定 |
| チャット | `users/{uid}/characters/{cid}/posts` | `timestamp` が当日（本文はAIへ上位5件。件数は `count()` で実数） |
| 6人会議 | `users/{uid}/characters/{cid}/meeting_history` | `createdAt` が当日（上位2件） |

**インデックス:**
- `date` (DESC)

---

#### `users/{userId}/characters/{characterId}/generationStatus`

**ドキュメントID**: `current` (固定)
**用途**: キャラクター生成状態の追跡（detailsにも統合済み）

---

### `users/{userId}/incomingRequests`

**用途**: 自分が受信したフレンド申請を管理
**ドキュメントID**: 申請送信者の Firebase Auth UID

**フィールド:**

- **fromUserId**: `string` - 申請を送ったユーザーのID
- **fromUserName**: `string` - 申請送信者の表示名
- **fromUserEmail**: `string` - 申請送信者のメールアドレス
- **toUserId**: `string` - 申請を受け取ったユーザーのID（自分）
- **toUserName**: `string` - 申請受信者の表示名
- **status**: `string` - ステータス（`"pending"` / `"accepted"` / `"rejected"`）
- **createdAt**: `timestamp` - 申請日時

**備考**: `sendFriendRequest` Cloud Function が申請送信者の `outgoingRequests` と申請受信者の `incomingRequests` 両方に書き込む。承認・拒否後は適宜削除される。

---

### `users/{userId}/outgoingRequests`

**用途**: 自分が送信したフレンド申請を管理
**ドキュメントID**: 申請受信者の Firebase Auth UID

**フィールド:**

- **fromUserId**: `string` - 申請を送ったユーザーのID（自分）
- **fromUserName**: `string` - 申請送信者の表示名
- **fromUserEmail**: `string` - 申請送信者のメールアドレス
- **toUserId**: `string` - 申請を受け取ったユーザーのID
- **toUserName**: `string` - 申請受信者の表示名
- **status**: `string` - ステータス（`"pending"` / `"accepted"` / `"rejected"`）
- **createdAt**: `timestamp` - 申請日時

**備考**: フレンド承認後は対応するドキュメントが削除される。

---

### `users/{userId}/compatibilityResults`

**用途**: フレンドとの相性診断結果を保存（カテゴリ別）
**ドキュメントID**: フレンドの Firebase Auth UID

**フィールド:**

- **scores**: `map` - 全カテゴリの相性スコア（BIG5から決定論的に算出）
  - **friendship**: `number` - 友情スコア（0〜100）
  - **romance**: `number` - 恋愛スコア（0〜100、上限82）
  - **work**: `number` - 仕事スコア（0〜100）
  - **trust**: `number` - 信頼スコア（0〜100）
  - **overall**: `number` - 総合スコア（0〜100）
- **unlockedCategories**: `array<string>` - 診断済みカテゴリのリスト（例: `["friendship", "romance"]`）。`FieldValue.arrayUnion` で追記される
- **friendship**: `map` *(解放済みの場合)* - 友情カテゴリの診断結果
  - **comment**: `string` - 相性コメント（30文字以内）
  - **advice**: `string` - アドバイス（60文字以内）
  - **conversation**: `array<map>` - キャラクター会話（4〜5ターン）
    - **isMyCharacter**: `boolean` - 自分のキャラクターの発言かどうか
    - **text**: `string` - セリフ
  - **big5Key**: `string` - キャッシュキー（`fp1|fp2` ソート済み）
  - **createdAt**: `timestamp` - 診断実行日時
- **romance**: `map` *(同上)*
- **work**: `map` *(同上)*
- **trust**: `map` *(同上)*

**備考**: `diagnoseCompatibility` Cloud Function が `set({merge: true})` で書き込む。スコアは再診断時に上書きされるが、カテゴリデータは蓄積される。

---

### `users/{userId}/friends`

**用途**: フレンド（相互登録ユーザー）の管理
**ドキュメントID**: フレンドのFirebase Auth UID

**フィールド:**

- **id**: `string` - フレンドのユーザーID
- **name**: `string` - フレンドの表示名（アカウント名）
- **email**: `string` - フレンドのメールアドレス（画面には表示しない）
- **createdAt**: `timestamp` - フレンド登録日時
- **nickname**: `string`（任意） - 自分がそのフレンドに付けたあだ名。未設定ならフィールド自体が無い

**あだ名（nickname）は本人だけの情報:**
- このサブコレクションは `firestore.rules` の `users/{userId}/{collection}/{rest=**}` により本人しか読み書きできない。相手の画面は相手自身の `users/{相手}/friends/{自分}` を読むので、自分が付けたあだ名は相手にも他のユーザーにも見えない
- クライアント（`FriendController.setFriendNickname`）が自分のドキュメントだけを `update` する。空文字で保存すると `FieldValue.delete()` でフィールドを消す
- Cloud Functions は `acceptFriendRequest` でドキュメントを作るときに1度書くだけで、あとから上書きしない（フレンド削除でドキュメントごと消えるため、削除して再登録するとあだ名も消える）
- サーバーには送らない。AI の生成文や、相手にも保存される相性診断の結果に混ざらないよう、画面の表示にだけ使う

---

### `users/{userId}/askHistory`

**用途**: 「フレンドのことを聞く」機能の質問履歴。`askAboutFriend` Cloud Function が質問成功時に書き込む
**ドキュメントID**: 自動生成

**フィールド:**

- **friendId**: `string` - 質問対象のフレンドのユーザーID
- **friendName**: `string` - フレンドの表示名（書き込み時点の名前）
- **question**: `string` - 質問内容（最大100文字）
- **recommendation**: `string` - フレンドの性格から導き出した具体的なおすすめ（60文字以内）
- **conversation**: `array<map>` - キャラクター会話（4〜5ターン）
  - **isMyCharacter**: `boolean` - 自分のキャラクターの発言かどうか
  - **text**: `string` - セリフ
- **createdAt**: `timestamp` - 質問日時

**アクセス権限**: ユーザー自身のみ読み書き可（Cloud Function 経由での書き込み）

**インデックス:**
- `createdAt` (DESC)（Flutter: `askHistoryProvider` が最新50件を取得）

**備考:**
- 結果は自分の `askHistory` にのみ保存される。フレンド側からは参照できない（プライベート）
- フレンドを削除しても `askHistory` は削除されない
- 無料ユーザーの利用制限（1日1回）は Flutter の `AskFriendLimitManager`（SharedPreferences）で管理しており、Firestoreへの書き込みは行わない

---

### `users/{userId}/dailyMissions`

**用途**: デイリーミッションの進捗・達成状況を管理
**ドキュメントID**: `YYYY-MM-DD`（当日の日付文字列）

**フィールド:**

- **loginDone**: `boolean` - ログインミッション達成フラグ
- **chatCount**: `number` - 当日のチャット送信回数（上限6でカウント停止）
- **diaryRead**: `boolean` - 日記を開いたフラグ
- **allCompleted**: `boolean` - 全4ミッション達成フラグ。読み込み時は `loginDone && chatCount >= 6 && diaryRead` から再計算する（Firestoreの保存値は参照しない）
- **completedAt**: `timestamp?` - 全達成した日時

**書き込みタイミング:**
- `loginDone`: アプリ初回起動時（`_checkAndShowDailyMission`）
- `chatCount`: チャット送信成功後（`incrementChat()`）。chat6Done（chatCount >= 6）達成後はカウント停止
- `diaryRead`: デイリーミッションシートから日記を開いた時（`markDiaryRead()`）

**ミッション定義:**
| キー | 説明 | 達成条件 |
|------|------|--------|
| login | ログイン | 当日初回アプリ起動時に自動達成 |
| chat2 | チャットを2回する | chatCount >= 2 |
| chat6 | チャットを6回する | chatCount >= 6 |
| diary | 日記を確認する | デイリーミッションシートから日記を開く |

**関連ファイル:**
- `flutter/lib/data/models/daily_mission_model.dart`
- `flutter/lib/data/datasources/remote/daily_mission_datasource.dart`
- `flutter/lib/presentation/providers/daily_mission_provider.dart`
- `flutter/lib/presentation/widgets/daily_mission_sheet.dart`

---

### `users/{userId}/friendNotifications`

**用途**: フレンドが自分との相性診断を実行したことを通知するドキュメントを保管。フレンドタブの未読バッジ表示に使用
**ドキュメントID**: 通知を送ったフレンドのユーザーID

**フィールド:**

- **type**: `string` - 通知種別（現在は `"compatibility"` 固定）
- **isRead**: `boolean` - 既読フラグ（`false` = 未読。バッジ対象）
- **createdAt**: `timestamp` - 通知作成日時

**アクセス権限**: ユーザー自身のみ読み書き可

**備考:**
- `unreadCompatibilityCountProvider` が `type == "compatibility" && isRead == false` の件数をリアルタイム購読し、`friendTabBadgeCountProvider` に加算してタブバッジを表示する
- 書き込みは `diagnoseCompatibility` Cloud Function のミラーセーブ時に実行（設計済み）

---

### `users/{userId}/settings`

**用途**: ユーザーのアプリ設定（クロスデバイス・クロスプラットフォーム同期）
**ドキュメントID**: 設定種別固定

### `users/{userId}/announcementState`

**用途**: 運営からのお知らせの、このユーザーの記録（機種変更しても残るよう端末ではなくユーザーごと）。仕様は [お知らせ機能仕様書](../functions/お知らせ機能仕様書.md)
**ドキュメントID**: `current` 固定

- **readIds**: `array<string>` - 読んだお知らせのID（古い順・最大100件）。一覧の「NEW／既読」とメールのマークの未読の数に使う
- **popupSeenAt**: `timestamp` - ここまでに出たポップアップは見た（最後に出したお知らせの `createdAt`）。これより後に出た「開いたときに表示」のお知らせだけポップアップにする

**アクセス権限**: 本人のみ（「上記以外の `users/{userId}/**`」のルール）

---

### `users/{userId}/diary`

> **⚠️ 注意**: このコレクションは旧設計のパスです。実際の日記データはキャラクターごとに管理されており、`users/{userId}/characters/{characterId}/diary` に保存されています。詳細は上記の characters サブコレクションを参照してください。

---

### `users/{userId}/subscription`

**ドキュメントID**: `current` (固定)
**用途**: サブスクリプション情報

**フィールド:**

- **status**: `string` - ステータス（"active", "cancelled", "expired", "free"）
- **plan**: `string` - プラン名（"free", "premium"）
- **payment_method**: `string` - 支払い方法（"app_store" = iOS / "google_play" = Android / "unknown"）
- **auto_renewal**: `boolean` - 自動更新フラグ
- **start_date**: `timestamp` - 開始日
- **end_date**: `timestamp | null` - 終了日
- **updated_at**: `timestamp` - 更新日時
- **product_id**: `string` - 商品ID（`com.character.premium.monthly`）※レシート検証時に書き込み

iOS（`validateAppStoreReceipt`）のみ書き込むフィールド:

- **transaction_id**: `string` - トランザクションID
- **original_transaction_id**: `string` - 初回トランザクションID

Android（`validateGooglePlayReceipt`）のみ書き込むフィールド:

- **purchase_token**: `string` - Google Play の購入トークン（Play Developer API での再検証・RTDN の持ち主探しに使用）
- **google_play_state**: `string` - Google の `subscriptionState`（例 `SUBSCRIPTION_STATE_ACTIVE`）。返金・取り消しは `VOIDED`。`validateGooglePlayReceipt`・`googlePlayNotification`・`checkSubscriptionStatus` が書き込む

> 書き込みはサーバー（レシート検証・`appleServerNotification`・`googlePlayNotification`・`checkSubscriptionStatus`）だけ。`firestore.rules` で本人は読み取りだけ（作成・更新・削除は不可）。運営が手動で付与したアカウントは `end_date` がなく、無期限のプレミアムとして扱われる。詳細は [サブスクリプション仕様書](../architecture/サブスクリプション仕様書.md) を参照。

**インデックス:**
- コレクショングループ `subscription`: `status` (ASC) + `end_date` (ASC)（`checkSubscriptionStatus` が期限切れの有効なサブスクを探す）
- コレクショングループ `subscription` の単一フィールド索引（`firestore.indexes.json` の `fieldOverrides`）: `purchase_token`（`googlePlayNotification`・`validateGooglePlayReceipt` が持ち主を探す）、`transaction_id`・`original_transaction_id`（`appleServerNotification` が持ち主を探す）

---

## `CharacterDetailsTemplate`

**用途**: 性格ごとのキャラクター属性テンプレート（全ユーザー共有・キャッシュ用）
**ドキュメントID**: `personalityKey`（`Big5Analysis` と同じ形式。例: `O3_C4_E2_A5_N1_female`）

**フィールド:**

- **personality_key**: `string` - 性格タイプのキー
- **attributes**: `map` - キャラクター属性20項目（得意・好き9項目・苦手・注意10項目・`favorite_entertainment_genre`）と、各属性の理由 `<キー>_reason`。項目の一覧は `details/current` を参照
- **dreams**: `array<string>` - 夢の候補5個
- **dream_reasons**: `array<string>` - 夢の候補ごとの理由（`dreams` と同じ並び）
- **model**: `string` - 生成に使用したモデル（`gpt-4o-2024-11-20`）
- **updated_at**: `timestamp` - 更新日時

**共有できる理由**: `characterDetails` プロンプトの入力は「四捨五入したBIG5 5値 + 性別」だけで、これは `personalityKey` と1対1に対応する。同じキーなら送信されるプロンプトが文字列レベルで一致するため、結果を使い回せる。

**アクセス権限**: Cloud Function 専用（`firestore.rules` でクライアントからの読み書きを禁止）。各ユーザーには `details/current` と `dream/current` にコピーされる。

---

## `Big5Analysis`

**用途**: BIG5性格診断の解析結果を保存（共有・キャッシュ用）
**ドキュメントID**: `O{openness}_C{conscientiousness}_E{extraversion}_A{agreeableness}_N{neuroticism}_{gender}`
（各スコアは `Math.round()` で整数化した値。`{gender}` は `"男性"` / `"女性"` / `"neutral"`。例: `O3_C4_E2_A5_N1_女性`）

**フィールド:**

- **personality_key**: `string` - 性格タイプのキー
- **gender**: `string` - 性別（"男性", "女性", "neutral"）
- **last_updated**: `timestamp` - 最終更新日時
- **big5_scores**: `map` - BIG5スコア
  - **openness**: `number` (1-5) - 開放性
  - **conscientiousness**: `number` (1-5) - 誠実性
  - **extraversion**: `number` (1-5) - 外向性
  - **agreeableness**: `number` (1-5) - 協調性
  - **neuroticism**: `number` (1-5) - 神経症傾向
- **analysis_20**: `map` - 20問完了時の基本分析
  - **career**: `map` - キャリア分析
    - **personality_type**: `string` - 性格タイプ名
    - **key_points**: `array<string>` - 要点（3項目）
    - **detailed_text**: `string` - 詳細テキスト
  - **romance**: `map` - 恋愛分析
  - **stress**: `map` - ストレス分析
- **analysis_50**: `map` - 50問完了時の詳細分析
  - **career**: `map` - キャリア分析
  - **romance**: `map` - 恋愛分析
  - **stress**: `map` - ストレス分析
  - **learning**: `map` - 学習分析
  - **decision**: `map` - 意思決定分析
- **analysis_100**: `map` - 100問完了時の総合分析
  - **career**: `map` - キャリア分析
  - **romance**: `map` - 恋愛分析
  - **stress**: `map` - ストレス分析
  - **learning**: `map` - 学習分析
  - **decision**: `map` - 意思決定分析

**アクセス権限**: 認証済みユーザーは読み取り可、書き込みは不可（Cloud Functionのみ）

---

## `PersonalityStatsMetadata`

**用途**: 性格タイプの統計情報を集計
**ドキュメントID**: `summary` (固定)

**フィールド:**

- **total_completed_users**: `number` - 性格診断完了（`personalityKey` 設定済み）の性格数。Firebase Authentication の全ユーザー数とは異なる（スプレッドシート表示名: 「総性格数（診断完了）」）
- **unique_personality_types**: `number` - ユニークな性格タイプ数
- **gender_distribution**: `map` - 性別分布
  - **female**: `number` - 女性（`personalityKey` が `_女性` 末尾）
  - **male**: `number` - 男性（`personalityKey` が `_男性` 末尾）
  - **neutral**: `number` - 未設定
- **personality_counts**: `map` - 各性格タイプの人数
  - **{personalityKey}**: `number` - 各性格タイプの人数（例: `"O3_C4_E2_A5_N1_女性": 3`）
- **element_counts**: `map` - 元素ごとの人数
  - **{element}**: `number` - 元素名（炎/風/雷/光/水/土/氷/闇/無）ごとの人数
- **type_name_counts**: `map` - タイプ名ごとの人数
  - **{typeName}**: `number` - タイプ名（例: `"場を沸かす炎タイプ"`, `"独り燃える炎タイプ"`）ごとの人数
- **personality_details**: `map` - `personalityKey` ごとの詳細情報
  - **{personalityKey}**: `map`
    - **element**: `string` - 元素（例: `"炎"`）
    - **typeName**: `string` - タイプ名（例: `"場を沸かす炎タイプ"`）
    - **count**: `number` - 人数

**データソース**: 運営ダッシュボードの collector（reels-bot の `src/metrics/sources/darias_users.py` の `personality()`）が、毎朝6時と「今すぐ集計」のときに `collectionGroup("details")` で全キャラクターの `details/current` を走査して上書きする。`element`/`typeName` が保存されていない文書は `axisScores` から計算して補完（`axisCalculator.js` と同じ境界）。

**アクセス権限**: クライアントからは読み書きとも不可（`firestore.rules` に個別のルールが無く、末尾の全拒否に当たる）。読むのは Cloud Function（`generateSixPersonMeeting` の `calculateStatsFromAnalysis`。`total_completed_users` と `personality_counts` を使う）だけ

---

## `shared_meetings`

**用途**: 自分会議の本体。会議を作るたびに1件追加する（他のユーザーとの共有・再利用はしない）。本人の `users/{userId}/characters/{characterId}/meeting_history` が `sharedMeetingId` でこの文書を指す
**ドキュメントID**: 自動生成UUID

**フィールド:**

- **personalityKey**: `string` - 性格キー（キャッシュマッチング用）
- **concernCategory**: `string` - 悩みカテゴリ（career, romance, money, health, family, future, hobby, study, moving, other）
- **createdAt**: `timestamp` - 作成日時
- **lastUsedAt**: `timestamp` - 最終利用日時
- **usageCount**: `number` - 利用回数
- **conversation**: `map` - 会議の会話内容
  - **rounds**: `array<map>` - ラウンドごとの会話
    - **roundNumber**: `number` - ラウンド番号
    - **messages**: `array<map>` - メッセージリスト
      - **characterId**: `string` - キャラクターID
      - **characterName**: `string` - キャラクター名
      - **text**: `string` - メッセージテキスト
      - **timestamp**: `string` - タイムスタンプ
  - **conclusion**: `map` - 結論
    - **summary**: `string` - サマリー
    - **recommendations**: `array<string>` - アドバイス（3項目）

    > 過去に生成されたドキュメントには `nextSteps` フィールドが残っているが、クライアント・Cloud Functions とも参照しない。
- **ratings**: `map` - 評価情報
  - **totalRatings**: `number` - 評価総数
  - **ratingSum**: `number` - 評価合計値
  - **avgRating**: `number` - 平均評価
- **statsData**: `map` - 統計データ
  - **personalityKey**: `string` - 性格タイプキー
  - **similarCount**: `number` - 類似ユーザー数
  - **totalUsers**: `number` - 総ユーザー数
  - **percentile**: `number` - パーセンタイル
  - **avgAge**: `number` - 平均年齢

**インデックス:**
- `personalityKey` (ASC) + `concernCategory` (ASC) + `usageCount` (DESC)

**アクセス権限**: 認証済みユーザーは ID を指定した単体取得のみ可（一覧取得は不可）。アプリは本人の `meeting_history` にある `sharedMeetingId` で1件ずつ読む。一覧を許可すると、全員の会議を取得でき、フレンドの `personalityKey`（`details/current` は単体取得できる）で絞り込めば誰の相談かも特定できてしまうため。書き込みは不可（Cloud Functionのみ）

---

## `contacts`

**用途**: ユーザーからのお問い合わせと、AIの内容の報告を保存
**ドキュメントID**: お問い合わせはクライアントが作る時刻の文字列、AIの内容の報告は自動ID

**フィールド:**

- **userId**: `string` - ユーザーID
- **userName**: `string` - ユーザー名
- **userEmail**: `string` - ユーザーメールアドレス
- **category**: `string` - カテゴリ（"bug", "feature", "other"など。AIの内容の報告は "aiContentReport"）
- **categoryDisplay**: `string` - カテゴリ表示名
- **subject**: `string` - 件名
- **message**: `string` - メッセージ本文
- **reportType**: `string` - AIの内容の報告のみ。対象（"chat" / "meeting" / "diary"）
- **reportReason**: `string` - AIの内容の報告のみ。理由（"offensive" / "sexual" / "harmful" / "inaccurate" / "other"）
- **reportRefId**: `string` - AIの内容の報告のみ。対象の post・`sharedMeetingId`・日記の ID
- **deviceInfo**: `map` - デバイス情報（AIの内容の報告は `appVersion` と `platform` のみ）
  - **appVersion**: `string` - アプリバージョン
  - **deviceModel**: `string` - デバイスモデル
  - **deviceName**: `string` - デバイス名
  - **iosVersion**: `string` - iOSバージョン
- **createdAt**: `timestamp` - 作成日時
- **status**: `string` - ステータス（"sent", "processing", "resolved"など）
- **userEmailSent**: `boolean` - ユーザーへの確認メール送信済みフラグ
- **adminEmailSent**: `boolean` - 管理者への通知メール送信済みフラグ
- **userEmailId**: `string` - ユーザー宛メールID
- **adminEmailId**: `string` - 管理者宛メールID
- **emailSentAt**: `timestamp` - メール送信日時

**アクセス権限**: 認証済みユーザーは作成可、読み取り・更新・削除は不可

---

## `system`

**用途**: アプリケーション全体の設定を格納
**ドキュメントID**: 任意（例: `config`, `settings`）

#### `system/app_version`

最低限必要なアプリのバージョン。運営者が Firebase Console で書く（アプリからは書けない）。

- **minVersion**: `map`
  - **ios**: `string` - iOS の最低バージョン（例 `'3.15.0'`）
  - **android**: `string` - Android の最低バージョン
- **latestVersion**: `string` - ストアに出ている最新のバージョン（例 `'3.15.0'`）。入っているときだけ、古い版（`appVersion` を送らない版）の人にチャットでアップデートを案内する（`src/utils/updateNotice.js`）。新しい版の公開を確認してから入れる

アプリ（`force_update_gate.dart` の `ForceUpdateGate`）は起動時とアプリに戻ってきたときに読み、自分のバージョンが下回っていたら閉じられない「新しいバージョンが出ています」画面を出す（ボタンはストアを開くだけ）。文書や値が無い・読めないとき（オフラインなど）は止めない。Web では確認しない。ログイン前でも読むため、`system` が誰でも読めることを使っている。

**アクセス権限**: 全ユーザー読み取り可、書き込みは不可（読み取り専用）

---

## `announcements`

**用途**: 運営からのお知らせ（アップデート・不具合・お知らせ）。アプリのホームのメールのマーク（バッジのバーの上・左端）の一覧に出す。仕様は [お知らせ機能仕様書](../functions/お知らせ機能仕様書.md)
**ドキュメントID**: 自動ID（運営ダッシュボードが `addDoc` で作る）

- **kind**: `string` - `info`（お知らせ）/ `update`（アップデート）/ `issue`（不具合）
- **title**: `string` - 1〜60文字
- **body**: `string` - 2000文字まで
- **visible**: `boolean` - 公開中か（false は下書き・取り下げ）
- **sendPush**: `boolean` - 公開したときにプッシュ通知も送るか
- **popup**: `boolean` - アプリを開いたときにポップアップで出すか（無ければ出さない）
- **createdAt** / **updatedAt**: `timestamp`
- **thumbnail**: `map | null` - サムネイル `{url, path}`。横3:縦1（画像は Storage の `announcements/{id}/`）
- **images**: `array<map>` - 本文の画像 `{url, path}`（6枚まで）。本文の `[画像N]` が N 枚目を指す
- **pushSentAt**: `timestamp` - 通知を送った時刻。Cloud Function `announcementPush` だけが書く。あれば二度と送らない
- **pushError**: `string` - 通知の送信に失敗したときの内容。`announcementPush` だけが書く

**索引**: `visible` 昇順 + `createdAt` 降順

**アクセス権限**: 読み取りはログインしているユーザー（`visible == true` のものだけ。一覧は `where('visible','==',true)` が必須）と運営者（全部）。作成・更新・削除は運営者だけ（項目・種類・文字数・型を確かめ、`pushSentAt`・`pushError` は変えられない）

---

## `compatibilityCache`

**用途**: 相性診断のカテゴリ別 AI 生成結果をキャッシュ。同じ BIG5 スコアの組み合わせ × カテゴリに対して再生成を省略する
**ドキュメントID**: `{big5Fingerprint1}|{big5Fingerprint2}_{category}`（例: `o2c3e4a3n2|o3c4e3a4n2_friendship`）

**キーの生成ルール:**
- BIG5指紋形式: `o{O}c{C}e{E}a{A}n{N}`（各スコア1〜5）
- 2人の指紋をアルファベット順でソートして `|` で連結
- キャッシュは双方向で共有される（A↔B と B↔A は同じキャッシュ）

**フィールド:**

- **comment**: `string` - 相性コメント（30文字以内）
- **advice**: `string` - アドバイス（60文字以内）
- **conversation**: `array<map>` - キャラクター会話
  - **isMyCharacter**: `boolean` - 元の生成時に「自分キャラ」だったかどうか（キャッシュ再利用時は needsFlip で反転）
  - **text**: `string` - セリフ
- **big5Key**: `string` - キャッシュキー自身（冗長だが参照用）
- **createdAt**: `timestamp` - キャッシュ生成日時

**備考:**
- `diagnoseCompatibility` Cloud Function のみが書き込む（クライアントからの直接アクセス不可）
- キャッシュヒット時は `isMyCharacter` を `needsFlip` フラグで反転してから返す
- カテゴリ別（4カテゴリ）にそれぞれ独立してキャッシュされる
- 理論上のキャッシュ数: 5^10 × 4カテゴリ / 2（対称性） = 約3,900万通り（BIG5の組み合わせ爆発のため実質ヒット率は低い）

**アクセス権限**: 書き込みは Cloud Function のみ

---

## データフロー

```
ユーザー登録
    ↓
users コレクションに作成
    ↓
性格診断開始（「性格診断して」）
    ↓
big5Progress/current に進捗記録
    ↓
20問完了 → Big5Analysis に基本分析を保存
         → details に confirmedBig5Scores を更新
    ↓
50問完了 → Big5Analysis に詳細分析を保存
    ↓
100問完了 → Big5Analysis に総合分析を保存
         → PersonalityStatsMetadata を更新
         → sixPersonalities を事前計算
    ↓
6人会議利用
    ↓
shared_meetings でキャッシュ検索
    ↓
キャッシュヒット → 再利用、meeting_history に記録
キャッシュミス → 新規生成、shared_meetings に保存、meeting_history に記録
```

---

## データモデルの相互関係

```
users/{userId}
├── characters/{characterId}
│   ├── details/current
│   │   ├── confirmedBig5Scores
│   │   ├── personalityKey → Big5Analysis/{key} 参照
│   │   ├── sixPersonalities[]
│   │   ├── axisScores {}          ← バッジ診断の点数から計算（各弾がそろったとき・答え直し後に更新）
│   │   ├── element                ← 元素タイプ
│   │   ├── typeName               ← タイプ名
│   │   ├── convertedBig5Scores {} ← 軸スコアから変換したBIG5
│   │   ├── axisUpdatedAt
│   │   ├── axisGeneratedAt        ← 初回診断時に generateCharacterDetails を実行
│   │   └── （属性10項目）         ← CharacterDetailsTemplate/{key} から複製
│   ├── dream/current              ← 夢（本人限定。details と違い他ユーザーは読めない）
│   │   ├── dream                  ← 現在採用中の夢（再生成で上書きしない）
│   │   ├── dreamOptions []        ← 候補5個
│   │   ├── dreamSource            ← "user" / "ai"
│   │   └── pendingDreamProposal   ← 新候補ができたことを示すフラグ
│   ├── memory/current             ← 覚えていること（本人限定。generateDiary が書く）
│   │   ├── items []               ← {text, date} 最大10件・新しい順
│   │   ├── opener                 ← 翌朝の問いかけ
│   │   └── openerDate             ← opener を出す日（JST）
│   ├── big5Progress/current
│   ├── posts/{docId}
│   ├── meeting_history/{docId}
│   │   └── sharedMeetingId → shared_meetings/{id} 参照
│   ├── personalityHistory/{docId} ← 性格タイプの変動履歴（element / typeName / gender / growthLevel / growthStage）
│   └── diary/{docId}
│       ├── [従来型] content
│       └── [アクティビティ型] diary_type / facts[] / ai_comment
├── personalityBadges/current       ← バッジ診断の状態（書き込みは Cloud Function だけ）
│   ├── slots {} / assigned {} / askedQuestionIds []
│   ├── retake / active
│   └── round1CompletedAt / round2CompletedAt
├── personalitySignals/{docId}      ← 既存ユーザーにだけ残る。性格のリセットで削除する以外は使わない
├── personalityMeta/current         ← タイプ変化通知・初回夢選択・相性診断の解放のフラグ
│   ├── （タイプ変化時のみ）pendingTypeChangeNotification / newElement / newTypeName
│   └── （初めて幼少期に上がったとき）pendingFirstDreamSelection / firstDreamReadyAt / pendingCompatibilityUnlock
├── subscription/current
├── friends/{friendUserId}                  ← 新規（2026-04-17）フレンド共有設定
├── incomingRequests/{fromUserId}           ← 新規（2026-04-17）受信フレンド申請
├── outgoingRequests/{toUserId}             ← 新規（2026-04-17）送信フレンド申請
├── compatibilityResults/{friendUserId}     ← 新規（2026-04-17）相性診断結果
│   ├── scores {}
│   ├── unlockedCategories []
│   └── {category}: { comment, advice, conversation[], big5Key, createdAt }
├── askHistory/{docId}                      ← 新規（2026-05-10）フレンドのことを聞く履歴
│   ├── friendId / friendName / question
│   ├── recommendation
│   ├── conversation []
│   └── createdAt
├── friendNotifications/{friendId}          ← 相性診断通知（バッジ用）
│   ├── type ("compatibility")
│   ├── isRead
│   └── createdAt
└── diary/{docId}

shared_meetings/{id}
├── conversation
│   ├── rounds[]
│   │   └── messages[]
│   └── conclusion
├── statsData
├── ratings
└── personalityKey → Big5Analysis/{key} 参照

PersonalityStatsMetadata/summary
└── personality_counts {}

Big5Analysis/{personalityKey}
├── big5_scores {}
├── analysis_20 {}
├── analysis_50 {}
└── analysis_100 {}
```

---

## `admin_metrics`

**用途**: 運営ダッシュボード（https://darias-dashboard.web.app）に出す数字。reels-bot の collector が毎朝6時と「今すぐ集計」のときに書く。仕様は [運営ダッシュボード仕様書](../architecture/運営ダッシュボード仕様書.md)
**保存するもの**: 人数・回数・投稿の成績だけ。メールアドレス・名前・会話や日記の中身は入れない

| ドキュメント | 内容 |
|---|---|
| `latest` | `startedAt` / `finishedAt`: `timestamp`、`status`: `"running"` / `"done"`、`trigger`: `"schedule"` / `"manual"`、`sources`: `map`（収集元 → `"ok"` / `"error"`）、`errors`: `map`（収集元 → エラー文） |
| `summary` | `playTracks`: `array<{track, name, versionCodes, status, userFraction}>`（Google Play の配信状況）、`playReviews`: `array<{reviewId, rating, body, createdDate, appVersion, language}>`（Google Play のレビュー・新しい順に最大300件）、`funnel7` / `funnel30` / `funnel90` / `funnelAll`: `array<{label, users}>`、`activeUnique`: `map`（`7` / `7prev` / `30` / `30prev` / `90` / `90prev` / `all` → 期間内に使った人数・重複なし）、`weekly`: `array<{week, newUsers, activeUsers}>`、`paywallSources`: `map`、`reviews`: `array<{rating, title, body, createdDate, territory}>`（新しい順に最大300件）、`instagramPosts` / `threadsPosts`: `array`（新しい60件／120件の成績）、`signupsByMonth`: `map`（`YYYY-MM` → 件数）、`updatedAt` |
| `daily/days/{YYYY-MM-DD}` | `date`、`appStore`: `{engagement, downloads, purchases}`（それぞれ `{total, byType, bySource}`）、`ga4`: `{newUsers, activeUsers, sessions}`（日本のみ）、`admob`: `{earningsJPY, impressions, clicks, adRequests, matchedRequests}`、`instagram`: `{followers, mediaCount, yesterday}`、`threads`: `{followers, yesterday}`、`meetings`: `{count, users}`（その日に作られた自分会議の件数と人数・運営者を除く）、`googlePlay`: `{crashRate, anrRate, users, userInstalls, userUninstalls, deviceInstalls, activeDevices}` |
| `personality/days/{YYYY-MM-DD}` | `date`、`totalCharacters`、`uniqueTypes`、`elements`（「未確定」を含む）、`typeNames`、`gender`、`growthStages`（`baby` / `baby_provisional` / `child` / `youth` / `adult`。growthLevel で数え、無い人は growthStage から換算）、`badgeBuckets`（`0` / `1-4` / `5-9` / `10-14` / `15-19` / `20`） |
| `state` | `ascProcessed`: `array<string>`（読み込み済みの App Store レポート `キー:処理日`）、`admobBackfilled`: `bool` |

日別の文書は収集元ごとに merge で書く（ある日に取得に失敗した収集元の過去の値は消えない）。

**アクセス権限**: 読み取りは運営者のアカウントだけ。書き込みはクライアントから不可

---

## セキュリティルール要約

| コレクション | 読み取り | 書き込み |
|-------------|---------|---------|
| `users/{userId}` | 認証ユーザー（単体取得のみ） | 本人のみ（`subscriptionStatus` は変更不可。`growthLevel`・`growthStage` は0にしか書けない） |
| `users/{userId}/characters/{characterId}/details/{detailId}` | 認証ユーザー（単体取得のみ） | 本人のみ |
| `users/{userId}/personalityBadges/**` | 本人のみ | 本人は削除のみ。作成・更新は Cloud Functionのみ |
| 上記以外の `users/{userId}/**` | 本人のみ | 本人のみ |
| `Big5Analysis` | 認証ユーザー | Cloud Functionのみ |
| `PersonalityStatsMetadata` | 不可（CF経由のみ） | 運営ダッシュボードの collector（Admin SDK）のみ |
| `shared_meetings` | 認証ユーザー（単体取得のみ） | Cloud Functionのみ |
| `contacts` | 不可 | 認証ユーザー（作成のみ） |
| `system` | 全員 | 不可 |
| `announcements` | 認証ユーザー（公開中のものだけ）・運営者（全部） | 運営者のアカウントだけ（`pushSentAt`・`pushError` は Cloud Function だけ） |
| `compatibilityCache` | 不可（CF経由のみ） | Cloud Functionのみ |
| `admin_metrics/**` | 運営者のアカウント（`kaosud@gmail.com` の UID）だけ | 不可（reels-bot の collector が Admin SDK で書く） |

---

**最終更新**: 2026-10-10（`shared_meetings` を単体取得のみにした。運営ダッシュボードの `admin_metrics` を追加。`PersonalityStatsMetadata` を collector が書くようにした。`PersonalityStatsMetadata` のアクセス権限を rules の実態（クライアント不可）に合わせた）
**前回更新**: 2026-10-07（性格の判定をバッジ診断に合わせ、`personalityBadges/current` を追加。`growthStage`・軸スコア・性格履歴・`personalityMeta` の記述と rules を更新）
**前回更新**: 2026-05-30（`ad_analytics` コレクション削除（デッドコード）；`PersonalityStatsMetadata` に `element_counts`・`type_name_counts`・`personality_details` フィールドを追加；`total_completed_users` の意味を明記）
**前回更新**: 2026-05-10（`askHistory` サブコレクション追加（「フレンドのことを聞く」履歴）；`friendNotifications` サブコレクションのスキーマ記載追加；データモデル図を更新）
**前回更新**: 2026-05-02（`users/{userId}.lastLoginAt` フィールド追加；`posts.analysis_result` の max_tokens 記述を削除）  
**前回更新**: 2026-04-19（オンボーディングスライド機能追加: `users/{userId}.hasSeenOnboardingSlides` フィールド追加；`hasCompletedOnboarding` の用途を明確化）  
**前々回更新**: 2026-04-17（フレンド予定共有機能追加: `users/{userId}/friends`・`incomingRequests`・`outgoingRequests` サブコレクション、`settings/calendarSettings` 追加、`schedules`/`tags` に `isPublic` フィールド追加；相性診断機能追加: `users/{userId}/compatibilityResults` サブコレクション、トップレベル `compatibilityCache` コレクション追加）
**作成者**: Claude Code

#### `passwordResetRequests/{メールアドレスのSHA-256}`（トップレベル）

**用途**: パスワード再設定メール（Cloud Function `sendPasswordResetMail`）の送信回数の制限。同じアドレスへ60秒に1通・24時間で5通まで

- **sentAt**: `array<number>` - 直近24時間の送信時刻（ミリ秒）
- 読み書きは Cloud Function（Admin SDK）だけ。クライアントからは `firestore.rules` の既定の拒否でアクセスできない
- メールアドレスそのものは保存しない（ハッシュをキーにする）
