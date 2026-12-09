const {
  normalizeState, planQuestion, applyQuestionStart, applyScore,
  computeAxisScores, isRoundComplete, growthLevelOf, PREFIX_REASK, PREFIX_RETAKE_SUGGEST,
} = require('../badgeState');
const {stageFromLevel, growthLevelOfUser} = require('../growthLevel');
const {slotsOfRound, badgeOfSlot, BADGES} = require('../badgeQuestions');
const {normalizeResult} = require('../badgeScoring');

const DAY = 24 * 60 * 60 * 1000;
const seq = () => {
  let i = 0;
  return () => ((i++ * 0.37) % 1);
};

/** 質問を出して、指定の点数で答えたことにする */
function answer(state, opts, score, now) {
  const plan = planQuestion(state, opts, now, seq());
  const started = applyQuestionStart(state, plan, now);
  const {state: next, diagnose} = applyScore(started, started.active, {score, sub: {}}, now);
  return {state: {...next, active: null}, diagnose, plan};
}

describe('出題', () => {
  test('第1弾が終わるまで第2弾は出ない', () => {
    let s = normalizeState(null);
    for (let i = 0; i < 10; i++) {
      const r = answer(s, {source: 'opener'}, 1, 1000);
      expect(r.plan.slotKey.startsWith('r1_')).toBe(true);
      s = r.state;
    }
    expect(isRoundComplete(s, 1)).toBe(true);
    const plan = planQuestion(s, {source: 'opener'}, 1000, seq());
    expect(plan.slotKey.startsWith('r2_')).toBe(true);
  });

  test('第1弾が終わっていなければ第2弾のバッジはタップしても出ない', () => {
    const s = normalizeState(null);
    expect(planQuestion(s, {source: 'badge', badgeKey: 'r2_energy'}, 0, seq())).toBeNull();
  });

  test('答えが確定しなかった質問は同じ質問を前置きつきで出し直す', () => {
    let s = normalizeState(null);
    const plan = planQuestion(s, {source: 'opener'}, 0, seq());
    s = applyQuestionStart(s, plan, 0);
    s = {...s, active: null}; // 確定しないまま終わった
    const again = planQuestion(s, {source: 'opener'}, DAY, seq());
    expect(again.questionId).toBe(plan.questionId);
    expect(again.prefix).toBe(PREFIX_REASK);
  });

  test('同じバッジの2枠には別の質問が出る', () => {
    let s = normalizeState(null);
    const r1 = answer(s, {source: 'badge', badgeKey: 'r1_energy'}, 1, 0);
    s = r1.state;
    const plan2 = planQuestion(s, {source: 'badge', badgeKey: 'r1_energy'}, 0, seq());
    expect(plan2.slotKey).not.toBe(r1.plan.slotKey);
    expect(plan2.questionId).not.toBe(r1.plan.questionId);
  });
});

describe('成長段階', () => {
  test('5問ごとに段階が上がり、上がったときだけ計算し直す', () => {
    let s = normalizeState(null);
    const diagnoses = [];
    for (let i = 0; i < 20; i++) {
      const r = answer(s, {source: 'opener'}, 2, 1000);
      s = r.state;
      diagnoses.push(r.diagnose);
    }
    expect(diagnoses.filter(Boolean)).toEqual([1, 2, 3, 4]);
    expect([diagnoses[4], diagnoses[9], diagnoses[14], diagnoses[19]]).toEqual([1, 2, 3, 4]);
    expect(growthLevelOf(s)).toBe(4);
  });

  test('各バッジの1問目を先に全部出す（最初の5問は5軸に1問ずつ）', () => {
    let s = normalizeState(null);
    const axes = [];
    for (let i = 0; i < 5; i++) {
      const r = answer(s, {source: 'opener'}, 1, 0);
      axes.push(BADGES[badgeOfSlot(r.plan.slotKey)].axis);
      s = r.state;
    }
    expect(new Set(axes).size).toBe(5);
    expect(growthLevelOf(s)).toBe(1);
  });

  test('同じ軸に2問答えても、ほかの軸が0問なら段階は上がらない', () => {
    let s = normalizeState(null);
    s = answer(s, {source: 'badge', badgeKey: 'r1_energy'}, 1, 0).state;
    const r = answer(s, {source: 'badge', badgeKey: 'r1_energy'}, 1, 0);
    expect(r.diagnose).toBeNull();
    expect(growthLevelOf(r.state)).toBe(0);
  });

  test('古い版向けの growthStage は意味を変えずに書く', () => {
    expect([0, 1, 2, 3, 4].map(stageFromLevel)).toEqual([0, 0, 1, 1, 2]);
    expect(growthLevelOfUser({growthStage: 1})).toBe(2);
    expect(growthLevelOfUser({growthStage: 2})).toBe(4);
    expect(growthLevelOfUser({growthLevel: 1, growthStage: 0})).toBe(1);
    expect(growthLevelOfUser({})).toBe(0);
    // 古い版の性格のリセットは growthStage だけを0に戻す
    expect(growthLevelOfUser({growthLevel: 4, growthStage: 0})).toBe(0);
    expect(growthLevelOfUser({growthLevel: 3, growthStage: 1})).toBe(3);
  });
});

