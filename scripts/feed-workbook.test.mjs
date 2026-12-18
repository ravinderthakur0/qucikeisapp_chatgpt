import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { readFileSync } from "node:fs";
import test from "node:test";
import { feedAreas, makeFeedWorkbook, mergeWorkbookFeeds, parseFeedWorkbook } from "../admin-web/feed-workbook.mjs";

const xlsx = createRequire(import.meta.url)("../admin-web/vendor/xlsx-0.20.3.mini.min.js");
const source = { id: "ns-1", publisher: "Nova Scotia News", city: "Halifax", category: "Canada",
  url: "https://example.org/news.xml", enabled: true, validation: "Passed" };
const workbookBytes = workbook => xlsx.write(workbook, { type: "array", bookType: "xlsx", compression: true });

test("All reader subdivisions map to matching admin coverage areas", () => {
  const rows = JSON.parse(readFileSync(new URL("../flutter_app/assets/news/regions.json", import.meta.url)));
  const actual = new Map(feedAreas);
  for (const [code, label, country] of rows) {
    if (code !== country) assert.equal(actual.get(code), label);
  }
  const groups = new Map([["IN-PB", [{ ...source, city: "Ludhiana", category: "National" }]]]);
  const [entry] = parseFeedWorkbook(xlsx, workbookBytes(makeFeedWorkbook(xlsx, groups)));
  assert.equal(entry.region, "IN-PB");
  assert.equal(entry.city, "Ludhiana");
});

test("Excel preserves the province, city, category and enabled state", () => {
  const groups = new Map([["NS", [source]], ["national", []]]);
  const workbook = makeFeedWorkbook(xlsx, groups);
  const [row] = parseFeedWorkbook(xlsx, workbookBytes(workbook));
  assert.deepEqual([row.region, row.city, row.category, row.enabled], ["NS", "Halifax", "Canada", true]);
  const { next, pending } = mergeWorkbookFeeds(groups, [row]);
  assert.equal(next.get("NS")[0].validation, "Passed");
  assert.equal(next.get("NS")[0].enabled, true);
  assert.deepEqual(pending, []);
});

test("Bulk changes preserve other feeds and leave changed URLs disabled pending testing", () => {
  const other = { ...source, id: "other", url: "https://example.org/other.xml" };
  const groups = new Map([["NS", [source, other]]]);
  const [row] = parseFeedWorkbook(xlsx, workbookBytes(makeFeedWorkbook(xlsx,
    new Map([["NS", [{ ...source, url: "https://example.net/feed.xml" }]]]))));
  const { next, pending } = mergeWorkbookFeeds(groups, [row]);
  assert.deepEqual(pending, [2]);
  assert.equal(next.get("NS")[0].enabled, false);
  assert.equal(next.get("NS")[0].validation, "");
  assert.deepEqual(next.get("NS")[1], other);
});

test("National city values and duplicate URLs are rejected", () => {
  const withCities = makeFeedWorkbook(xlsx, new Map([["national", [source]]]));
  assert.throws(() => parseFeedWorkbook(xlsx, workbookBytes(withCities)), /Cities are optional/);
  const duplicates = makeFeedWorkbook(xlsx, new Map([["NS", [source, { ...source, id: "other" }]]]));
  assert.throws(() => parseFeedWorkbook(xlsx, workbookBytes(duplicates)), /Duplicate feed/);
});

test("A U.S. state and the U.S. national catalogue stay separate from Canada", () => {
  const groups = new Map([["US-CA", [{ ...source, id: "sf-1", city: "San Francisco", category: "US" }]],
    ["US", [{ ...source, id: "us-1", city: "", category: "US" }]], ["national", [{ ...source, id: "ca-1", city: "" }]]]);
  const rows = parseFeedWorkbook(xlsx, workbookBytes(makeFeedWorkbook(xlsx, groups)));
  assert.deepEqual(rows.map(row => [row.region, row.city, row.category]), [
    ["US-CA", "San Francisco", "US"], ["US", "", "US"], ["national", "", "Canada"],
  ]);
});
