const {normalizeGender, genderLabel, isFemale} = require("../gender");

describe("性別の読み取り", () => {
  test("日本語と英語のどちらでも同じに判定する", () => {
    expect(normalizeGender("男性")).toBe("male");
    expect(normalizeGender("male")).toBe("male");
    expect(normalizeGender("女性")).toBe("female");
    expect(normalizeGender("Female")).toBe("female");
  });

  test("分からないものは中性", () => {
    expect(normalizeGender("未設定")).toBe("neutral");
    expect(normalizeGender(undefined)).toBe("neutral");
    expect(genderLabel(null)).toBe("中性");
  });

  test("プロンプトの表記", () => {
    expect(genderLabel("男性")).toBe("男性");
    expect(genderLabel("female")).toBe("女性");
    expect(isFemale("女性")).toBe(true);
    expect(isFemale("男性")).toBe(false);
  });
});
