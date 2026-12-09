const OpenAI = require("openai");
const admin = require("firebase-admin");
const {generatePersonalityKey} = require("./generatePersonalityKey");
const {formatBig5WithTraits} = require("../src/prompts/templates");
const {genderLabel} = require("../src/utils/gender");

// Firebase Admin初期化（デフォルトアプリの存在を確認して初期化）
try { admin.app(); } catch (e) { admin.initializeApp(); }
const db = admin.firestore();

/** 性格解析のカテゴリ（アプリの詳細画面の「✨ 人格解析」の5行） */
const CATEGORIES = ["career", "romance", "stress", "learning", "decision"];

const CATEGORY_DESCRIPTIONS = {
  career: "仕事・キャリアスタイル",
  romance: "恋愛・人間関係の特徴",
  stress: "ストレス対処・感情管理",
  learning: "学習・成長アプローチ",
  decision: "意思決定・問題解決スタイル",
};

const MODEL = "gpt-4o-2024-11-20";

/**
 * Big5スコアと性別から性格解析を作って Big5Analysis/{personalityKey} に保存する
 *
 * 同じ性格キーの解析がすでにあれば作らずに返す（全ユーザーで共有）。
 * アプリが表示するのは analysis_100 だけなので、それだけを作る（AIは1回）。
 * 仕様: shared/docs/functions/性格解析仕様書.md
 * @param {Object} big5Scores - Big5スコア（1〜5）
 * @param {string} gender - 性別（「男性」「女性」「male」「female」のどれでもよい）
 * @param {string} apiKey - OpenAI APIキー
 * @param {{overwrite?: boolean}} [options] - overwrite: 既存の解析があっても作り直す
 * @return {Promise<Object>} - 保存した解析データ
 */
async function generateBig5Analysis(big5Scores, gender, apiKey, {overwrite = false} = {}) {
  const personalityKey = generatePersonalityKey(big5Scores, gender);
  const ref = db.collection("Big5Analysis").doc(personalityKey);

  if (!overwrite) {
    const existingDoc = await ref.get();
    if (existingDoc.exists) {
      console.log(`✅ Big5Analysis already exists: ${personalityKey}`);
      return existingDoc.data();
    }
  }

  console.log(`🔄 Generating Big5Analysis: ${personalityKey}`);
  const openai = new OpenAI({apiKey});
  const analysis100 = await generateAnalysis(openai, big5Scores, gender);

  const analysisData = {
    personality_key: personalityKey,
    last_updated: admin.firestore.FieldValue.serverTimestamp(),
    analysis_100: analysis100,
    big5_scores: big5Scores,
    gender: gender,
  };
  // set で丸ごと置き換える（作り直しのときに古い項目を残さない）
  await ref.set(analysisData);

  console.log(`✅ Big5Analysis generated successfully: ${personalityKey}`);
  return analysisData;
}

/**
 * 解析を1回作る（失敗したら3回までやり直す）
 * @param {OpenAI} openai
 * @param {Object} big5Scores
 * @param {string} gender
 * @return {Promise<Object>} - カテゴリごとの解析
 */
async function generateAnalysis(openai, big5Scores, gender) {
  const prompt = createPrompt(big5Scores, gender);
  const maxRetries = 3;
  for (let attempt = 1; attempt <= maxRetries; attempt++) {
    try {
      const response = await openai.chat.completions.create({
        model: MODEL,
        messages: [{role: "user", content: prompt}],
        temperature: 1,
        response_format: {type: "json_object"},
      });

      let content = response.choices[0].message.content.trim();
      // マークダウン記法除去
      if (content.startsWith("```json")) {
        content = content.replace(/^```json\s*/, "").replace(/```$/, "").trim();
      }
      return JSON.parse(content);
    } catch (error) {
      console.error(`❌ Big5Analysis attempt ${attempt} failed:`, error.message);
      if (attempt === maxRetries) {
        throw new Error(`OpenAI API failed after ${maxRetries} attempts: ${error.message}`);
      }
      // 指数バックオフで待機
      await new Promise((resolve) => setTimeout(resolve, Math.pow(2, attempt) * 1000));
    }
  }
}

/**
 * プロンプト
 * @param {Object} big5Scores
 * @param {string} gender
 * @return {string}
 */
function createPrompt(big5Scores, gender) {
  return `以下のBig5性格特性と性別に基づいて、性格解析を生成してください。

Big5スコア (1-5の範囲):
${formatBig5WithTraits(big5Scores)}

性別: ${genderLabel(gender)}
解析の深さ: 総合的な性格解析と深い洞察

以下のカテゴリーについて解析してください:
${CATEGORIES.map((cat) => `- ${CATEGORY_DESCRIPTIONS[cat]}`).join("\n")}

各カテゴリーごとに以下の形式で出力してください:
{
  "career": {
    "personality_type": "この分野での性格タイプを一言で (例: 「協調型リーダー」「慎重な意思決定者」)",
    "detailed_text": "この性格特性がこの分野でどのように現れるか、400-500文字で詳細に説明",
    "key_points": ["特徴1", "特徴2", "特徴3"]
  },
  "romance": {
    "personality_type": "...",
    "detailed_text": "...",
    "key_points": ["...", "...", "..."]
  },
  "stress": {
    "personality_type": "...",
    "detailed_text": "...",
    "key_points": ["...", "...", "..."]
  },
  "learning": {
    "personality_type": "...",
    "detailed_text": "...",
    "key_points": ["...", "...", "..."]
  },
  "decision": {
    "personality_type": "...",
    "detailed_text": "...",
    "key_points": ["...", "...", "..."]
  }
}

重要な注意事項:
- キー名は必ず "career", "romance", "stress", "learning", "decision" を使用してください
- "relationships", "stress_management", "learning_growth", "decision_making" などの別名は使用しないでください
- personality_typeは15文字以内の簡潔な表現
- detailed_textは具体的で実用的な内容にする
- key_pointsは3つの要点を箇条書きで
- 数値（スコア）は出力に含めない
- 自然な日本語で記述
- JSONフォーマットで出力`;
}

module.exports = {generateBig5Analysis, createPrompt};
