# Cloud Functions 仕様書

> DARIAS バックエンドの Cloud Functions 一覧と構成

**最終更新日**: 2026-12-10（`startBadgeQuestion` に1問だけの答え直しの `slotKey` を追加。返答の `badge.earned` に段階 `tier` を追加。使っていなかった公開の `generateBig5Analysis` を削除し、性格解析は `analysis_100` だけを作る（AI1回）。性別の比較を `src/utils/gender.js` に一本化（保存されている「男性」「女性」を英語と比べていて、男性の性格解析が女性として書かれていた・チャットと日記で全員が中性扱いだった））。2026-12-06（運営からのお知らせの通知 `announcementPush`（Firestore トリガー）を追加）。2026-11-30（成長5段階: `generateCharacterReply` に `appVersion` を追加し、送らない古い版には返答でアップデートを1日1回案内する。性格の計算は成長段階が上がったとき。`diagnoseCompatibility` は両者が幼少期（`growthLevel` 2）以上かを確かめる）。2026-11-27（「サブスクリプション管理」の経路を現在の Flutter の実装に合わせた）。2026-11-04（`generateCharacterReply`・`generateDiary`・`generateSixPersonMeeting` のプレミアム判定をサーバーの `isPremiumUser`（`src/utils/subscription.js`）に一本化し、アプリから送られる `isPremium` を使わないようにした。Google Play の通知（RTDN）を受ける `googlePlayNotification`（Pub/Sub）を追加。Google Play API を `subscriptionsv2` に変更。`checkSubscriptionStatus` は Google Play の分を Google に問い合わせて自動更新を反映する。Google Play API の認証を `darias-play` へのなりすましに変更（`src/utils/googlePlay.js`）。2026-10-26: `checkSubscriptionStatus` はユーザー文書がない場合にサブスクリプション側だけ更新する。2026-10-10: 性格タイプ統計 `PersonalityStatsMetadata` の集計は運営ダッシュボードの collector が行う。2026-10-08: パスワード再設定メールを送る `sendPasswordResetMail` を追加。2026-10-07: バッジ診断の `startBadgeQuestion` を追加。`classifyAndExtract` を分類だけにし、`generateCharacterReply` の採点と `badge` を追記。`answerAppQuestion` のアプリガイドを現在の画面・バッジ診断に合わせた）
**ランタイム**: Node.js 22
**関数数**: 29

---

## 目次

