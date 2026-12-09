// functions/const/generateCharacterReply.js
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {getOpenAIClient, safeOpenAICall} = require("../src/clients/openai");
const {OPENAI_API_KEY} = require("../src/config/config");
const {OPTIMIZED_PROMPTS, buildPersonalityTraitsFromAxes} = require("../src/prompts/templates");
const firestoreCache = require("../src/utils/firestoreCache");
const {getDream} = require("../src/utils/dreamStore");
const {buildTraitReferenceBlock, CHAT_TRAIT_KEYS} = require("../src/utils/characterTraits");
const {getMemory, formatMemoriesForPrompt} = require("../src/utils/memoryStore");
const {handleAnswer} = require("../src/personality/badgeStore");
const {isPremiumUser} = require("../src/utils/subscription");
const {withUpdateNotice} = require("../src/utils/updateNotice");
const {isFemale} = require("../src/utils/gender");

// 感情判定関数
async function detectEmotion(openai, messageText) {
  try {
    // メッセージが空や短すぎる場合はnormalを返す
    if (!messageText || messageText.trim().length < 3) {
      return "";
    }

    const emotionPrompt = OPTIMIZED_PROMPTS.emotionDetect(messageText);

    const completion = await safeOpenAICall(
        openai.chat.completions.create.bind(openai.chat.completions),
        {
          model: "gpt-4o-mini",
          messages: [{role: "user", content: emotionPrompt}],
        },
    );

    if (!completion || !completion.choices || !completion.choices[0]) {
      console.warn("Invalid emotion detection response");
      return "";
    }

    const emotion = completion.choices[0].message.content.trim().toLowerCase();

    // 有効な感情のみを返す
    const validEmotions = ["normal", "smile", "angry", "cry", "sleep"];
    if (validEmotions.includes(emotion)) {
      return emotion === "normal" ? "" : `_${emotion}`;
    }

    console.warn(`Invalid emotion detected: ${emotion}, using normal`);
    return ""; // normalの場合は空文字
  } catch (error) {
    console.error("Emotion detection error:", error);
    console.error("Error details:", {
      message: error.message,
      code: error.code,
      status: error.status,
    });
    return ""; // エラー時はnormal（空文字）
  }
}

// 統一初期化を使用
const {getFirestore, admin} = require("../src/utils/firebaseInit");

const db = getFirestore();

// ユーザーメッセージの上限。チャット入力欄は100文字までだが、自分会議の結論
// （200-300文字で生成される）をそのまま送る経路があるため、それが収まる長さにする。
// 途中で切ると、AIが「返答」ではなく「切れた文の続き」を書いてしまう。
const USER_MESSAGE_MAX_CHARS = 400;

/**
 * ユーザーメッセージを上限内に収める。上限を超える場合も文の途中では切らず、
 * 直前の句点・感嘆符・疑問符までで打ち切る。
 * @param {string} text 元のメッセージ
 * @return {string} 上限内に収めたメッセージ
 */
function trimMessage(text) {
  if (!text) return "";
  if (text.length <= USER_MESSAGE_MAX_CHARS) return text;
  const head = text.substring(0, USER_MESSAGE_MAX_CHARS);
  const lastBreak = Math.max(
      head.lastIndexOf("。"), head.lastIndexOf("！"), head.lastIndexOf("？"));
  return lastBreak > 0 ? head.substring(0, lastBreak + 1) : head;
}

// フェーズ別 max_completion_tokens（日本語 ~1.5chars/token + バッファ）
function getMaxTokensForPhase(phase) {
  if (phase === 2) return 250; // ~150文字
  if (phase === 3) return 350; // ~220文字
  return 200;                  // ~120文字 (phase 1)
}

