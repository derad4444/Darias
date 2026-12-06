const {pushBody} = require('../announcementPush');

describe('お知らせの通知の本文', () => {
  test('改行や連続した空白は1つの空白にまとめる', () => {
    expect(pushBody('一部の方で\n\nチャットが  返ってきません')).toBe('一部の方で チャットが 返ってきません');
  });
  test('80文字を超えたら79文字＋…にする', () => {
    const text = 'あ'.repeat(100);
    expect(pushBody(text)).toBe('あ'.repeat(79) + '…');
    expect(pushBody('い'.repeat(80))).toBe('い'.repeat(80));
  });
  test('本文が無くても落ちない', () => {
    expect(pushBody(undefined)).toBe('');
  });
});
