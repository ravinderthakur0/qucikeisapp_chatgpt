const { createHash } = require("node:crypto");

const articleId = /^[A-Za-z0-9_-]{43}$/;
const models = Object.freeze({
  "gemini-3.5-flash-lite": { input: 1, output: 6 },
  "gemini-3.6-flash": { input: 2, output: 10 },
  "gemini-3.8-flash": { input: 4, output: 20 }
});

const fields = { HEADLINE: 300, RSS_DESCRIPTION: 2500, PUBLISHER: 120, AUTHOR: 120, DATE: 64, URL: 1000 };
const bounded = (value, fallback, min, max) => Number.isSafeInteger(value)
  ? Math.min(max, Math.max(min, value)) : fallback;
const digest = value => createHash("sha256").update(JSON.stringify(value)).digest("base64url");

function requestFields(data) {
  if (!data || typeof data.article !== "object" || !data.article) return null;
  const article = {};
  for (const [key, max] of Object.entries(fields)) {
    const value = data.article[key];
    if (typeof value !== "string" || value.length > max) return null;
    article[key] = value.trim();
  }
  try {
    const url = new URL(article.URL);
    if (!["http:", "https:"].includes(url.protocol) || url.username || url.password || !article.HEADLINE) return null;
  } catch {
    return null;
  }
  if (data.customPrompt !== undefined && (typeof data.customPrompt !== "string" || data.customPrompt.length > 1500)) return null;
  return { article, customPrompt: (data.customPrompt || "").trim() };
}

function analysisKey(policy, input) {
  const url = new URL(input.article.URL);
  url.hash = "";
  const tracking = /^(utm_|fbclid$|gclid$|dclid$|msclkid$|mc_cid$|mc_eid$)/i;
  const entries = url.search.slice(1).split("&").filter(entry => {
    const name = entry.split("=", 1)[0];
    try { return !tracking.test(decodeURIComponent(name)); } catch { return !tracking.test(name); }
  });
  const canonical = url.origin + url.pathname + (entries.join("&") ? "?" + entries.join("&") : "");
  const id = createHash("sha256").update(canonical).digest("base64url");
  return digest([policy.version, policy.grounding, id, input.customPrompt]);
}

function aiPolicy(raw) {
  const providers = {
    gemini: id => Object.hasOwn(models, id)
  };
  const primaryProvider = raw.primaryProvider ?? "gemini";
  const fallbackProvider = raw.fallbackProvider ?? "gemini";
  const primary = raw.primaryModel ?? "gemini-3.5-flash-lite";
  const fallback = raw.fallbackModel ?? "gemini-3.6-flash";
  if (!Object.hasOwn(providers, primaryProvider) || !Object.hasOwn(providers, fallbackProvider) ||
      !providers[primaryProvider](primary) || !providers[fallbackProvider](fallback)) return null;
  return {
    enabled: raw.enabled === true && (raw.billingMode ?? "FREE_BETA") === "FREE_BETA",
    grounding: raw.grounding === true,
    primaryProvider, fallbackProvider, primary, fallback,
    retries: bounded(raw.retryLimit, 1, 0, 1),
    timeout: bounded(raw.timeoutMs, 18000, 5000, 25000),
    maxOutput: bounded(raw.maxOutputTokens, 2600, 500, 4096),
    dailyUser: bounded(raw.dailyUserQuota, 5, 1, 30),
    dailyMicros: bounded(raw.globalDailySpendMicros, 0, 0, 100_000_000),
    // Gemini bills per search query and can omit billable queries from the result.
    // Reserve the full dedicated project's documented default 1,500-query rate limit,
    // plus a second window because provider and application budget days can differ.
    groundingReserve: 42_000_000,
    version: bounded(raw.masterPromptVersion, 1, 1, 10000),
    template: typeof raw.masterPrompt === "string" ? raw.masterPrompt.slice(0, 6000) : ""
  };
}

function reserveInputCost(policy, prompt) {
  const inputBound = Buffer.byteLength(prompt, "utf8") + 1024;
  const attempts = [policy.primary, ...(policy.retries && policy.fallback !== policy.primary ? [policy.fallback] : [])];
  return attempts.reduce((total, model) => total + models[model].input * inputBound + models[model].output * policy.maxOutput, 0);
}

async function generateWithFallback(policy, invoke) {
  try {
    return await invoke(policy.primaryProvider, policy.primary);
  } catch (error) {
    if (!policy.retries || policy.primary === policy.fallback || !error.fallback) throw error;
    return invoke(policy.fallbackProvider, policy.fallback);
  }
}

function engagementDelta(previous, event) {
  if ((previous[event.kind + "Seq"] || 0) >= event.sequence) return null;
  const next = { ...previous, [event.kind + "Seq"]: event.sequence };
  const delta = {};
  if (event.kind === "reaction") {
    if (previous.reaction === 1) delta.l = -1;
    if (previous.reaction === -1) delta.d = -1;
    if (event.value === 1) delta.l = (delta.l || 0) + 1;
    if (event.value === -1) delta.d = (delta.d || 0) + 1;
    next.reaction = event.value;
  } else if (event.kind === "share" || !previous[event.kind]) {
    delta[event.kind === "view" ? "v" : "s"] = 1;
    next[event.kind] = true;
  } else {
    return null;
  }
  return { next, delta };
}

module.exports = { articleId, bounded, digest, requestFields, analysisKey, aiPolicy, reserveInputCost, generateWithFallback, engagementDelta };