// 最適化されたプロンプト生成関数（BIG5詳細形式を使用）
function buildCharacterPrompt(big5, gender, dreamText, userMessage, meetingContext, traitsOverride = null, phase = 1, openerContext = null, memoryContext = null, traitContext = null, badgeContext = null, askedLastTime = false) {
  // Android度計算（将来的な利用のため残す）
  const androidScore = (6 - big5.agreeableness) + (6 - big5.extraversion) +
      (6 - big5.neuroticism);

  // タイプ判定（将来的な利用のため残す）
  let type; let style; let question;

  if (androidScore >= 9) {
    type = "AI";
    style = isFemale(gender) ?
        "logical,friendly,sys terms" : "logical,systematic,clear steps";
    question = isFemale(gender) ? "info gather Q+" : "param check Q+";
  } else if (androidScore <= 6) {
    type = "Human";
    style = isFemale(gender) ?
        "empathy,support,feelings" : "solve,advise,encourage";
    question = "feelings Q+";
  } else {
    type = "Learning";
    style = isFemale(gender) ?
        "logic+emotion,sys+feel mix" : "efficient+warm,logic+care";
    question = "info+emotion Q+";
  }

  // BIG5詳細形式を使用した新しいプロンプト（5軸スコアがある場合はtraitsOverrideを優先）
  return OPTIMIZED_PROMPTS.characterReply(type, gender, big5, dreamText, userMessage, style, question, meetingContext, traitsOverride, phase, openerContext, memoryContext, traitContext, badgeContext, askedLastTime);
}

// 無意味な入力を検出する関数
function isMeaninglessInput(message) {
  const text = message.trim();

  // 3文字未満
  if (text.length < 3) return true;

  // 同じ文字の繰り返し (あああ、うう、www等)
  if (/^(.)\1+$/.test(text)) return true;

  // 記号のみ
  if (/^[!?！？。、\s]+$/.test(text)) return true;

  // 母音のみの繰り返し (あいうえお等)
  if (/^[あいうえおアイウエオ]+$/.test(text) && text.length <= 5) return true;

  return false;
}

// フォールバック返答をランダムに取得
function getRandomFallbackReply(gender) {
  const fallbackReplies = isFemale(gender) ? [
    "ん？どうしたの？",
    "何か言いたいことある？",
    "うーん、よく聞こえなかったかも",
    "もう少し詳しく教えて？",
    "どうしたの？何かあった？",
    "え、なになに？",
  ] : [
    "ん？どうした？",
    "何か言いたいことある？",
    "うーん、よく聞こえなかったかも",
    "もう少し詳しく教えて？",
    "どうした？何かあった？",
    "え、なになに？",
  ];

  const randomIndex = Math.floor(Math.random() * fallbackReplies.length);
  return fallbackReplies[randomIndex];
}

