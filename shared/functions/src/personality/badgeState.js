// バッジ診断の状態を扱う純粋な関数（Firestore には触らない）
// 状態は users/{uid}/personalityBadges/current に1文書で持つ。
// 設計: shared/docs/functions/バッジ診断_設計書.md

const {
  BADGES, AXES, SLOT_SUFFIXES,
  questionsOfBadge, badgeOfSlot, slotsOfRound,
} = require('./badgeQuestions');

// 最後に答えてからこの日数がたったバッジは、最初の話題で答え直しを提案する
const RETAKE_SUGGEST_DAYS = 180;
// 最後のやり取りからこの時間がたった回答中の状態は、終わったものとして扱う
const ACTIVE_STALE_MS = 6 * 60 * 60 * 1000;

const PREFIX_REASK = 'この前の質問、もう一度聞いてもいい？';
const PREFIX_RETAKE_SUGGEST = '久しぶりに聞いてもいい？';

/** 状態の初期値を補う */
function normalizeState(raw) {
  const s = raw || {};
  return {
    slots: s.slots || {},
    assigned: s.assigned || {},
    askedQuestionIds: Array.isArray(s.askedQuestionIds) ? s.askedQuestionIds : [],
    retake: s.retake || null,
    active: s.active || null,
    round1CompletedAt: s.round1CompletedAt || null,
    round2CompletedAt: s.round2CompletedAt || null,
  };
}

/** Timestamp / Date / ミリ秒をミリ秒にする */
function toMillis(v) {
  if (!v) return 0;
  if (typeof v === 'number') return v;
  if (typeof v.toMillis === 'function') return v.toMillis();
  if (v instanceof Date) return v.getTime();
  return 0;
}

function isRoundComplete(state, round) {
  return slotsOfRound(round).every((k) => state.slots[k]);
}

// 成長段階の上限（4=大人。各軸4問）
const MAX_GROWTH_LEVEL = 4;

/** 軸ごとの回答数（採点できた枠の数） */
function answeredCountsByAxis(state) {
  const counts = Object.fromEntries(AXES.map((a) => [a, 0]));
  for (const round of [1, 2]) {
    for (const k of slotsOfRound(round)) {
      const e = state.slots[k];
      if (e && typeof e.score === 'number') counts[BADGES[badgeOfSlot(k)].axis] += 1;
    }
  }
  return counts;
}

/**
 * バッジの回答から決まる成長段階（0〜4）
 * 5軸それぞれの回答数のうち、いちばん少ない数。5問・10問・15問・20問で上がる
 * 0=赤ちゃん 1=仮の元素の赤ちゃん 2=幼少期 3=少年期 4=大人
 * 設計: shared/docs/functions/成長5段階_設計書.md
 */
function growthLevelOf(state) {
  const counts = answeredCountsByAxis(state);
  return Math.min(MAX_GROWTH_LEVEL, ...AXES.map((a) => counts[a]));
}

/** 回答中の状態が今も有効か */
function isActiveFresh(active, now) {
  if (!active) return false;
  return now - toMillis(active.updatedAt) < ACTIVE_STALE_MS;
}

/** 枠の「割り当て」のキー。答え直しは本来の枠と分けて持つ */
function assignKey(slotKey, isRetake) {
  return isRetake ? `retake_${slotKey}` : slotKey;
}

/**
 * 枠に出す質問を選ぶ
 * まだ出していない質問からランダムに選ぶ。同じバッジのもう一方の枠と同じ質問は避ける。
 * 出し切っていたら、一番前に出した質問から再利用する。
 */