1. [アーキテクチャ概要](#アーキテクチャ概要)
2. [関数一覧（詳細）](#関数一覧詳細)
3. [通知タップ時の遷移](#通知タップ時の遷移)
4. [ファイル構成](#ファイル構成)
5. [依存パッケージ](#依存パッケージ)
6. [環境変数・シークレット](#環境変数シークレット)
7. [設計パターン](#設計パターン)

---

## アーキテクチャ概要

```
クライアント (iOS / Flutter / Web)
        │
        ▼
┌──────────────────────────────────────────────┐
│           Cloud Functions (Node.js 22)        │
│                                               │
│  ┌─────────────┐  ┌────────────────────────┐ │
│  │ onCall (14)  │  │ onSchedule (3)         │ │
│  │ クライアント  │  │ 定期バッチ処理          │ │
│  │ から直接呼出  │  │ (日次/月次/年次)        │ │
│  └──────┬──────┘  └───────────┬────────────┘ │
│         │                      │              │
│  ┌──────┴──────┐  ┌──────────┴────────────┐ │
│  │ onRequest(2)│  │ onDocumentCreated (2)  │ │
│  │ HTTP直接    │  │ Firestore書込トリガー   │ │
│  └──────┬──────┘  └───────────┬────────────┘ │
│         │                      │              │
└─────────┼──────────────────────┼──────────────┘
          │                      │
          ▼                      ▼
┌──────────────────────────────────────────────┐
│  Firebase / 外部サービス                       │
│  ┌──────────┐ ┌────────┐ ┌────────────────┐ │
│  │ Firestore │ │Storage │ │ OpenAI API     │ │
│  └──────────┘ └────────┘ └────────────────┘ │
│  ┌──────────┐ ┌────────┐ ┌────────────────┐ │
│  │  Auth    │ │ Gmail  │ │ Apple/Google   │ │
│  │         │ │ SMTP   │ │ Store API      │ │
│  └──────────┘ └────────┘ └────────────────┘ │
│  ┌──────────────────────────────────────┐    │
│  │ Google Cloud Text-to-Speech API      │    │
│  └──────────────────────────────────────┘    │
└──────────────────────────────────────────────┘
```

---

## 関数一覧（詳細）

### HTTP Callable (`onCall`) - 18 関数

クライアントから Firebase SDK 経由で呼び出す。認証コンテキスト付き。

**共通セキュリティ仕様（全 onCall 関数）:**
- `request.auth` が null の場合は `unauthenticated` エラーを返す（未認証リクエストを全てブロック）
- 以下の関数は追加で `request.auth.uid === data.userId` を検証し、不一致の場合は `permission-denied` エラーを返す: `generateCharacterReply`, `answerAppQuestion`, `diagnoseCompatibility`, `askAboutFriend`

#### 1. `generateCharacterReply`
- **ソース**: `const/generateCharacterReply.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: チャットメッセージを受け取り、内容に応じて複数の処理を振り分けてAI返答を生成する。バッジ診断の質問に答えている間は、返答を作る前に回答を採点する
- **リソース**: memory `1GiB` / timeout `300秒`
- **リージョン**: `asia-northeast1`
- **secrets**: `OPENAI_API_KEY`
- **その他**: `minInstances: 0`, `enforceAppCheck: true`

**入力パラメータ:**

| パラメータ | 型 | 説明 |
|-----------|-----|------|
| `characterId` | `string` | キャラクターID |
| `userMessage` | `string` | ユーザーのメッセージ（400文字まで処理。超える場合も文の途中では切らず、直前の `。！？` までで打ち切る） |
| `userId` | `string` | Firebase Auth UID |
| （`isPremium`） | — | 送られても使わない。モデル選択はサーバーが `isPremiumUser(userId)`（`subscription/current`）で判定する |
| `chatHistory` | `array<{userMessage, aiResponse}>` | 直近2件の会話履歴 |
| `meetingContext` | `string` (optional) | 直近30日以内の会議結論（`"相談:xxx / 結論:yyy"` 形式）。チャットの文脈として使用 [Case 4] |
| `appVersion` | `string` (optional) | アプリのバージョン（20文字で切る）。3.15.0 以降のアプリが送る。送ってこない呼び出しは古い版とみなし、`reply` の最後に空行と「ところで、アプリの新しいバージョンが出てるみたい。ストアからアップデートしてみてね」を1日1回（`users/{uid}.updateNoticeAt` から24時間）添える（`src/utils/updateNotice.js`） |

**返却値:**

| フィールド | 型 | 説明 |
|-----------|-----|------|
| `reply` | `string` | AI返答テキスト |
| `voiceUrl` | `string` | 常に `""`（音声はユーザーがスピーカーボタンを押した際に `generateVoice` で別途生成） |
| `emotion` | `string` | 通常チャットのみ感情値を返す。`"" / "_smile" / "_angry" / "_cry" / "_sleep"` |
| `badge` | `map \| null` | バッジ診断の質問に答えている間だけ返す（それ以外は `null`）。`{earned, nextQuestion, diagnosed}`。形は [チャット機能仕様書のバッジの質問中の返答](チャット機能仕様書.md#バッジの質問中の返答) を参照 |
| `isBig5Question` | `boolean` | **レガシー** BIG5回答モード中かどうか |
| `questionId` / `questionText` / `progress` | `string` | **レガシー** BIG5質問モード時のみ。`questionText` は質問文のみ（選択肢テキストは含まない） |
| `big5Completed` / `newScores` | - | **レガシー** 100問完了時のみ |

**処理の振り分けロジック（優先順）:**

1. **バッジ診断の回答中**（`personalityBadges/current.active` がある）→ 返答の前に `badgeStore.js` の `handleAnswer` が回答を採点し（`badgeScoring.js`、gpt-4o-mini）、足りない点を聞き返す・締める・普段の会話に戻すの指示を返答のプロンプトに渡す。回答中は無意味な入力の判定より先に行う
2. **無意味な入力検出** → フォールバック返答を返す（3文字未満・記号のみ・繰り返し文字等）
3. **通常チャット** → OpenAI でキャラクター返答を生成し `posts` コレクションに保存

> **レガシーBIG5 100問診断（後方互換性のため維持）:**
> - BIG5診断トリガー (`性格診断して` / `性格解析して`) → 次の質問を `questionText` フィールドで返し `big5Progress` を更新
> - BIG5回答 (1-5の数字 かつ `currentQuestion` が存在) → 回答を記録し段階完了処理（OpenAI呼び出しなし）
>
> ※ 現在の性格解析はバッジ診断（質問への回答をAIが軸ごとに採点する方式）で行う。普段のチャットは診断に使わない。仕組みは [性格解析仕様書のバッジ診断](性格解析仕様書.md#バッジ診断) を参照。

> **Flutter側の振り分け（Cloud Function呼び出し前）:**
> - `classifyAndExtract` が `app_qa` と判定 → `answerAppQuestion` へ
> - それ以外 → `generateCharacterReply` の通常チャットへ

**モデル選択:**
- Premium ユーザー: `gpt-4o-2024-11-20`
- Free ユーザー: `gpt-4o-mini`

**副作用（Firestore書き込み）:**
- `posts/{docId}` へチャット履歴を保存（通常チャット時のみ）
- `personalityBadges/current` を更新（バッジ診断の回答中のみ。採点できた点数・やり取り・次の質問）
- 成長段階が上がったとき（5問・10問・15問・20問）、または答え直しが終わったとき（成長段階1以上）`axisCalculator.js` の `diagnoseFromAxisScores` を実行（`details/current` の軸スコア・元素・タイプ・`convertedBig5Scores`、`users/{uid}.growthLevel`・`growthStage`、`personalityHistory`、初回は `generateCharacterDetails`。初めて幼少期に上がったときは `personalityMeta/current.pendingFirstDreamSelection`・`pendingCompatibilityUnlock`）
- 古い版（`appVersion` なし）にアップデートを案内したとき `users/{uid}.updateNoticeAt` を更新
- `big5Progress/current` を更新（レガシーBIG5回答・トリガー時）
- `details/current` の `confirmedBig5Scores`, `analysis_level`, `sixPersonalities` を更新（レガシーBIG5 100問完了時）
- `PersonalityStatsMetadata` を更新（レガシーBIG5 100問完了時・バックグラウンド）

#### 2. `classifyAndExtract`
- **ソース**: `const/classifyAndExtract.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: チャット入力メッセージを AI（gpt-4o-mini）で `app_qa` / `chat` に分類する。全チャット送信時に必ず呼び出される振り分けゲートウェイ。性格の判定には関わらない
- **リソース**: memory `256MiB` / timeout `60秒`
- **リージョン**: `asia-northeast1`
- **secrets**: `OPENAI_API_KEY`
- **その他**: `minInstances: 0`, `enforceAppCheck: true`
- **モデル**: `gpt-4o-mini`（temperature は指定せず既定値）

**入力パラメータ:**

| パラメータ | 型 | 説明 |
|-----------|-----|------|
| `userMessage` | `string` | ユーザーが入力したメッセージ（Cloud Function 側で **100文字** に切り詰め） |

**返却値（分類別）:**

```javascript
// app_qa（アプリの使い方の質問）
{ "type": "app_qa" }

// chat（通常の会話）
{ "type": "chat" }
```

**分類の優先順位と判定基準:**

| 分類 | 判定基準 |
|------|---------|
| `app_qa` | アプリの使い方・機能に関する質問 |
| `chat` | 上記以外の会話・相談・雑談 |

**エラー時フォールバック**: `{ "type": "chat" }` を返してキャラクター返答を継続（`userMessage` が空のときは `{ "error": "Missing userMessage" }`）

**プロンプト**: `OPTIMIZED_PROMPTS.classifyAndExtract(currentDate, currentTime, userMessage)` を使用

**副作用**: なし（Firestore への書き込みはしない）

---

#### 2-2. `startBadgeQuestion`
- **ソース**: `const/startBadgeQuestion.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: バッジ診断の質問を1つ選んで出し、回答中の状態にする（ホームの最初の話題・バッジ一覧から選んだとき）
- **リソース**: memory `256MiB` / timeout `30秒`
- **リージョン**: `asia-northeast1`
- **secrets**: なし
- **その他**: `minInstances: 0`, `enforceAppCheck: true`
- **AI呼び出し**: なし

**入力パラメータ:**

| パラメータ | 型 | 説明 |
|-----------|-----|------|
| `source` | `string` | `"opener"`（ホームの最初の話題）または `"badge"`（バッジ一覧から選んだ）。それ以外は `invalid-argument` |
| `badgeKey` | `string` (optional) | `source: "badge"` のとき必須。バッジのキー（例 `r1_energy`）。`badgeQuestions.js` の `BADGES` に無ければ `invalid-argument` |
| `slotKey` | `string` (optional) | 1問だけ答え直す枠（例 `r1_energy_b`。アプリの4段階のバッジ）。`badgeKey` のバッジの枠でなければ `invalid-argument`。答えた枠なら、その1問だけの答え直しにする |

**返却値:**

```javascript
{
  question: {
    questionId,   // 例 "r1_energy_03"
    text,         // 質問文
    prefix,       // 前置き（出し直し・答え直しのとき。無ければ ""）
    badgeKey,
    badgeName,
    round,        // 1 = 第1弾 / 2 = 第2弾
    isRetake,     // 答え直しか
  } | null        // 出す質問が無いとき
}
```

**処理内容**（`src/personality/badgeStore.js` の `startQuestion`。トランザクション内）:
1. `source: "opener"` で、まだ新しい回答中の状態（`active`）があれば、その質問をそのまま返す（同じ日にアプリを開き直したとき）
2. それ以外は `badgeState.js` の `planQuestion` で質問を選び、`personalityBadges/current` に回答中の状態として保存して返す

質問の選び方・前置き・答え直しは [性格解析仕様書のバッジ診断](性格解析仕様書.md#バッジ診断) を参照。

**副作用（Firestore書き込み）**: `users/{uid}/personalityBadges/current`（`assigned`・`askedQuestionIds`・`active` など）

**エラー**: 未認証は `unauthenticated`、内部エラーは `internal`（「質問を用意できませんでした」）

---

#### 2-3. `sendPasswordResetMail`
- **ソース**: `const/sendPasswordResetMail.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: パスワード再設定メールを DARIAS の文面で送る。Firebase 標準の再設定メールはテンプレートを変更できないため、`generatePasswordResetLink` で作ったコードを DARIAS の再設定ページ（`https://darias-dl.aswant-llc.com/auth/action/`）のリンクにして、お問い合わせと同じ Gmail から送る
- **リソース**: memory `256MiB` / timeout `30秒`
- **リージョン**: `asia-northeast1`
- **その他**: `minInstances: 0`, `enforceAppCheck: true`。ログアウト中に使うので認証は求めない
- **AI呼び出し**: なし

**入力パラメータ:** `{ email: string }`

**返却値:** `{ ok: true }`（登録の無いアドレス・パスワードの無いアカウント・送信回数の上限を超えた場合も同じ。形式が不正なら `invalid-argument`）

**副作用:** `passwordResetRequests/{メールアドレスのSHA-256}` に送信時刻を記録（60秒に1通・24時間で5通まで）。詳細は [認証仕様書](../architecture/認証仕様書.md#パスワードの再設定)

#### 3. `answerAppQuestion`
- **ソース**: `const/answerAppQuestion.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: アプリの使い方に関する質問に回答する
- **リソース**: memory `256MiB` / timeout `60秒`
- **リージョン**: `asia-northeast1`
- **secrets**: `OPENAI_API_KEY`
- **その他**: `minInstances: 0`, `enforceAppCheck: true`

**入力パラメータ:**

| パラメータ | 型 | 説明 |
|-----------|-----|------|
| `userId` | `string` | Firebase Auth UID |
| `userMessage` | `string` | ユーザーのメッセージ（Cloud Function 側で **100文字** に切り詰め） |

**返却値:**

| フィールド | 型 | 説明 |
|-----------|-----|------|
| `reply` | `string` | 回答テキスト（100文字以内） |

**処理内容:**
1. アプリガイド（`APP_GUIDE`。画面の構成・各機能の操作手順・回数制限・プレミアムの内容をまとめた文章）をシステムプロンプトに組み込んで `gpt-4o-mini` で回答生成
2. ガイドに無いことは推測で答えず、設定画面のお問い合わせを案内するよう指示している
3. Firestore へのアクセスは行わない

**モデル:** `gpt-4o-mini`（固定。質問応答はプレミアム/フリー問わず同一モデル）

---

#### 4. `generateVoice`
- **ソース**: `const/generateVoice.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: テキストを Google Cloud TTS で音声化し Storage に保存
- **リソース**: memory `512MiB` / timeout `180秒`
- **リージョン**: `asia-northeast1`
- **secrets**: なし
- **その他**: `minInstances: 0`

#### 5. 性格解析の生成（`generateBig5Analysis`。関数としては公開しない）
- **ソース**: `const/generateBig5Analysis.js`
- **概要**: BIG5スコアと性別から性格解析（適職・恋愛・ストレス・学習・意思決定のテキスト）を作り、`Big5Analysis/{personalityKey}.analysis_100` に保存する。アプリから直接は呼べず、`generateCharacterDetails` の末尾から呼ばれる（＝初回のキャラクター詳細生成時と、性格タイプ・性格キーが変化して再生成されたとき）。アプリは Firestore を読むだけ（キャラクター詳細の「✨ 人格解析」。少年期から表示）
- **モデル**: `gpt-4o-2024-11-20`（無料・有料ユーザー共通）。1件につき1回
- **temperature**: `1.0`（`response_format: json_object` で JSON 崩れを防止）
- **中身**: 5カテゴリ（career / romance / stress / learning / decision）。各カテゴリにタイプ名（15文字以内）・説明（400〜500文字）・要点3つ
- **性別**: プロンプトには「男性」「女性」で渡す。保存されている性別は「男性」「女性」と「male」「female」が混ざっているため、`src/utils/gender.js` の `genderLabel` で読む
- **キャッシュ**: `personalityKey`（例: `O3_C4_E2_A5_N1_女性`）で `Big5Analysis` コレクションにキャッシュ。同じキーがあればAIを呼ばない。各スコアは `Math.round()` で整数化してからキーを生成するため、同じ性格タイプのユーザー間で共有される。キャラクター属性（口癖・夢など）も同じ考え方で `CharacterDetailsTemplate/{personalityKey}` に共有される
- **Big5プロンプト形式**: 数値＋自然言語説明の詳細形式
  ```
  - 開放性(Openness): 3/5（新しさと安定のバランスを取る）
  - 誠実性(Conscientiousness): 4/5（計画的でルーティンや目標達成を大切にする）
  ...
  ```

#### 6. `validateAppStoreReceipt`
- **ソース**: `validateReceipt.js`
- **API バージョン**: **v1** (`firebase-functions` — `functions.https.onCall`)
- **概要**: Apple App Store レシート検証 → サブスクリプション更新
- **リソース**: 未指定（v1 デフォルト: memory 256MiB / timeout 60秒）
- **リージョン**: 未指定（v1 デフォルト: us-central1）
- **secrets**: なし（`process.env.APPLE_SHARED_SECRET` または `functions.config().apple.shared_secret` を実行時に参照）

#### 7. `validateGooglePlayReceipt`
- **ソース**: `validateReceipt.js`
- **API バージョン**: **v1** (`firebase-functions` — `functions.https.onCall`)
- **概要**: Google Play レシート検証 → サブスクリプション更新
- **リソース**: 未指定（v1 デフォルト）
- **リージョン**: 未指定（v1 デフォルト）
- **secrets**: なし（Google Play API は `src/utils/googlePlay.js` 経由。`darias-play` サービスアカウントになりすます）
- **入力**: `receiptData`（購入トークン。`purchaseToken` でも可）・`productId`
- **検証**: `purchases.subscriptionsv2.get` で状態を取得。同じ購入トークンが別の（存在する）ユーザーに紐づいていたら `already-exists` で拒否する（1つの購入で複数アカウントをプレミアムにさせない）

#### 10. `diagnoseCompatibility`
- **ソース**: `const/diagnoseCompatibility.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: フレンドとのカテゴリ別相性診断を実行する。5軸スコア（BIG5互換形式）から全カテゴリのスコアを決定論的に算出し、指定カテゴリの会話・コメント・アドバイスを AI 生成して Firestore に保存する
- **リソース**: memory `512MiB` / timeout `90秒`
- **リージョン**: `asia-northeast1`
- **secrets**: `OPENAI_API_KEY`
- **その他**: `minInstances: 0`, `enforceAppCheck: false`
- **モデル**: `gpt-4.1-mini` / temperature `0.75`
- **キャッシュ**: `compatibilityCache/{big5Key}_{category}` でカテゴリ別に Firestore にキャッシュ。`big5Key` は両者の BIG5スコアを `Math.round()` で整数化した `o{O}c{C}e{E}a{A}n{N}` 形式をソート順で `|` 連結したもの（例: `o3c4e2a5n1|o4c3e5a2n4_friendship`）。整数化により同じ性格タイプのユーザーペアでキャッシュが共有される

**入力パラメータ:**

| パラメータ | 型 | 説明 |
|-----------|-----|------|
| `userId` | `string` | 診断を実行するユーザーの Firebase Auth UID |
| `friendId` | `string` | 相性診断対象のフレンドのユーザーID |
| `category` | `string` | 診断カテゴリ（`"friendship"` / `"romance"` / `"work"` / `"trust"`） |

**返却値:**

| フィールド | 型 | 説明 |
|-----------|-----|------|
| `comment` | `string` | カテゴリ相性の現状コメント（30文字以内） |
| `advice` | `string` | 相性を活かすためのアドバイス（60文字以内） |
| `conversation` | `array<map>` | キャラクター会話（4〜5ターン）。`{isMyCharacter: bool, text: string}` の配列 |
| `big5Key` | `string` | BIG5キャッシュキー（両者の `o{O}c{C}e{E}a{A}n{N}` をソート順で `\|` 連結。スコアは `Math.round()` で整数化済み） |
| `scores` | `map` | 全カテゴリのスコア（決定論的算出）`{friendship, romance, work, trust, overall}` |

**スコア取得ロジック:**
- `confirmedBig5Scores`（質問形式のBIG5診断（100問）のスコア。`analysis_level > 0` のときだけ使う）を優先して取得
- 存在しない場合は `convertedBig5Scores`（バッジ診断の5軸スコアから変換したBIG5互換スコア）にフォールバック
- いずれも存在しない場合はエラーを返す
- `confirmedBig5Scores` を使わない人は、`users/{uid}` の成長段階（`growthLevelOfUser`。`growthLevel`、無ければ `growthStage` から換算）が幼少期（2）以上であることも条件。満たさなければスコアが無いのと同じ扱い
- 自分か相手の条件を満たさなければ `{error: "BIG5データが不足しています"}` を返す（古い版のアプリは仮の元素の段階でもボタンを押せるため、サーバーでも止める）

**スコア算出アルゴリズム（決定論的）:**

| カテゴリ | 計算式 |
|---------|--------|
| friendship | 外向性の類似度×40% + (双方の協調性平均)×20×40% + (100 - 神経症差分×15)×20% |
| romance | 神経症の類似度×40% + (双方の協調性平均)×20×35% + 開放性の類似度×25%（上限82%・下限20%） |
| work | (双方の誠実性平均)×20×50% + 開放性の類似度×50% |
| trust | (双方の協調性平均)×20×40% + (100 - 双方の神経症平均×15)×35% + (双方の誠実性平均)×20×25% |
| overall | (friendship + romance + work + trust) / 4 |

**副作用（Firestore書き込み）:**
- `compatibilityCache/{big5Key}_{category}` にカテゴリ別キャッシュ保存（カテゴリデータのみ）
- `users/{userId}/compatibilityResults/{friendId}` に診断結果をマージ保存（`scores`・カテゴリフィールド・`unlockedCategories` を更新）

---

#### 9. `generateOrReuseMeeting`
- **ソース**: `src/functions/generateSixPersonMeeting.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: 6人会議の AI 会話を生成（キャッシュ再利用あり）
- **リソース**: memory `1GiB` / timeout `300秒`
- **リージョン**: `asia-northeast1`
- **secrets**: `OPENAI_API_KEY`
- **利用制限**: 無料ユーザー生涯1回 / プレミアムユーザー月30回（`usage_tracking` で管理）
- **モデル**: 会議生成 `gpt-4o-2024-11-20`、カテゴリ判定 `gpt-4o-mini`
- **キャッシュ**: `personalityKey` のみでマッチング（カテゴリ非依存）、閲覧済み除外

#### 11. `searchUsers`
- **ソース**: `const/searchUsers.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: フレンド追加のためのユーザー検索。名前（前方一致）またはメールアドレス（完全一致）で Firestore を検索する。管理者権限を使って他ユーザーの基本情報を取得する
- **リソース**: memory `256MiB` / timeout `30秒`
- **リージョン**: `asia-northeast1`
- **secrets**: なし
- **その他**: `enforceAppCheck: false`、認証必須（`auth` が null なら `{users:[]}` を返す）

**入力パラメータ:**

| パラメータ | 型 | 説明 |
|-----------|-----|------|
| `query` | `string` | 検索クエリ（名前 or メールアドレス） |

**返却値:**

| フィールド | 型 | 説明 |
|-----------|-----|------|
| `users` | `array<{id, name, email}>` | 検索結果（自分自身は除外） |

**検索ロジック:**
- `@` を含む場合: `email` フィールドの完全一致（上限10件）
- それ以外: `name` フィールドの前方一致（範囲クエリ、上限20件）

---

#### 12. `sendFriendRequest`
- **ソース**: `const/friendRequest.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: フレンド申請を送る。送信者の `outgoingRequests` と受信者の `incomingRequests` 両方に同じドキュメントをアトミックに書き込む（管理者権限が必要なため Cloud Function 経由）。書き込み成功後、受信者の `fcmToken` を取得してFCMプッシュ通知を送信する（アプリ未起動時も届く）。通知失敗はリクエスト自体の失敗にはしない。
- **リソース**: memory `256MiB` / timeout `30秒`
- **リージョン**: `asia-northeast1`
- **secrets**: なし
- **その他**: `enforceAppCheck: false`

**入力パラメータ:**

| パラメータ | 型 | 説明 |
|-----------|-----|------|
| `toUserId` | `string` | 申請先ユーザーID |
| `toUserName` | `string` | 申請先ユーザー名 |
| `myName` | `string` | 自分の名前 |
| `myEmail` | `string` | 自分のメールアドレス |

**返却値（result フィールドのみ）:**

| result値 | 意味 |
|---------|------|
| `"sent"` | 申請成功 |
| `"already_friend"` | 既にフレンド関係 |
| `"already_sent"` | 既に申請済み |
| `"error"` | エラー |

---

#### 13. `acceptFriendRequest`
- **ソース**: `const/friendRequest.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: フレンド申請を承認する。双方の申請ドキュメントを削除し、双方の `friends` サブコレクションにフレンドドキュメントを追加する（バッチ書き込み）
- **リソース**: memory `256MiB` / timeout `30秒`
- **リージョン**: `asia-northeast1`
- **secrets**: なし

**入力パラメータ:**

| パラメータ | 型 | 説明 |
|-----------|-----|------|
| `fromUserId` | `string` | 申請を送ったユーザーID |

**副作用（Firestore書き込み）:**
- `incomingRequests/{fromUserId}`・`outgoingRequests/{toUserId}` を削除
- 双方の `friends/{相手のUID}` にドキュメントを作成

---

#### 14. `rejectFriendRequest`
- **ソース**: `const/friendRequest.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: フレンド申請を拒否する。双方の申請ドキュメントを削除する（フレンドドキュメントは作成しない）
- **リソース**: memory `256MiB` / timeout `30秒`
- **リージョン**: `asia-northeast1`
- **secrets**: なし

**入力パラメータ:**

| パラメータ | 型 | 説明 |
|-----------|-----|------|
| `fromUserId` | `string` | 申請を送ったユーザーID |

---

#### 15. `cancelFriendRequest`
- **ソース**: `const/friendRequest.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: 自分が送ったフレンド申請を取消する。双方の申請ドキュメントを削除する
- **リソース**: memory `256MiB` / timeout `30秒`
- **リージョン**: `asia-northeast1`
- **secrets**: なし

**入力パラメータ:**

| パラメータ | 型 | 説明 |
|-----------|-----|------|
| `toUserId` | `string` | 申請先ユーザーID |

---

#### 16. `removeFriend`
- **ソース**: `const/friendRequest.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: 承認済みフレンドを双方向で削除する。Firestore セキュリティルールが相手ユーザーのサブコレクションへの直接書き込みを禁止しているため、管理者権限が必要な Cloud Function 経由で実行する
- **リソース**: memory `256MiB` / timeout `30秒`
- **リージョン**: `asia-northeast1`
- **secrets**: なし
- **その他**: `enforceAppCheck: true`

**入力パラメータ:**

| パラメータ | 型 | 説明 |
|-----------|-----|------|
| `friendId` | `string` | 削除対象のフレンドのユーザーID |

**返却値:**

| フィールド | 型 | 説明 |
|-----------|-----|------|
| `result` | `string` | `"removed"` |

**副作用（Firestore書き込み）:**
- `users/{自分のID}/friends/{friendId}` を削除
- `users/{friendId}/friends/{自分のID}` を削除（管理者権限で相手側も削除）
- `compatibilityResults` は削除されない

**UI エントリーポイント:**
- フレンド詳細画面（`compatibility_screen.dart`）: AppBar「…」メニュー → 「フレンドを削除」
- フレンド一覧（`friend_screen.dart`）: フレンドカードを長押し

---

#### 17. `askAboutFriend`
- **ソース**: `const/askAboutFriend.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: フレンドについての質問（誕生日プレゼント、好み等）を受け取り、双方のキャラクターがBIG5性格データと相手の好み・苦手（趣味・嫌いなこと等7項目。`characterTraits.js` の `FRIEND_TRAIT_KEYS`）をもとに会話し、具体的なおすすめを返す。結果は `askHistory` に保存される（エフェメラルではない）
- **リソース**: memory `512MiB` / timeout `90秒`
- **リージョン**: `asia-northeast1`
- **secrets**: `OPENAI_API_KEY`
- **その他**: `minInstances: 0`, `enforceAppCheck: true`
- **モデル**: `gpt-4.1-mini` / temperature `0.8`

**入力パラメータ:**

| パラメータ | 型 | 説明 |
|-----------|-----|------|
| `userId` | `string` | 質問するユーザーの Firebase Auth UID |
| `friendId` | `string` | 対象フレンドのユーザーID |
| `friendName` | `string` | フレンドの表示名（履歴保存用） |
| `question` | `string` | 質問内容（最大100文字） |

**返却値:**

| フィールド | 型 | 説明 |
|-----------|-----|------|
| `conversation` | `array<{isMyCharacter: bool, text: string}>` | キャラクター会話（4〜5ターン） |
| `recommendation` | `string` | フレンドの性格から導き出した具体的なおすすめ（60文字以内） |

**処理フロー:**
1. 双方の `users/{uid}/characters/{charId}/details/current` から BIG5 スコアと性別を取得
2. `buildSpeechStyle()` で双方の口調・一人称をプロンプト化
3. `gpt-4.1-mini` で会話（4〜5ターン）と recommendation を JSON 生成
4. `users/{userId}/askHistory` に結果を保存（友達名・質問・会話・recommendation・日時）
5. `{conversation, recommendation}` を返す

**副作用（Firestore書き込み）:**
- `users/{userId}/askHistory/{docId}` に履歴を保存（エラー時はスキップ、本体処理には影響しない）

**利用制限（Flutter クライアント側）:**
- **無料ユーザー**: 1日1回無料（`SharedPreferences` で日付＋回数管理）。超過後はリワード広告視聴で1回追加。Webでは制限なし（広告非対応）
- **有料ユーザー**: 無制限

**コスト試算（1回あたり）:**

| 項目 | 値 |
|-----|---|
| 入力トークン（システムプロンプト + BIG5×2 + 質問） | 約650 tokens |
| 出力トークン（会話5ターン + recommendation） | 約200 tokens |
| gpt-4.1-mini 入力単価（参考: $0.40/1M tokens） | 約¥0.039 |
| gpt-4.1-mini 出力単価（参考: $0.60/1M tokens） | 約¥0.018 |
| **合計** | **約¥0.06** |

> モデル単価参考値（最終確認: 2026-05-10）。1 USD = 150 JPY で換算。gpt-4.1-mini 出力は $1.60/1M tokensを使用。
> 
> 実際の単価は変動するため、OpenAI公式ページで確認すること。

---

#### 17. `deleteUserAccount`
- **ソース**: `deleteUserAccount.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: アカウント削除処理。①サブスクリプション情報を取得、②Google Play のアクティブなサブスクリプションをキャンセル、③フレンド参照のクリーンアップ、④Firestore の全サブコレクションを再帰削除する。App Store のサブスクリプションはサーバー側でキャンセル不可のためユーザーに手動キャンセルを案内する
- **リソース**: memory `256MiB` / timeout `60秒`
- **リージョン**: `asia-northeast1`
- **secrets**: なし（解約は `src/utils/googlePlay.js` の `cancelSubscription`）

**処理フロー:**
1. サブスクリプション情報を取得・Google Play のアクティブなサブスクリプションをキャンセル
2. **フレンド参照クリーンアップ**（削除前に実行）:
   - `users/{userId}/friends` の全フレンドから `users/{friendId}/friends/{userId}` を削除
   - `users/{userId}/outgoingRequests` の相手から `incomingRequests/{userId}` を削除
   - `users/{userId}/incomingRequests` の相手から `outgoingRequests/{userId}` を削除
3. `users/{userId}` を再帰削除（全サブコレクション含む）
4. Cloud Function 成功後、Flutter 側で Firebase Auth のアカウントを削除（`user.delete()`）

> **注意**: App Store のサブスクリプションはサーバー側でキャンセル不可。ユーザーはアカウント削除前に設定アプリから手動キャンセルが必要。フレンドクリーンアップが失敗してもアカウント削除は続行される（ログ記録のみ）。

---

### Scheduled Tasks (`onSchedule`) - 3 関数

Cloud Scheduler による定期実行バッチ。

#### 10. `scheduledDiaryGeneration`
- **ソース**: `src/functions/scheduledTasks.js` → `const/generateDiary.js`
- **API バージョン**: v2 (`firebase-functions/v2/scheduler`)
- **概要**: 全ユーザーの当日アクティビティを集約し、アクティビティ型日記を自動生成（並列5件ずつ）
- **スケジュール**: `50 23 * * *` (毎日 23:50 JST)
- **リソース**: memory `1GiB` / timeout `540秒`
- **リージョン**: `asia-northeast1`
- **secrets**: `OPENAI_API_KEY`
- **収集データ**: デイリーミッション達成状況 / チャット（`posts` を30件読み、オープナーを除いた上位5件を本文に使う）/ 6人会議（上位2件）
- **集計範囲は JST の 0時〜24時**（修正: 2026-08-12）
  - Cloud Functions の Node は既定でUTC動作するため、`new Date().setHours(0,0,0,0)` は**UTCの0時**になる。
    以前はそれを使っていたため集計範囲が **JST 9:00〜翌9:00** となり、
    **JST 0:00〜9:00 の会話・会議が日記に反映されていなかった**
    （日記の日付 `created_date` はJSTで算出していたため、範囲だけが9時間ずれていた）
  - 現在は `created_date` と同じJST日付から範囲を作り、**チャット・会議の全ての集計で共有**する
  - バッチは JST 23:50 実行のため、前日分が混ざる方向のズレは元々起きていない（取りこぼしのみだった）
- **「会話した」の判定**: `posts` のうち **`content` が空でないものだけ**を数え、1件以上のときだけ facts に載せる。
  `posts` は `content`＝ユーザー発言、`analysis_result`＝AIの返信を1ドキュメントに保存するが、
  **起動時のオープナー（キャラクターからの問いかけ）も `content` を空にして1件保存される**
  （`chat_datasource.saveOpenerPost`。1日1件）。これを数えると、ユーザーが何も答えていない日でも
  「会話を1件やりとりした」と書かれ、本文にも空の引用（`・「」`）が混ざるため除外する（修正: 2026-08-30）
  - 本文用に5件だけ読むとオープナーで埋まることがあるので30件読んでから絞る。
    30件に達した日だけ `count()` で総数を取り、読んだ範囲で見つかった空投稿の数を引いて補正する
- **キャラクター個性活用**: `details/current` から `favorite_word`(口癖) / `word_tendency`(話し方) / `strength`(強み) を、`dream/current` から `dream`(夢) を取得してプロンプトに反映（夢は本人限定サブコレクションに置く。未移行ユーザーは `details/current.dream` にフォールバック）
- **口癖の扱い**: 口癖は**語り口の参考**として渡す。ai_comment はキャラクターの独白であり、口癖は相手への相づち（`面白いね！`）や単語（`安定`）であることが多く、そのまま差し込むと文脈に合わないため、「文章に自然に収まるときだけ1回まで」「鉤括弧で引用して埋め込まない」をプロンプトで指示している。埋め込み前に `stripQuotes()`（`src/prompts/templates.js`）で外側の鉤括弧・引用符を取り除く
- **BIG5スコア形式**: 数値のまま渡すのではなく `buildPersonalityTraits()` で自然言語テキストに変換してプロンプトに渡す
- **出力形式**: `diary_type: "activity"`, `facts: string[]`, `ai_comment: string`（250〜350文字）を Firestore に保存
- **facts の生成方法**: `generateDiary.js` が収集データから直接組み立てる。**AIは `facts` を出力しない**（AIの応答は `{"ai_comment":"...","memories":[...],"opener":"..."}`）。AIに書かせると件数指示を満たすため実在しない活動を捏造するため（修正: 2026-07-29）
- **キャラクターの記憶とオープナーも同時に生成する**（追加: 2026-09-24）
  - この関数はもともと当日のユーザー発言を最大5件プロンプトに渡しているため、**出力項目を増やすだけでAI呼び出しは増えない**
  - `memories`（0〜3件・各40文字以内）: 明日以降も覚えておく価値のある事実。`users/{uid}/characters/{cid}/memory/current` に新しい順で積み、**最大10件**を超えた古い記憶は捨てる
  - `opener`（40文字以内）: 翌朝ホーム画面でキャラクターが話しかける問いかけ。`openerDate` に翌日（JST）を入れて保存し、その日のうちに1回だけ表示される
  - 重複した記憶を作らせないため、**既に覚えている内容（最大10件）をプロンプトに渡す**。それでも重複したものは `saveMemory()` が弾く
  - 保存に失敗しても日記の保存は続行する（記憶は翌日また作られるが、日記はその日限りのため）
  - 実装は `src/utils/memoryStore.js`。仕様は [チャット機能仕様書のキャラクターの記憶](チャット機能仕様書.md#キャラクターの記憶)
- **facts の並び順**: `デイリーミッションをクリアした` → `会話を{n}件やりとりした` → `「{悩み}」について相談した`（会議数ぶん）。デイリーミッションは他に何件あっても先頭に置く
- **活動なし時の挙動**: 活動が無くても OpenAI API を呼び出し、キャラクターからの声がけのみの日記を保存する（`facts: []`, `ai_comment` あり）。以前は `hasActivity` フラグで API 呼び出しをスキップし `ai_comment: ""` で保存していたが、履歴に空の日記カードが並ぶため変更（2026-07-29）
- **モデル選択**: premium ユーザー → `gpt-4o-2024-11-20` / free ユーザー → `gpt-4o-mini`（`response_format: json_object` 指定）
- **生成パラメータ**: `max_tokens: 800` / `temperature: 0.8`。
  上限を切らないと暴走時に延々と生成し続ける（ai_comment は250〜350文字＝日本語 ~1.5chars/token なので600、
  これに `memories`(40字×3) と `opener`(40字) の分を足して **800**。変更: 2026-09-24）。
  既定の `temperature: 1.0` は出力が不安定になりやすいため下げている（修正: 2026-08-12）
- **壊れた出力を絶対にユーザーへ出さない**（`requestAiComment` / `isUsableComment`、修正: 2026-08-12）
  - 以前は `JSON.parse` 失敗時に**生の応答をそのまま `ai_comment` にしていた**ため、
    モデルが暴走したときの多言語トークンの羅列（例: `」} محتوى json 480 512 0 0 َ ...`）が
    そのまま日記に保存されていた
  - 現在は **JSON解析＋内容チェックに通らなければ1度だけ再試行**し、
    2回とも駄目なら**安全な定型文**を入れる。生の応答は決して使わない
  - 内容チェック（`isUsableComment`）: 40〜800文字 / **日本語（かな・漢字）が5割以上** /
    JSONの破片が混ざっていない。モデルが暴走すると多言語トークンが並ぶため日本語比率で弾く
  - **再試行の判定基準は `ai_comment` だけ**。`memories` と `opener` はユーザーに即座に出るものではなく、
    空で保存すれば済むため、これらが空でも再試行しない。定型文フォールバック時は両方とも空で保存される
- **FCM通知の前提条件（クライアント側）**: FCM通知を受信するにはFlutter側で `FirebaseMessaging.requestPermission()` を呼び出し、取得した `fcmToken` を Firestore `users/{userId}.fcmToken` に保存されていること。`diaryNotificationsEnabled` が `false` の場合は送信しない。通知許可後に `saveFcmToken()` を再実行してトークンを更新する必要あり（`notification_service.dart` / `notification_settings_screen.dart` 参照）
- **FCM通知ログ出力**: 通知の送信結果は以下のレベルで Functions ログに記録される（Firebase Console > Functions ログで確認可能）
  - `INFO "Diary notification sent"` — 送信成功
  - `WARN "Diary notification skipped: no FCM token"` — fcmToken が Firestore に未登録
  - `INFO "Diary notification skipped: disabled by user"` — `diaryNotificationsEnabled === false`
  - `WARN "Diary notification skipped: invalid FCM token (cleaned up)"` — トークン無効（Firestore から削除済み）
  - `ERROR "Diary notification failed"` — その他のエラー（`errorCode` / `errorMessage` を含む）
- **未読バッジ（クライアント側）**: FCMペイロードに `badge` は含めない。未読件数はクライアントが `unreadDiaryCountProvider`（`lastSeenDiaryDate` より新しい日付の日記の件数。未読判定が一度も無ければ全件）で算出する
  - アプリアイコンのバッジ: `main_shell_screen.dart` の `_updateAppBadge()` が `フレンド申請数 + 未読の日記の件数` を設定
  - ホーム画面の「履歴」ボタン: 未読件数をボタン右上に赤丸バッジ（`_CountBadge`）で表示。100件以上は `99+`
  - 既読化: 履歴画面の「日記」タブを開いたときに `clearDiaryBadge()` が `lastSeenDiaryDate` を更新し、アプリアイコンのバッジも更新する（`unified_history_screen.dart`）
- **通知タップ時の遷移**: 履歴画面の日記タブが開く（[通知タップ時の遷移](#通知タップ時の遷移)）

#### 11. `generatePersonalityNarrative`
- **ソース**: `const/generatePersonalityNarrative.js`
- **API バージョン**: v2 (`firebase-functions/v2/scheduler`)
- **概要**: 5軸スコアから「最近〜な傾向があります」の週次ナラティブ（100〜150文字）を生成し、`details/current.personalityNarrative` に保存する。保存後に「今週のふりかえり」をFCMで通知する
- **スケジュール**: `0 9 * * 0`（毎週日曜 9:00 JST）
  - 以前は 2:00 だったが、**生成した直後に通知を送るため朝に移した**（変更: 2026-09-24）
- **リソース**: memory `512MiB` / timeout `540秒`
- **リージョン**: `asia-northeast1`
- **secrets**: `OPENAI_API_KEY`
- **モデル**: `gpt-4o-mini` / `max_completion_tokens: 200`
- **対象**: `collectionGroup('details')` で `element` が9元素のいずれかのドキュメント（＝元素が確定した人だけ）。`axisScores` が無ければスキップ
- **通知**（`sendWeeklyNotification`）
  - タイトル `今週のふりかえり` / 本文は**生成したナラティブそのまま**（通知を開かなくても読める）
  - `data: {type: "weekly", userId}`。**タップするとホーム画面が開く**（[通知タップ時の遷移](#通知タップ時の遷移)）
  - 可否は日記通知と同じ `users/{uid}.diaryNotificationsEnabled` で判定する。設定画面のトグルは「キャラクターからの通知」1つで日記と週次の両方を兼ねる
  - `fcmToken` が無ければスキップ。無効トークンは日記通知と同じく Firestore から削除する
  - **送信に失敗してもナラティブの生成・保存は続行する**
- **タイプ変化通知フラグ**: `personalityMeta/current.pendingTypeChangeNotification` が立っていればクリアする（FCM送信は未実装）

#### 12. `checkSubscriptionStatus`
- **ソース**: `validateReceipt.js`
- **API バージョン**: **v1** (`firebase-functions` — `functions.scheduler.onSchedule`)
- **概要**: 期限切れサブスクリプションを検出し free に更新（iOS は `appleServerNotification` のバックアップ。Android はサーバー通知がないため、ここで自動更新を反映する）
- **スケジュール**: `0 0 * * *` (毎日 00:00 JST)
- **リソース**: 未指定（v1 デフォルト）
- **リージョン**: 未指定（v1 デフォルト）
- **secrets**: なし
- **クエリ**: `collectionGroup('subscription').where('status','==','active').where('end_date','<', now)` — 期限切れのもののみ取得（有効期間中は読み取らない）。コレクショングループの複合インデックス（`subscription`: `status` 昇順 + `end_date` 昇順、`firestore.indexes.json`）が必要
- **Google Play の分**: `payment_method == 'google_play'` で `purchase_token` があるものは `purchases.subscriptionsv2.get` で問い合わせ、まだ有効（自動更新済み・猶予期間中など）なら Google の状態で上書きして active のままにする。問い合わせに失敗したものは何も変えず翌日に再確認する。RTDN（`googlePlayNotification`）の取りこぼしに備えた予備
- **更新内容**: 上記以外（期限切れ）は、サブスクリプションを `status: expired`・`plan: free` にし、`users/{userId}.subscriptionStatus` を `free` にする。退会済みでユーザー文書がない場合はサブスクリプション側だけ更新する

---

### Firestore Triggers - 4 関数

Firestore ドキュメントの作成・更新時に自動実行。

#### 14. `sendRegistrationEmail`
- **ソース**: `src/functions/sendRegistrationEmail.js`
- **API バージョン**: v2 (`firebase-functions/v2/firestore`)
- **トリガーパス**: `users/{userId}`
- **概要**: 新規ユーザー作成時に Welcome メールを送信
- **リソース**: 未指定（v2 デフォルト）
- **リージョン**: 未指定（v2 デフォルト）
- **secrets**: `GMAIL_USER`, `GMAIL_APP_PASSWORD`（オブジェクト参照）

#### 15. `sendContactEmail`
- **ソース**: `sendContactEmail.js`
- **API バージョン**: v2 (`firebase-functions/v2/firestore`)
- **トリガーパス**: `contacts/{contactId}`
- **概要**: 問い合わせ作成時に管理者＋ユーザーへメール送信
- **リソース**: 未指定（v2 デフォルト）
- **リージョン**: 未指定（v2 デフォルト）
- **secrets**: `GMAIL_USER`, `GMAIL_APP_PASSWORD`（オブジェクト参照）

#### 16. `notifySubscriptionChange`
- **ソース**: `notifySubscriptionChange.js`
- **API バージョン**: v2 (`firebase-functions/v2/firestore` の `onDocumentWritten`)
- **トリガーパス**: `users/{userId}/subscription/current`
- **概要**: プレミアムプランの課金・自動更新・解約を運営（`darias.app4@gmail.com`）へメール通知
- **通知条件**:
  - `active` 以外 → `active`：新規課金・再開（件名「プレミアムプランの課金がありました」）
  - `active` → `active` かつ `end_date` が変化：自動更新（件名「プレミアムプランが自動更新されました」）
  - `active` → `active` 以外：解約・失効（件名「プレミアムプランが解約・失効しました」）
  - `end_date` が変わらない `active` → `active` の書き込みは通知しない
    （通知後の `adminNotifyKey` 書き戻しがこれに当たる）
- **二重送信防止**: `イベント種別:transaction_id:end_date` を `adminNotifyKey` として
  サブスクドキュメントに記録し、同じキーなら送信しない
  （記録の書き戻しでトリガーが再発火するが、ステータスが変わらないため即 return する）
- **メール本文**: ユーザー名／メール／ユーザーID／ステータス／プラン／ストア／商品ID／
  開始日／次回更新日（解約時は終了日）／自動更新／取引ID／検知日時
- **リソース**: 未指定（v2 デフォルト）
- **リージョン**: `asia-northeast1`（Firestore のトリガーリージョンに合わせて自動配置。
  先行の `sendRegistrationEmail` / `sendContactEmail` は `us-central1` に置かれているため、
  デプロイ時にクロスリージョンの警告が出るが動作に影響はない）
- **secrets**: `GMAIL_USER`, `GMAIL_APP_PASSWORD`（オブジェクト参照）

#### 17. `announcementPush`
- **ソース**: `src/functions/announcementPush.js`
- **API バージョン**: v2 (`firebase-functions/v2/firestore` の `onDocumentWritten`)
- **トリガーパス**: `announcements/{announcementId}`
- **概要**: 運営ダッシュボードで「通知も送る」付きで公開されたお知らせを、トピック `announcements` にプッシュ通知する（[お知らせ機能仕様書](お知らせ機能仕様書.md)）
- **送る条件**: `visible == true` かつ `sendPush == true` かつ `pushSentAt` が無い
- **二重送信防止**: トランザクションで先に `pushSentAt` を書いてから送る（書き戻しでトリガーが再発火しても `pushSentAt` があるので即 return）。送信に失敗したら `pushError` を残し、送り直さない
- **リソース**: 未指定（v2 デフォルト）
- **リージョン**: `asia-northeast1`（Firestore と同じ）

> iOS / Android / Apple のサーバー通知はいずれも `users/{userId}/subscription/current` を
> 書き換えるため、このトリガー1本で全経路の課金・解約を拾える。

---

### HTTP Endpoints (`onRequest`) - 3 関数

REST API として直接アクセス可能。

#### 25. `appleServerNotification`
- **ソース**: `validateReceipt.js`
- **API バージョン**: **v1** (`firebase-functions` — `functions.https.onRequest`)
- **概要**: Apple Server-to-Server Notifications の受信エンドポイント。App Store からサブスクリプションのライフサイクルイベント（更新・解約・支払い失敗等）を受け取り、対応するユーザーの `subscription/current` を自動更新する
- **リソース**: 未指定（v1 デフォルト）
- **リージョン**: 未指定（v1 デフォルト）
- **secrets**: なし（`process.env.APPLE_SHARED_SECRET` を参照）
- **URL**: `https://{region}-{projectId}.cloudfunctions.net/appleServerNotification`

**処理対象イベント（notificationType）:**

| notificationType | 処理内容 |
|-----------------|---------|
| `SUBSCRIBED` / `DID_RENEW` | `status: "active"` に更新・`end_date` を更新 |
| `EXPIRED` / `REVOKE` / `REFUND` | `status: "free"` に更新 |
| `DID_FAIL_TO_RENEW` | `status: "grace_period"` に更新 |
| その他 | ログ記録のみ（スキップ） |

---

#### 28. `health`
- **ソース**: `health.js`
- **API バージョン**: v2 (`firebase-functions/v2/https`)
- **概要**: ヘルスチェック（Cloud Run モニタリング用）
- **リソース**: memory `128MiB` / timeout `60秒`
- **リージョン**: `asia-northeast1`
- **その他**: `minInstances: 0`, `maxInstances: 1`

---

### Pub/Sub Triggers (`onMessagePublished`) - 1 関数

#### 29. `googlePlayNotification`
- **ソース**: `validateReceipt.js`（共通処理は `src/utils/googlePlay.js`）
- **API バージョン**: v2 (`firebase-functions/v2/pubsub`)
- **概要**: Google Play のリアルタイム デベロッパー通知（RTDN）を受け取り、`subscription/current` を即座に更新する。iOS の `appleServerNotification` の Android 版
- **トピック**: `projects/my-character-app/topics/play-rtdn`（`google-play-developer-notifications@system.gserviceaccount.com` にパブリッシャー権限。Play Console の「収益化の設定 → リアルタイム デベロッパー通知」に登録）
- **リソース**: memory `256MiB` / timeout `60秒`
- **リージョン**: `asia-northeast1`
- **処理**: 通知は合図としてだけ使い、状態は毎回 `purchases.subscriptionsv2.get` で確かめる（重複・順番の入れ替わりに強い）

| 通知 | 処理 |
|------|------|
| `subscriptionNotification` | 購入トークン（見つからなければ `linkedPurchaseToken`）で持ち主を探し、Google の状態を書き込む。状態の対応はサブスクリプション仕様書を参照 |
| `voidedPurchaseNotification` | 返金・取り消し。`status: expired`・`plan: free`・`google_play_state: VOIDED` |
| `testNotification` | ログのみ |

- 他アプリ宛て（`packageName` 不一致）は無視する。持ち主が見つからない・Google への問い合わせに失敗したときは何もしない（エラーを投げない＝再送なし。日次の `checkSubscriptionStatus` が予備）

---

## 通知タップ時の遷移

FCMメッセージの `data.type` で遷移先を決める（実装: 2026-09-24）。

| `type` | 送信元 | タップ後に開く画面 |
|--------|-------|-----------------|
| `diary` | `scheduledDiaryGeneration`（毎日23:50） | 履歴画面の**日記タブ**（`UnifiedHistoryScreen(initialTab: 2)`）|
| `weekly` | `generatePersonalityNarrative`（日曜9:00） | **ホーム画面** |
| `friend_request` | `sendFriendRequest` | 遷移なし（ホームのまま）|
| `announcement` | `announcementPush`（運営がお知らせを通知付きで公開したとき） | **お知らせの一覧**（`AnnouncementListScreen`）|

### クライアント側の仕組み

| 受信経路 | ハンドラ | 実装場所 |
|---------|---------|---------|
| アプリ起動中にタップ | `FirebaseMessaging.onMessageOpenedApp` | `notification_service.dart` |
| 終了状態から通知で起動 | `FirebaseMessaging.getInitialMessage`（`initialize()` 内で1回） | 同上 |
| Androidのフォアグラウンド通知をタップ | `onDidReceiveNotificationResponse`（`payload` に `data.type` を入れて渡す） | 同上 |

いずれも `NotificationService.tappedNotificationType`（`ValueNotifier<String?>`）に `type` を入れるだけで、**画面遷移は行わない**。アプリ終了状態から通知で起動した場合、この時点では Navigator も Riverpod のスコープもまだ無いため。

遷移するのは `home_screen.dart` の `_handleTappedNotification()`:

1. `initState` で `tappedNotificationType` を監視（起動中のタップ用）
2. ポストフレームでも1回読む（通知から起動した場合用）
3. 値を読んだら**すぐ null に戻して消費する**（同じ通知で二度遷移しないため）
4. どの `type` でもまず `selectedTabProvider` をホームタブに戻す
5. `announcement` のときはお知らせの一覧を push する
6. `diary` のときだけ、`characterId` を待ってから履歴画面をホームタブの Navigator に push する

> 履歴画面は GoRouter のルートを持たず、ホームタブ専用の Navigator に push される（タブバーを残すため）。`_tabNavigatorKeys` は `MainShellScreen` の private フィールドで外部から触れないため、**ホーム画面自身に遷移させるのが唯一の経路**になっている。

> **スプラッシュは挟まる**: 通知から起動しても `/splash` の「画面をタップしてはじめる」を経由する（既存仕様）。遷移はその後に行われる。

---

## ファイル構成

```
shared/functions/
├── index.js                          # エントリーポイント（遅延ロードで全関数をexport）
├── package.json                      # 依存関係定義
├── .env                              # 環境変数（ローカル/デプロイ用）
│
├── health.js                         # ヘルスチェック
├── validateReceipt.js                # サブスク検証（Apple/Google/Apple通知/日次チェック）
├── sendContactEmail.js               # 問い合わせメール送信
├── notifySubscriptionChange.js       # 課金・解約を運営へメール通知
├── deleteUserAccount.js              # アカウント削除
│
├── const/                            # callable 関数の実装
│   ├── generateCharacterReply.js     # キャラクター返信生成
│   ├── classifyAndExtract.js         # メッセージ分類（app_qa / chat の振り分けゲートウェイ）
│   ├── startBadgeQuestion.js         # バッジ診断の質問を出す
│   ├── answerAppQuestion.js          # アプリ Q&A 回答
│   ├── generateVoice.js              # 音声合成
│   ├── generateDiary.js              # アクティビティ型日記生成
│   ├── generateCharacterDetails.js   # キャラクター属性＋夢の候補生成（性格ごとに共有）
│   ├── generateBig5Analysis.js       # BIG5 解析テキスト生成（性格ごとに共有）
│   ├── generatePersonalityKey.js     # personalityKey 生成（Math.round で整数化）
│   ├── generatePersonalityNarrative.js # 週次ナラティブ生成
│   ├── diagnoseCompatibility.js      # カテゴリ別相性診断
│   ├── askAboutFriend.js             # フレンドの好みをキャラクター会話で回答
│   ├── searchUsers.js                # フレンド追加用ユーザー検索
│   └── friendRequest.js              # フレンド申請（send/accept/reject/cancel/remove）5関数
│
└── src/
    ├── clients/
    │   └── openai.js                 # OpenAI クライアント初期化・安全呼出ラッパー
    ├── config/
    │   └── config.js                 # defineSecret 定義（OPENAI_API_KEY, GMAIL_USER 等）
    ├── functions/                    # スケジュール系・複合関数
    │   ├── scheduledTasks.js         # 祝日登録 + 日記自動生成
    │   ├── generateSixPersonMeeting.js # 6人会議
    │   ├── sendRegistrationEmail.js  # 登録メール
    │   └── announcementPush.js       # 運営からのお知らせのプッシュ通知
    ├── personality/
    │   ├── axisCalculator.js         # 5軸スコアから元素・タイプ・BIG5を決めて保存（diagnoseFromAxisScores）・詳細生成トリガー
    │   ├── badgeQuestions.js         # バッジと質問（100問）の定義
    │   ├── badgeScoring.js           # 回答の採点（gpt-4o-mini）
    │   ├── badgeState.js             # 質問の選び方・点数の反映・5軸スコア・成長段階の計算
    │   ├── growthLevel.js            # 成長段階（growthLevel）と古い版向けの growthStage の対応
    │   └── badgeStore.js             # personalityBadges/current の読み書き（startQuestion / handleAnswer）
    ├── prompts/
    │   ├── templates.js              # プロンプト（characterReply / activityDiary /
    │   │                             #   characterDetails / classifyAndExtract / emotionDetect）
    │   └── sixPersonMeetingTemplates.js
    └── utils/
        ├── dreamStore.js             # 夢の保存・取得・サニタイズ
        ├── errorHandler.js           # エラーハンドリング
        ├── firebaseInit.js           # Admin SDK 遅延初期化
        ├── firestoreCache.js         # 5分TTLのメモリキャッシュ
        ├── logger.js                 # ログヘルパー
        ├── memoryStore.js            # キャラクターの記憶・翌日のオープナー
        ├── sixPersonMeeting.js
        └── updateNotice.js           # 古い版へのアップデートの案内（generateCharacterReply）
```

---

## 依存パッケージ

`package.json` の `dependencies` から抽出:

| パッケージ | バージョン | 用途 |
|-----------|----------|------|
| `firebase-functions` | ^7.2.5 | Cloud Functions ランタイム (v1/v2 両方使用) |
| `firebase-admin` | ^12.6.0 | Firestore / Auth / Storage 管理 |
| `firebase-tools` | ^14.5.1 | Firebase CLI（デプロイ用） |
| `openai` | ^4.97.0 | OpenAI API（チャット・解析・会議生成） |
| `axios` | ^1.9.0 | HTTP クライアント（Apple レシート検証） |
| `googleapis` | ^171.4.0 | Google Play Developer API（レシート検証） |
| `@google-cloud/text-to-speech` | ^6.1.0 | 音声合成 |
| `@google-cloud/tasks` | ^6.1.0 | Cloud Tasks |
| `nodemailer` | ^7.0.6 | メール送信（Gmail SMTP） |
| `p-limit` | ^3.1.0 | 並列処理の同時実行制限 |
| `dotenv` | ^16.4.5 | `.env` ファイル読み込み |

---

## 環境変数・シークレット

### Firebase Functions v2 Secrets (`defineSecret`)

`src/config/config.js` で定義。v2 関数の `secrets` オプションで参照。

| 変数名 | 用途 | 使用関数 |
|--------|------|---------|
| `OPENAI_API_KEY` | OpenAI API 認証 | generateCharacterReply, classifyAndExtract, answerAppQuestion, generateCharacterDetails（性格解析も）, generateOrReuseMeeting, scheduledDiaryGeneration, diagnoseCompatibility, extractFromImage, askAboutFriend |
| `GMAIL_USER` | Gmail 送信元アドレス | sendRegistrationEmail, sendContactEmail, notifySubscriptionChange |
| `GMAIL_APP_PASSWORD` | Gmail アプリパスワード | sendRegistrationEmail, sendContactEmail, notifySubscriptionChange |

### 環境変数 (`process.env` / `.env`)

v1 関数や `require` 時に参照。`dotenv` で `.env` ファイルから読み込み。

| 変数名 | 用途 | 使用関数 |
|--------|------|---------|
| `APPLE_SHARED_SECRET` | App Store レシート検証の共有シークレット。`functions.config().apple.shared_secret` でもフォールバック | validateAppStoreReceipt |
| `GOOGLE_PLAY_SERVICE_ACCOUNT_KEY` | 任意・現在は未設定。設定するとなりすましの代わりにこの鍵を使う | `src/utils/googlePlay.js` |
| `GOOGLE_PLAY_PACKAGE_NAME` | 任意。未設定なら `com.darias.darias` | `src/utils/googlePlay.js` |
| `GCLOUD_PROJECT` / `GCP_PROJECT` | GCP プロジェクト ID | generateVoice |
| `FIREBASE_STORAGE_BUCKET` | Cloud Storage バケット名 | generateVoice |

---

## 設計パターン

### 遅延ロード (Lazy Loading)

`index.js` で `Object.defineProperty` の getter を使い、関数が初めて呼ばれた時のみモジュールを読み込む。コールドスタート時間を短縮。

```js
Object.defineProperty(exports, "functionName", {
  get: () => require("./path").functionName,
  enumerable: true,
});
```

### v1 / v2 混在

- 大部分の関数は **v2 API** (`firebase-functions/v2/`) を使用
- `validateReceipt.js` の3関数（validateAppStoreReceipt, validateGooglePlayReceipt, checkSubscriptionStatus）のみ **v1 API** (`firebase-functions`) を使用
- v1 関数はリージョン・メモリ・タイムアウトが未指定のためデフォルト値（us-central1, 256MiB, 60秒）が適用される

### キャッシュ再利用

`generateOrReuseMeeting` は同じ性格タイプ＋類似の悩みに対してキャッシュされた会議結果を返す。OpenAI API コスト削減が目的。

### 並列処理制御

`p-limit` を使い、バッチ処理（日記生成など）の同時実行数を最大5に制限。Firestore の書き込みレート制限と OpenAI のレートリミットに配慮。

### サブスクリプション管理

プレミアム判定の唯一のソースは Firestore `users/{userId}/subscription/current`。

- **iOS**: StoreKit → Flutter `purchase_service` → `validateAppStoreReceipt`（Firestore への書き込みはサーバーだけ）
- **Android**: Google Play → Flutter `purchase_service` → `validateGooglePlayReceipt`
- **ストアの通知**: `appleServerNotification`（iOS）・`googlePlayNotification`（Android・RTDN）
- **Web**: (将来) Stripe → Webhook → Cloud Function
- **日次バッチ**: `checkSubscriptionStatus` が期限切れを自動検出

ユーザードキュメント `users/{userId}.subscriptionStatus` にも `"premium"` / `"free"` を同期（Cloud Functions の `updateUserSubscription` が書き込む。アプリからは書き込めない）。

---

### App Check デバッグトークン（シミュレータ開発）

`enforceAppCheck: true` の関数はシミュレータでは App Check 認証が必要。

**固定デバッグトークンの設定手順:**
1. `ios/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme` の `LaunchAction` に環境変数を追加:
   ```xml
   <EnvironmentVariables>
     <EnvironmentVariable key="FIRAAppCheckDebugToken" value="<UUID>" isEnabled="YES"/>
   </EnvironmentVariable>
   ```
2. [Firebase Console → App Check → iOS アプリ → デバッグトークンを管理](https://console.firebase.google.com/project/my-character-app/appcheck) に同じUUIDを登録
3. これによりシミュレータリセット・アプリ再インストール後もトークンが変わらない

**注意**: このトークンはデバッグビルドのみ有効。リリースビルドでは `AppleAppAttestWithDeviceCheckFallbackProvider` が使用され、ハードウェア認証されるためデバッグトークン不要。

---

*最終更新: 2026-10-07（バッジ診断の `startBadgeQuestion` を追加。`classifyAndExtract` を分類だけにし、`generateCharacterReply` の採点と `badge` を追記）*