describe('診断', () => {

  test('0点は中間として有効で、軸スコアは平均÷2', () => {
    const s = normalizeState({slots: Object.fromEntries(slotsOfRound(1).map((k) => {
      const axis = BADGES[badgeOfSlot(k)].axis;
      const score = axis === 'energy' ? (k.endsWith('_a') ? 2 : 0) : 0;
      return [k, {questionId: 'x', axis, round: 1, score, answeredAt: 0}];
    }))});
    const scores = computeAxisScores(s, 1);
    expect(scores.energy).toBeCloseTo(0.5);
    expect(scores.judgment).toBe(0);
  });
});

describe('答え直し', () => {
  function fullRound1(score) {
    let s = normalizeState(null);
    for (let i = 0; i < 10; i++) s = answer(s, {source: 'opener'}, score, 0).state;
    return s;
  }

  test('2枠そろうまで今の回答は置き換わらない', () => {
    let s = fullRound1(-2);
    const r1 = answer(s, {source: 'badge', badgeKey: 'r1_energy'}, 2, DAY);
    expect(r1.plan.isRetake).toBe(true);
    expect(r1.diagnose).toBeNull();
    expect(computeAxisScores(r1.state, 1).energy).toBe(-1);
    s = r1.state;
    const r2 = answer(s, {source: 'opener'}, 2, DAY);
    expect(badgeOfSlot(r2.plan.slotKey)).toBe('r1_energy'); // 答え直しを先に終わらせる
    expect(r2.diagnose).toBe(2);
    expect(computeAxisScores(r2.state, 1).energy).toBe(1);
    expect(r2.state.retake).toBeNull();
  });

  test('枠を1つ指定すると、その1問だけで答え直しが終わる（アプリの4段階のバッジ）', () => {
    const s = fullRound1(-2);
    const r = answer(s, {source: 'badge', badgeKey: 'r1_energy', slotKey: 'r1_energy_b'}, 2, DAY);
    expect(r.plan.isRetake).toBe(true);
    expect(r.plan.slotKey).toBe('r1_energy_b');
    expect(r.diagnose).toBe(2);
    expect(r.state.retake).toBeNull();
    expect(r.state.slots.r1_energy_b.score).toBe(2);
    expect(r.state.slots.r1_energy_a.score).toBe(-2);
    expect(computeAxisScores(r.state, 1).energy).toBe(0);
  });

  test('答えていない枠を指定したら、ふつうに未回答の枠を出す', () => {
    const s = normalizeState(null);
    const plan = planQuestion(s, {source: 'badge', badgeKey: 'r1_energy', slotKey: 'r1_energy_a'}, 0, seq());
    expect(plan.isRetake).toBe(false);
    expect(badgeOfSlot(plan.slotKey)).toBe('r1_energy');
  });

  test('最後に答えてから180日たつと最初の話題で答え直しを提案する', () => {
    let s = fullRound1(1);
    for (let i = 0; i < 10; i++) s = answer(s, {source: 'opener'}, 1, 0).state;
    expect(planQuestion(s, {source: 'opener'}, 100 * DAY, seq())).toBeNull();
    const plan = planQuestion(s, {source: 'opener'}, 181 * DAY, seq());
    expect(plan.isRetake).toBe(true);
    expect(plan.prefix).toBe(PREFIX_RETAKE_SUGGEST);
  });
});

describe('採点結果の整形', () => {
  test('1回目の返事でも、読み取れれば確定する（聞き返さない）', () => {
    expect(normalizeResult({score: 2, scoreReady: true}, 'energy').scoreReady).toBe(true);
    expect(normalizeResult({score: 2, scoreReady: false}, 'energy').scoreReady).toBe(false);
  });
  test('null は確定させない・範囲外は捨てる・自軸の sub は捨てる', () => {
    expect(normalizeResult({score: null, scoreReady: true}, 'energy').scoreReady).toBe(false);
    expect(normalizeResult({score: 5}, 'energy').score).toBeNull();
    const r = normalizeResult({score: 0, scoreReady: true, sub: {energy: 1, processing: -1, foo: 2}}, 'energy');
    expect(r.score).toBe(0);
    expect(r.scoreReady).toBe(true);
    expect(r.sub).toEqual({processing: -1});
  });
});