function chooseQuestionId(state, slotKey, isRetake, random) {
  const badgeKey = badgeOfSlot(slotKey);
  const sibling = SLOT_SUFFIXES
      .map((s) => `${badgeKey}_${s}`)
      .filter((k) => k !== slotKey);
  const avoid = new Set();
  for (const k of sibling) {
    const a = state.assigned[assignKey(k, isRetake)];
    if (a) avoid.add(a.questionId);
    if (!isRetake && state.slots[k]) avoid.add(state.slots[k].questionId);
    if (isRetake && state.retake && state.retake.answers && state.retake.answers[k]) {
      avoid.add(state.retake.answers[k].questionId);
    }
  }
  // 答え直しでは、今の回答と同じ質問を避ける
  if (isRetake) {
    for (const s of SLOT_SUFFIXES) {
      const cur = state.slots[`${badgeKey}_${s}`];
      if (cur) avoid.add(cur.questionId);
    }
  }

  const pool = questionsOfBadge(badgeKey).filter((id) => !avoid.has(id));
  const asked = new Set(state.askedQuestionIds);
  const fresh = pool.filter((id) => !asked.has(id));
  if (fresh.length > 0) return fresh[Math.floor(random() * fresh.length)];
  // 出し切ったら、一番前に出した質問から
  const oldest = state.askedQuestionIds.find((id) => pool.includes(id));
  return oldest || pool[0];
}

/** 答え直しの状態で、まだ答えていない枠 */
function retakeOpenSlots(state) {
  if (!state.retake) return [];
  const answers = state.retake.answers || {};
  // retake.slots があればその枠だけ（1問の答え直し。アプリの4段階のバッジ）。
  // 無ければバッジの2枠とも（古い版のアプリ・半年たった答え直しの提案）
  const slots = Array.isArray(state.retake.slots) ?
    state.retake.slots :
    SLOT_SUFFIXES.map((s) => `${state.retake.badge}_${s}`);
  return slots.filter((k) => !answers[k]);
}

/**
 * 未回答の枠（第1弾が終わるまで第2弾は出さない）
 * 回答数がいちばん少ない軸の枠だけを返す。5問ごとに成長するので、各バッジの1問目を
 * 先に全部出す（同じ軸に2問続けて答えても段階は上がらない）
 */
function openSlots(state) {
  const counts = answeredCountsByAxis(state);
  for (const round of [1, 2]) {
    const open = slotsOfRound(round).filter((k) => !state.slots[k]);
    if (open.length === 0) continue;
    const axisOf = (k) => BADGES[badgeOfSlot(k)].axis;
    const fewest = Math.min(...open.map((k) => counts[axisOf(k)]));
    return open.filter((k) => counts[axisOf(k)] === fewest);
  }
  return [];
}

/** 最後に答えてから RETAKE_SUGGEST_DAYS 以上たったバッジのうち、一番古いもの */
function staleBadge(state, now) {
  let oldest = null;
  let oldestAt = Infinity;
  for (const badgeKey of Object.keys(BADGES)) {
    const times = SLOT_SUFFIXES.map((s) => state.slots[`${badgeKey}_${s}`])
        .filter(Boolean).map((e) => toMillis(e.answeredAt));
    if (times.length < SLOT_SUFFIXES.length) continue;
    const latest = Math.max(...times);
    if (now - latest >= RETAKE_SUGGEST_DAYS * 24 * 60 * 60 * 1000 && latest < oldestAt) {
      oldest = badgeKey;
      oldestAt = latest;
    }
  }
  return oldest;
}

/** 候補の枠から1つ選ぶ。出題済みで答えを待っている枠を優先し、直前と同じバッジは避ける */
function pickSlot(state, candidates, isRetake, random) {
  const list = candidates;
  const pending = list.filter((k) => state.assigned[assignKey(k, isRetake)]);
  if (pending.length > 0) return pending[0];
  return list[Math.floor(random() * list.length)];
}

/**
 * 次に出す質問を決める（状態は変えない）
 * @param {object} state normalizeState 済みの状態
 * @param {object} opts
 *   source: 'opener'（最初の話題） | 'badge'（バッジ画面から）
 *   badgeKey: source='badge' のときのバッジ
 * @return {object|null} {slotKey, questionId, isRetake, startRetake, prefix}
 */
