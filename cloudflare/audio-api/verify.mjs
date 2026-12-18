import assert from "node:assert/strict";
import { DatabaseSync } from "node:sqlite";
import { performance } from "node:perf_hooks";
import worker, { searchQuery } from "./worker.mjs";

const db = new DatabaseSync(process.argv[2], { readOnly: true });
const cache = new Map();
globalThis.caches = {
  default: {
    match: async ({ url }) => cache.get(url)?.clone(),
    put: async ({ url }, response) => cache.set(url, response),
  },
};
let rateLimit = false;
let outage = false;
let reads = 0;
const env = {
  DB: {
    prepare(sql) {
      if (outage) throw new Error("D1 unavailable");
      reads++;
      const statement = db.prepare(sql);
      return {
        first: (name) => statement.get()?.[name],
        bind: (...params) => ({ all: () => ({ results: statement.all(...params) }) }),
      };
    },
  },
  SEARCH_LIMIT: { limit: async () => ({ success: !rateLimit }) },
};
const ctx = { waitUntil() {} };
const origin = "https://api.quickies.online";
const request = (path) => worker.fetch(new Request(origin + path), env, ctx);

assert.equal((await (await request("/health")).json()).records, 120308);
assert.equal((await request("/v1/search?kind=invalid")).status, 400);
assert.equal((await request("/v1/search?kind=radio&limit=100")).status, 400);
assert.equal((await request("/stream")).status, 404);
const path = "/v1/search?kind=radio&q=cbc";
const first = await (await request(path)).json();
assert(first.items.length === 10 && first.nextCursor);
assert(first.items.every((row) => row.streams.length && row.streams.every(
  (stream) => new URL(stream).host !== "api.quickies.online",
)));
assert(first.items.every((row) => row.title.toLowerCase().startsWith("cbc")));
const next = await (await request(path + "&cursor=" + encodeURIComponent(first.nextCursor))).json();
assert(next.items.length > 0);
assert(!next.items.some((row) => first.items.find(({ id }) => id === row.id)));
const calls = reads;
await request(path);
assert.equal(calls, reads);
const filters = await (await request("/v1/search?kind=brief&language=en&category=sports")).json();
assert(filters.items.length && filters.items.every(({ category, language }) =>
  category.toLowerCase() === "sports" && language.toLowerCase().startsWith("en")));
rateLimit = true;
assert.equal((await request(path)).status, 429);
rateLimit = false;
outage = true;
assert.equal((await request("/v1/search?kind=radio&q=unique-health-test")).status, 503);

const search = new URL(origin + "/v1/search?kind=brief&language=en&category=sports&q=b");
const { sql, values } = searchQuery(search);
const plans = db.prepare("EXPLAIN QUERY PLAN " + sql).all(...values);
assert(plans.some(({ detail }) => detail.includes("audio_lang_cat")));
const statement = db.prepare(sql);
const samples = [];
for (let i = 0; i < 500; i++) {
  const start = performance.now();
  statement.all(...values);
  samples.push(performance.now() - start);
}
samples.sort((a, b) => a - b);
console.log(JSON.stringify({
  total: db.prepare("SELECT count(*) AS n FROM audio").get().n,
  publishableWithoutCredentialLikeURLs: db.prepare("SELECT count(*) AS n FROM audio WHERE json_extract(payload,'$.available')=1").get().n,
  indexedQuery: { iterations: samples.length, medianMs: samples[250], p95Ms: samples[475] },
  health: "pass", pagination: "pass", originStreams: "pass", filters: "pass",
  cache: "pass", rateLimit: "pass", quotaFallbackStatus: "pass",
}));
