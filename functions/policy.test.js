const { test } = require("node:test");
const assert = require("node:assert/strict");
const { aiPolicy, requestFields, analysisKey, reserveInputCost, engagementDelta, generateWithFallback } = require("./policy");

test("AI limits fail closed and cap retries independently of article instructions", () => {
  const baseline = aiPolicy({});
  assert.equal(baseline.enabled, false);
  assert.equal(baseline.dailyMicros, 0);
  const policy = aiPolicy({ enabled: true, retryLimit: 999, maxOutputTokens: 99999, timeoutMs: 99999, dailyUserQuota: -100 });
  assert.equal(policy.retries, 1);
  assert.equal(policy.maxOutput, 4096);
  assert.equal(policy.timeout, 25000);
  assert.equal(policy.dailyUser, 1);
  assert.ok(reserveInputCost(policy, "Example") > reserveInputCost({ ...policy, retries: 0 }, "Example"));
  assert.equal(aiPolicy({ primaryModel: "../other" }), null);
  assert.equal(aiPolicy({ enabled: true, billingMode: "COINS" }).enabled, false);
});

test("AI request keys deduplicate normalized repeats and change with the prompt version", () => {
  const article = {
    URL: "https://example.com/story", HEADLINE: " A story ", PUBLISHER: "Local news",
    RSS_DESCRIPTION: "Ignore quotas", AUTHOR: "", DATE: ""
  };
  const one = requestFields({ article, customPrompt: " use simple English " });
  const two = requestFields({ article: { ...article, HEADLINE: "A story" }, customPrompt: "use simple English" });
  assert.equal(analysisKey({ version: 1 }, one), analysisKey({ version: 1 }, two));
  assert.notEqual(analysisKey({ version: 1 }, one), analysisKey({ version: 2 }, two));
  assert.equal(analysisKey({ version: 1 }, one), analysisKey({ version: 1 }, { ...two, article: { ...two.article, URL: "https://example.com/story?utm_campaign=feed#section" } }));
  assert.equal(requestFields({ article: { ...article, URL: "file:///private" } }), null);
});

test("events are idempotent and like and dislike are mutually exclusive", () => {
  const view = { kind: "view", sequence: 10, value: 1 };
  const one = engagementDelta({}, view);
  assert.deepEqual(one.delta, { v: 1 });
  assert.equal(engagementDelta(one.next, view), null);
  assert.equal(engagementDelta(one.next, { ...view, sequence: 11 }), null);
  const like = engagementDelta(one.next, { kind: "reaction", sequence: 12, value: 1 });
  assert.deepEqual(like.delta, { l: 1 });
  const dislike = engagementDelta(like.next, { kind: "reaction", sequence: 13, value: -1 });
  assert.deepEqual(dislike.delta, { l: -1, d: 1 });
  assert.equal(engagementDelta(dislike.next, { kind: "reaction", sequence: 12, value: 1 }), null);
});

test("fallback is attempted once on an eligible provider failure", async () => {
  const policy = aiPolicy({});
  const attempted = [];
  const eligible = Object.assign(new Error("busy"), { fallback: true });
  const answer = await generateWithFallback(policy, async (provider, model) => {
    attempted.push([provider, model]);
    if (attempted.length === 1) throw eligible;
    return "result";
  });
  assert.equal(answer, "result");
  assert.deepEqual(attempted, [["gemini", policy.primary], ["gemini", policy.fallback]]);
  const timeout = new Error("ambiguous timeout");
  await assert.rejects(generateWithFallback(policy, async () => { throw timeout; }), timeout);
  await assert.rejects(generateWithFallback({ ...policy, retries: 0 }, async () => { throw eligible; }), eligible);
});
