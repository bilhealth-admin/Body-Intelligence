import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  correctCoachRecordAbsence,
  unsupportedRecordAbsenceCategories,
} from "./coach_record_truth.ts";

const prompts = [
  [
    "Review my day from my saved BIL data and tell me the most useful next step.",
    "راجع يومي من بيانات BIL المحفوظة وأخبرني بأكثر خطوة مفيدة الآن.",
  ],
  [
    "Review today’s nutrition from my saved BIL data. What stands out and what should I focus on next?",
    "راجع تغذية اليوم من بيانات BIL المحفوظة. ما الأبرز وما الذي أركز عليه الآن؟",
  ],
  [
    "Explain my recorded sleep trend and what it may mean for today, without inventing missing data.",
    "اشرح اتجاه نومي المسجل وما قد يعنيه لليوم، من دون اختراع بيانات مفقودة.",
  ],
  [
    "Based on my selected BIL context, what is the single best thing to focus on next and why?",
    "بناءً على سياق BIL الذي اخترته، ما أفضل شيء واحد أركز عليه الآن ولماذا؟",
  ],
];
const claim = {
  reply: "No meals were logged today.",
  spoken_reply: "No meals were logged today.",
};
const data = {
  nutritionHistory: [{
    day: "2026-11-18",
    meals: [{ items: [{ itemId: 3, food: "PRIVATE-NAME" }] }],
  }],
  activityHistory: [
    { day: "2026-11-16", sleepHours: 7, sleepSource: "manual" },
    { day: "2026-11-19", steps: 104 },
  ],
};
const scope = {
  schema: "bil.coach-context-disclosure.v1",
  categories: ["nutrition_water", "training_activity", "sleep_habits"],
  included_context_fields: ["nutritionHistory", "activityHistory"],
};

Deno.test("exact four starters give distinct, localized recovery for the same unsupported absence", () => {
  for (const i of [0, 1]) {
    const replies = prompts.map((pair) =>
      correctCoachRecordAbsence(claim, "auto", pair[i])!
    );
    assertEquals(new Set(replies.map((answer) => answer.reply)).size, 4);
    for (const answer of replies) {
      assertEquals(/[\u0600-\u06ff]/u.test(answer.reply), i === 1);
      assertEquals(answer.spoken_reply, answer.reply);
      assertEquals(answer.evidence, []);
      assertEquals(answer.citations, []);
      assertEquals(answer.proposed_actions, []);
      assertEquals(answer.requires_health_citation, false);
      assertEquals(unsupportedRecordAbsenceCategories(answer.reply), []);
    }
  }
});

Deno.test("each starter uses an allowed dated record, limits its scope and withholds private names", () => {
  const expected = [
    ["2026-11-19", "activityHistory.steps"],
    ["2026-11-18", "nutritionHistory"],
    ["2026-11-16", "activityHistory.sleepHours"],
    ["2026-11-19", "activityHistory.steps"],
  ];
  for (const [index, pair] of prompts.entries()) {
    for (const [language, prompt] of pair.entries()) {
      const answer = correctCoachRecordAbsence(
        claim,
        language === 0 ? "en" : "ar",
        prompt,
        data,
        scope,
      )!;
      assertEquals(answer.evidence, [expected[index][1]]);
      assertEquals(answer.reply.includes(expected[index][0]), true);
      assertEquals(answer.reply.includes("PRIVATE-NAME"), false);
      assertEquals(answer.reply.includes("104"), index === 0 || index === 3);
      assertEquals(unsupportedRecordAbsenceCategories(answer.reply), []);
    }
  }
});

Deno.test("withheld, wrong field, wrong category, malformed disclosure and zero totals cannot establish absence or authorize detail", () => {
  const badScopes = [
    undefined,
    {},
    { ...scope, categories: [] },
    { ...scope, categories: ["bogus", "nutrition_water"] },
    { ...scope, included_context_fields: [] },
    { ...scope, categories: ["training_activity"] },
  ];
  for (const disclosure of badScopes) {
    const answer = correctCoachRecordAbsence(
      claim,
      "en",
      prompts[1][0],
      data,
      disclosure,
    )!;
    assertEquals(answer.evidence, []);
    assertEquals(answer.reply.includes("2026-"), false);
    assertEquals(unsupportedRecordAbsenceCategories(answer.reply), []);
  }
  const malformed = {
    nutritionHistory: [{
      day: "2026-02-30",
      meals: [{ items: [{ itemId: 1 }] }],
    }, { day: "2026-11-19", totals: { caloriesKcal: 0 }, meals: [] }],
    activityHistory: [{ day: "2026-11-18", sleepHours: 0, steps: 0 }, {
      day: "2026-11-19",
      sleepHours: 7,
      sleepSource: "plan",
    }],
    smartPlan: { meals: ["planned only"] },
  };
  for (const pair of prompts) {
    assertEquals(
      correctCoachRecordAbsence(claim, "en", pair[0], malformed, scope)
        ?.evidence,
      [],
    );
  }
});

Deno.test("unrelated and extended prompts retain original response; supported provider answer survives", () => {
  for (
    const text of ["Review my day", prompts[0][0] + " Also list my medication."]
  ) {
    const answer = correctCoachRecordAbsence(claim, "en", text, data, scope)!;
    assertEquals(
      answer.reply,
      "An empty diary was not verified for this request. Missing or unshared data does not mean that records are absent. You can review your saved history in BIL.",
    );
    assertEquals(answer.evidence, []);
  }
  assertEquals(
    correctCoachRecordAbsence(
      { reply: "The meal is recorded.", spoken_reply: "The meal is recorded." },
      "en",
      prompts[1][0],
      data,
      scope,
    ),
    null,
  );
});

Deno.test("withheld and selected but unread categories have different recovery copy", () => {
  for (const index of [1, 2]) {
    const withheld = correctCoachRecordAbsence(
      claim,
      "en",
      prompts[index][0],
      data,
      { ...scope, categories: [] },
    )!;
    const unread = correctCoachRecordAbsence(
      claim,
      "en",
      prompts[index][0],
      {},
      scope,
    )!;
    assertEquals(withheld.reply.includes("wasn’t shared"), true);
    assertEquals(unread.reply.includes("can’t verify"), true);
    assertEquals(unread.evidence, []);
    assertEquals(withheld.evidence, []);
  }
});