function planQuestion(state, opts, now, random = Math.random) {
  const {source, badgeKey, slotKey: requestedSlot} = opts;

  const build = (slotKey, isRetake, prefixOverride, startRetake = null, retakeSlots = null) => {
    const a = state.assigned[assignKey(slotKey, isRetake)];
    const questionId = a ? a.questionId : chooseQuestionId(state, slotKey, isRetake, random);
    let prefix = prefixOverride || '';
    // 前に出して答えが確定しなかった質問は、前置きを付けて聞き直す
    if (a && a.askCount >= 1 && source !== 'badge') prefix = PREFIX_REASK;
    return {slotKey, questionId, isRetake, startRetake, retakeSlots, prefix};
  };

  if (source === 'badge') {
    const badge = BADGES[badgeKey];
    if (!badge) return null;
    if (badge.round === 2 && !isRoundComplete(state, 1)) return null;
    // 答えた枠を1つ指定されたら、その1問だけを答え直す（アプリの4段階のバッジ）
    if (requestedSlot && badgeOfSlot(requestedSlot) === badgeKey && state.slots[requestedSlot]) {
      const r = state.retake;
      const sameRetake = r && r.badge === badgeKey && Array.isArray(r.slots) &&
        r.slots.length === 1 && r.slots[0] === requestedSlot;
      return sameRetake ?
        build(requestedSlot, true, '') :
        build(requestedSlot, true, '', badgeKey, [requestedSlot]);
    }
    const open = SLOT_SUFFIXES.map((s) => `${badgeKey}_${s}`).filter((k) => !state.slots[k]);
    if (open.length > 0) return build(pickSlot(state, open, false, random), false);
    // 取得済みのバッジは答え直し
    if (state.retake && state.retake.badge === badgeKey) {
      const ro = retakeOpenSlots(state);
      if (ro.length > 0) return build(pickSlot(state, ro, true, random), true);
    }
    const slotKey = `${badgeKey}_${SLOT_SUFFIXES[0]}`;
    return build(slotKey, true, '', badgeKey);
  }

  // 答え直しの途中なら、先にそれを終わらせる
  const ro = retakeOpenSlots(state);
  if (ro.length > 0) return build(pickSlot(state, ro, true, random), true);

  const open = openSlots(state);
  if (open.length > 0) return build(pickSlot(state, open, false, random), false);

  // 全部答えた人には、半年たったバッジの答え直しを最初の話題でだけ提案する
  if (source === 'opener') {
    const stale = staleBadge(state, now);
    if (stale) {
      return build(`${stale}_${SLOT_SUFFIXES[0]}`, true, PREFIX_RETAKE_SUGGEST, stale);
    }
  }
  return null;
}

/**
 * planQuestion の結果を状態に反映する（質問を出したことにする）
 * @return {object} 新しい状態（引数は変えない）
 */
function applyQuestionStart(state, plan, now) {
  const next = JSON.parse(JSON.stringify(state));
  if (plan.startRetake) {
    const slotsOf = (r) => JSON.stringify((r && r.slots) || null);
    const changed = !next.retake || next.retake.badge !== plan.startRetake ||
      slotsOf(next.retake) !== JSON.stringify(plan.retakeSlots || null);
    // 別の答え直しが途中なら、それは捨てて新しく始める
    if (next.retake && changed) {
      for (const s of SLOT_SUFFIXES) delete next.assigned[assignKey(`${next.retake.badge}_${s}`, true)];
    }
    if (changed) {
      next.retake = {badge: plan.startRetake, answers: {}};
      if (plan.retakeSlots) next.retake.slots = plan.retakeSlots;
    }
  }
  const key = assignKey(plan.slotKey, plan.isRetake);
  const prev = next.assigned[key];
  next.assigned[key] = {
    questionId: plan.questionId,
    askedAt: now,
    askCount: prev ? (prev.askCount || 0) + 1 : 1,
  };
  next.askedQuestionIds = next.askedQuestionIds.filter((id) => id !== plan.questionId);
  next.askedQuestionIds.push(plan.questionId);
  next.active = {
    slotKey: plan.slotKey,
    questionId: plan.questionId,
    isRetake: plan.isRetake,
    startedAt: now,
    updatedAt: now,
    turns: [],
    scored: false,
  };
  return next;
}