exports.generateCharacterReply = onCall(
    {
      region: "asia-northeast1",
      memory: "1GiB",
      timeoutSeconds: 300,
      minInstances: 0,
      enforceAppCheck: true,
    },
    async (request) => {
      if (!request.auth) {
        throw new HttpsError("unauthenticated", "認証が必要です");
      }
      const {data} = request;
      if (data.userId && request.auth.uid !== data.userId) {
        throw new HttpsError("permission-denied", "ユーザーIDが一致しません");
      }
      try {
        const {characterId, userMessage, userId, chatHistory, meetingContext, openerContext, phase = 1, appVersion} = data;
        console.log(`🔍 generateCharacterReply called: userId=${userId} characterId=${characterId} phase=${phase} msg="${userMessage?.substring(0,30)}"`);
        if (!characterId || !userMessage || !userId) {
          console.error(`❌ Missing params: characterId=${characterId} userId=${userId} userMessage=${userMessage}`);
          return {reply: "一時的なエラーが発生しました。再起動してみてください。", voiceUrl: "", error: true};
        }

        const openai = getOpenAIClient(OPENAI_API_KEY.value().trim());

        // バッジ診断の質問に答えてもらっている間は、返答の前に採点する。
        // 結果（足りない点を聞き返す・締める・普段の会話に戻す）を返答の生成に渡すため。
        // 回答中は「うん」などの短い返事も締めの判断に使うので、無意味な入力の判定より先に行う
        const badge = await handleAnswer(userId, trimMessage(userMessage), openai);

        // 無意味な入力を検出してフォールバック返答を返す
        if (!badge && isMeaninglessInput(userMessage)) {
          console.log(`🚫 Meaningless input detected: "${userMessage}"`);

          // キャラクター情報を取得（genderのみ必要・キャッシュ利用）
          const _charDetailKey = `charDetail_${userId}_${characterId}`;
          let _charDetailData = firestoreCache.get(_charDetailKey);
          if (_charDetailData === undefined) {
            const snap = await db.collection("users").doc(userId)
                .collection("characters").doc(characterId)
                .collection("details").doc("current").get();
            _charDetailData = snap.exists ? snap.data() : null;
            firestoreCache.set(_charDetailKey, _charDetailData);
          }

          const gender = _charDetailData ? _charDetailData.gender || "neutral" : "neutral";

          const fallbackReply = getRandomFallbackReply(gender);

          return {
            reply: fallbackReply,
            isBig5Question: false,
            emotion: "", // 通常表情
          };
        }

        // キャラクター詳細はキャッシュ利用（5分TTL）
        const charDetailKey = `charDetail_${userId}_${characterId}`;
        let charData = firestoreCache.get(charDetailKey);
        if (charData === undefined) {
          const snap = await db.collection("users").doc(userId)
              .collection("characters").doc(characterId)
              .collection("details").doc("current").get();
          if (!snap.exists) {
            console.error(`❌ Character details not found: userId=${userId} characterId=${characterId}`);
            return {reply: "キャラクター情報が見つかりません。再起動してください。", voiceUrl: "", error: true};
          }
          charData = snap.data();
          firestoreCache.set(charDetailKey, charData);
        } else if (charData === null) {
          console.error(`❌ Character details cache null: userId=${userId} characterId=${characterId}`);
          return {reply: "キャラクター情報が見つかりません。再起動してください。", voiceUrl: "", error: true};
        }


        const big5 = charData.confirmedBig5Scores || {
          openness: 3,
          conscientiousness: 3,
          extraversion: 3,
          agreeableness: 3,
          neuroticism: 3
        };
        const gender = charData.gender || "neutral";

        // 5軸スコアがある場合は5軸ベースの性格特性を優先使用
        const axisScores = charData.axisScores || null;
        const axisTraitsOverride = axisScores
          ? buildPersonalityTraitsFromAxes(axisScores, charData.element || null, charData.typeName || null)
          : null;

        // 夢は本人限定の dream/current から取得（未移行ユーザーは details.dream にフォールバック）
        const dreamCacheKey = `dream_${userId}_${characterId}`;
        let dreamValue = firestoreCache.get(dreamCacheKey);
        if (dreamValue === undefined) {
          dreamValue = await getDream(userId, characterId, charData);
          firestoreCache.set(dreamCacheKey, dreamValue);
        }

        const dreamText = dreamValue ?
        `なお、このキャラクターの夢は「${dreamValue}」です。` :
        "なお、このキャラクターの夢はまだ決まっていません。";

        // キャラクターが覚えていること（日記生成時に抽出したもの）。
        // 会話履歴は直近2往復しか渡していないため、昨日以前の話はここでしか思い出せない。
        // 件数を固定しているので、使い続けてもプロンプトは伸びない。
        const memoryCacheKey = `memory_${userId}_${characterId}`;
        let memoryContext = firestoreCache.get(memoryCacheKey);
        if (memoryContext === undefined) {
          const memory = await getMemory(userId, characterId);
          memoryContext = formatMemoriesForPrompt(memory.items);
          firestoreCache.set(memoryCacheKey, memoryContext);
        }

        // 趣味・元気が出ること・嫌いなことなど（性格タイプから生成した属性）。
        // 話題に関係するときだけ使う条件を同じブロックに書いている
        const traitContext = buildTraitReferenceBlock(charData, CHAT_TRAIT_KEYS);

        // Android度を計算し、プロンプトを生成（5軸スコアがある場合は5軸特性を優先）
        const badgeContext = badge ? badge.badgeContext : null;
        // 直前の返答で質問していたら、続けて質問させない（質問攻めにしない）。履歴は古い順
        const lastReply = Array.isArray(chatHistory) && chatHistory.length > 0 ?
          String(chatHistory[chatHistory.length - 1].aiResponse || "") : "";
        const askedLastTime = /[？?]/.test(lastReply);
        const prompt = buildCharacterPrompt(
            big5, gender, dreamText, userMessage, meetingContext, axisTraitsOverride, phase, openerContext,
            memoryContext || null, traitContext || null, badgeContext, askedLastTime);

        // サブスクリプション状態に基づくモデル選択（有料ユーザーは最新モデル）。
        // アプリから送られる isPremium は改ざんできるため使わず、サーバーで判定する
        const isPremium = await isPremiumUser(userId);
        const model = isPremium ? "gpt-4o-2024-11-20" : "gpt-4o-mini";

        // 会話履歴を含むメッセージ配列を構築
        const messages = [
          {role: "system", content: prompt},
        ];

        // 会話履歴を追加（最大2件）
        if (chatHistory && Array.isArray(chatHistory)) {
          chatHistory.forEach((history) => {
            if (history.userMessage && history.aiResponse) {
              messages.push(
                  {role: "user", content: history.userMessage.substring(0, 100)},
                  {role: "assistant", content: history.aiResponse.substring(0, 100)},
              );
            }
          });
        }

        // 新しいユーザーメッセージを追加
        messages.push({
          role: "user",
          content: trimMessage(userMessage),
        });

        const completion = await safeOpenAICall(
            openai.chat.completions.create.bind(openai.chat.completions),
            {
              model: model,
              messages: messages,
              // バッジの質問中は短く返す（phase 1 と同じ長さ）
              max_completion_tokens: getMaxTokensForPhase(badgeContext ? 1 : phase),
            },
        );

        const content = completion.choices[0].message.content;
        const finishReason = completion.choices[0].finish_reason;
        const refusal = completion.choices[0].message.refusal;
        const usage = completion.usage || {};
        console.log(`📊 Token usage: input=${usage.prompt_tokens} output=${usage.completion_tokens} reasoning=${usage.completion_tokens_details?.reasoning_tokens ?? 0} total=${usage.total_tokens}`);
        const reply = content ? content.trim() : '';
        if (!reply) {
          console.warn(`⚠️ Empty reply from OpenAI: finish_reason=${finishReason} refusal=${refusal} content=${JSON.stringify(content)}`);
          const fallback = isFemale(charData.gender) ? "ごめん、うまく言葉が出てこなかったみたい。もう一度話しかけてみて？" : "ごめん、うまく言葉が出てこなかった。もう一度話しかけてみて？";
          const badgeResult = badge ? await badge.commit(fallback) : null;
          return {reply: fallback, voiceUrl: "", badge: badgeResult};
        }
        console.log(`✅ generateCharacterReply success: reply="${reply.substring(0, 50)}" finish=${finishReason}`);

        // バッジの状態を保存する（採点できたバッジ・次の質問・診断の結果を返す）
        const badgeResult = badge ? await badge.commit(reply) : null;

        return {
          // 古い版（appVersion を送らない）には、1日1回アップデートの案内を添える
          reply: await withUpdateNotice(db, userId, typeof appVersion === "string" ? appVersion.slice(0, 20) : "", reply),
          voiceUrl: "",
          badge: badgeResult,
        };
      } catch (e) {
        console.error("🔥 Error in generateCharacterReply:", e);
        console.error("🔥 Error stack:", e.stack);
        console.error("🔥 Error message:", e.message);
        console.error("🔥 Request data:", {
          characterId: data.characterId,
          userMessage: data.userMessage,
          userId: data.userId,
        });

        // エラーの種類に応じて適切なメッセージを返す
        // アプリ側の期待形式に合わせてreplyとvoiceUrlを必ず含む
        if (e.message && e.message.includes("OpenAI")) {
          return {
            reply: "AI サービスでエラーが発生しました。しばらくお待ちください。",
            voiceUrl: "",
            error: true,
          };
        } else if (e.message && e.message.includes("Voice")) {
          return {
            reply: "申し訳ございません。音声生成中にエラーが発生しました。",
            voiceUrl: "",
            error: true,
          };
        } else if (e.message && e.message.includes("CharacterDetail")) {
          return {
            reply: "キャラクター情報が見つかりません。再起動してください。",
            voiceUrl: "",
            error: true,
          };
        } else {
          return {
            reply: `一時的なエラーが発生しました。もう一度お試しください。(${e.message})`,
            voiceUrl: "",
            error: true,
          };
        }
      }
    },
);