/**
 * 採点できた回答を状態に保存する
 * @return {{state: object, diagnose: number|null}} diagnose は性格を計算し直すときの成長段階（1〜4）。
 *   段階が上がったとき・答え直しが終わったとき（段階1以上）に返す。計算し直さないなら null
 */
function applyScore(state, active, result, now) {
  const next = JSON.parse(JSON.stringify(state));
  const axis = BADGES[badgeOfSlot(active.slotKey)].axis;
  const round = BADGES[badgeOfSlot(active.slotKey)].round;
  const entry = {
    questionId: active.questionId,
    axis,
    round,
    score: result.score,
    sub: result.sub || {},
    answeredAt: now,
  };
  delete next.assigned[assignKey(active.slotKey, active.isRetake)];

  let diagnose = null;
  const prevLevel = growthLevelOf(next);
  if (active.isRetake) {
    if (!next.retake || next.retake.badge !== badgeOfSlot(active.slotKey)) {
      next.retake = {badge: badgeOfSlot(active.slotKey), answers: {}};
    }
    next.retake.answers[active.slotKey] = entry;
    // 2枠そろったら置き換える（片方だけ新しい状態で診断を動かさない）
    if (retakeOpenSlots(next).length === 0) {
      for (const [k, v] of Object.entries(next.retake.answers)) next.slots[k] = v;
      next.retake = null;
      const level = growthLevelOf(next);
      if (level >= 1) diagnose = level;
    }
  } else {
    next.slots[active.slotKey] = entry;
    if (round === 1 && !next.round1CompletedAt && isRoundComplete(next, 1)) next.round1CompletedAt = now;
    if (round === 2 && !next.round2CompletedAt && isRoundComplete(next, 2)) next.round2CompletedAt = now;
    const level = growthLevelOf(next);
    if (level > prevLevel) diagnose = level;
  }
  return {state: next, diagnose};
}

/**
 * バッジの回答から5軸スコアを計算する（-1.0〜+1.0）
 * 軸スコア = その軸の回答の score の平均 ÷ 2
 * 答えた枠はすべて使う（第2弾は第1弾がそろってから出すので、段階に応じて5〜20問になる）
 * @param {object} state 状態
 * @param {number} rounds 使う弾の数（既定は2＝答えた枠すべて）
 */
function computeAxisScores(state, rounds = 2) {
  const sums = Object.fromEntries(AXES.map((a) => [a, 0]));
  const counts = Object.fromEntries(AXES.map((a) => [a, 0]));
  for (let round = 1; round <= rounds; round++) {
    for (const k of slotsOfRound(round)) {
      const e = state.slots[k];
      if (!e || typeof e.score !== 'number') continue;
      sums[e.axis] += e.score;
      counts[e.axis] += 1;
    }
  }
  const scores = {};
  for (const a of AXES) scores[a] = counts[a] > 0 ? (sums[a] / counts[a]) / 2 : 0;
  return scores;
}

/** バッジの進み具合（そのバッジで何枠答えたか） */
function badgeProgress(state, badgeKey) {
  return SLOT_SUFFIXES.filter((s) => state.slots[`${badgeKey}_${s}`]).length;
}

module.exports = {
  RETAKE_SUGGEST_DAYS,
  ACTIVE_STALE_MS,
  PREFIX_REASK,
  PREFIX_RETAKE_SUGGEST,
  normalizeState,
  toMillis,
  isRoundComplete,
  MAX_GROWTH_LEVEL,
  growthLevelOf,
  isActiveFresh,
  planQuestion,
  applyQuestionStart,
  applyScore,
  computeAxisScores,
  badgeProgress,
  answeredCountsByAxis,
};
