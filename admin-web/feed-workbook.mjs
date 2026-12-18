import { categories, publicHttps, regions, requiredText } from "./validation.mjs";

import { usRegions } from "./regions-us.mjs";
import { indiaRegions } from "./regions-in.mjs";

export const feedCategories = [...categories, "National", "US"];
export const feedRegions = { ...regions, ...indiaRegions, ...usRegions };
export const feedAreas = [["national", "Canada · Nationwide"], ...Object.entries(regions),
  ["IN", "India · Nationwide"], ...Object.entries(indiaRegions),
  ["US", "United States · Nationwide"], ...Object.entries(usRegions)];
export const countryForRegion = region => {
  if (region === "US" || region.startsWith("US-")) return "United States";
  if (region === "IN" || region.startsWith("IN-")) return "India";
  return "Canada";
};
const headers = ["Feed ID", "Country", "Province, territory or state", "City", "Category", "Publisher", "RSS URL", "Enabled"];
const legacyHeaders = headers.filter(heading => heading !== "Country").map(heading =>
  heading === "Province, territory or state" ? "Province or territory" : heading);
const maximumFeeds = 400;
const maximumRows = feedAreas.length * maximumFeeds;
let library;

export function loadWorkbookLibrary() {
  library ??= new Promise((resolve, reject) => {
    const script = document.createElement("script");
    script.src = new URL("./vendor/xlsx-0.20.3.mini.min.js", import.meta.url);
    script.onload = () => globalThis.XLSX ? resolve(globalThis.XLSX) : reject(new Error("The Excel reader did not initialize."));
    script.onerror = () => {
      library = undefined;
      reject(new Error("Could not load the Excel reader. Try again."));
    };
    document.head.append(script);
  });
  return library;
}

export function makeFeedWorkbook(xlsx, groups) {
  const rows = [headers];
  for (const [region, feeds] of groups) {
    for (const feed of feeds) {
      rows.push([feed.id, countryForRegion(region), feedRegions[region] ?? "", feed.city ?? "", feed.category, feed.publisher,
        feed.url, feed.enabled === false ? "No" : "Yes"]);
    }
  }
  const sheet = xlsx.utils.aoa_to_sheet(rows);
  sheet["!cols"] = [36, 20, 32, 26, 16, 32, 56, 12].map(wch => ({ wch }));
  const workbook = xlsx.utils.book_new();
  xlsx.utils.book_append_sheet(workbook, sheet, "RSS Feeds");
  return workbook;
}

const regionNames = Object.entries(feedRegions);
const asText = value => String(value ?? "").trim();
const normalized = value => asText(value).toLocaleLowerCase("en-CA");

function regionCode(country, raw) {
  const countryName = normalized(country);
  const selected = ["united states", "us", "usa", "u.s."].includes(countryName) ? "US"
    : ["india", "in"].includes(countryName) ? "IN"
    : ["canada", "ca"].includes(countryName) ? "national" : null;
  if (!selected) return null;
  const value = normalized(raw);
  if (["", "national", "nationwide"].includes(value)) return selected;
  return regionNames.find(([code, label]) => countryForRegion(code) === countryForRegion(selected) &&
    [normalized(code), normalized(code.replace(/^(US|IN)-/, "")), normalized(label)].includes(value))?.[0];
}

function enabledValue(raw) {
  const value = normalized(raw);
  if (["yes", "true", "1", "enabled"].includes(value)) return true;
  if (["", "no", "false", "0", "disabled"].includes(value)) return false;
  throw new Error("Enabled must be Yes or No.");
}

export function parseFeedWorkbook(xlsx, bytes) {
  const array = new Uint8Array(bytes);
  if (array.length > 2_000_000 || array[0] !== 80 || array[1] !== 75) {
    throw new Error("Choose an .xlsx workbook under 2 MB.");
  }
  const workbook = xlsx.read(array, { type: "array", sheetRows: maximumRows + 2, cellHTML: false, bookVBA: false });
  const sheet = workbook.Sheets["RSS Feeds"] ?? workbook.Sheets[workbook.SheetNames[0]];
  if (!sheet?.["!ref"]) throw new Error("The workbook has no RSS feed sheet.");
  if (Object.entries(sheet).some(([key, cell]) => !key.startsWith("!") && (cell.f || cell.F))) {
    throw new Error("Remove formulas from the RSS feed sheet and use plain values.");
  }
  const range = xlsx.utils.decode_range(sheet["!fullref"] ?? sheet["!ref"]);
  if (range.e.r > maximumRows || range.e.c > 24) {
    throw new Error("The RSS sheet has too many rows or columns.");
  }
  const rows = xlsx.utils.sheet_to_json(sheet, { header: 1, raw: true, defval: "" });
  const columns = rows.shift()?.map(normalized) ?? [];
  const legacy = !columns.includes(normalized("Country"));
  const expected = legacy ? legacyHeaders : headers;
  if (expected.some(heading => columns.filter(column => column === normalized(heading)).length !== 1)) {
    throw new Error("Use the column headers from the downloaded workbook.");
  }
  const indexes = expected.map(heading => columns.indexOf(normalized(heading)));
  const ids = new Set();
  const urls = new Set();
  const entries = [];
  for (const [index, row] of rows.entries()) {
    if (row.every(value => !asText(value))) continue;
    try {
      const values = indexes.map(column => row[column]);
      if (legacy) values.splice(1, 0, "Canada");
      const [idValue, countryValue, areaValue, cityValue, categoryValue, publisherValue, urlValue, enabled] = values;
      const id = asText(idValue);
      const region = regionCode(countryValue, areaValue);
      const city = asText(cityValue);
      const category = feedCategories.find(candidate => normalized(candidate) === normalized(categoryValue));
      if (id && !/^[a-zA-Z0-9_-]{1,80}$/.test(id)) throw new Error("Invalid feed ID.");
      if (!region) throw new Error("Choose Canada, India or the United States and a region in that country.");
      if (city.length > 100 || (!feedRegions[region] && city)) throw new Error("Cities are optional and apply only to province, territory or state feeds.");
      if (!category) throw new Error("Choose an existing news category.");
      const url = publicHttps(urlValue);
      const key = region + "\n" + url;
      if (urls.has(key) || (id && ids.has(region + "\n" + id))) throw new Error("Duplicate feed in this coverage area.");
      urls.add(key);
      if (id) ids.add(region + "\n" + id);
      entries.push({ id: id || crypto.randomUUID(), region, city, category, publisher: requiredText(publisherValue, 120),
        url, enabled: enabledValue(enabled), row: index + 2 });
    } catch (error) {
      throw new Error("Row " + (index + 2) + " — " + error.message);
    }
  }
  if (!entries.length) throw new Error("The workbook does not contain any feeds.");
  return entries;
}

export function mergeWorkbookFeeds(groups, imported) {
  const next = new Map([...groups].map(([region, feeds]) => [region, [...feeds]]));
  const affected = new Set();
  const pending = [];
  for (const row of imported) {
    const list = next.get(row.region);
    const existing = list.find(feed => feed.id === row.id || feed.url === row.url);
    if (existing && list.some(feed => feed.id !== existing.id && feed.url === row.url)) {
      throw new Error("Row " + row.row + " — that feed URL already exists in this region.");
    }
    const sameSource = existing?.url === row.url;
    const verified = sameSource && (existing.enabled !== false || Boolean(existing.validation));
    const usage = sameSource ? existing.usagePermission ?? "" : "unverified";
    const permitted = usage === "approved" || usage === "" && Boolean(existing?.enabled);
    const enabled = row.enabled && Boolean(verified) && permitted;
    if (row.enabled && !enabled) pending.push(row.row);
    const feed = {
      id: existing?.id ?? row.id, publisher: row.publisher, category: row.category, city: row.city,
      url: row.url, enabled, priority: existing?.priority ?? 50,
      region: feedRegions[row.region] ?? countryForRegion(row.region),
      country: countryForRegion(row.region),
      validation: sameSource ? existing.validation ?? "" : "",
      language: sameSource ? existing.language ?? "" : "",
      usagePermission: usage,
      healthStatus: sameSource ? existing.healthStatus ?? "" : "unverified",
    };
    const index = list.findIndex(entry => entry.id === feed.id);
    if (index < 0) list.push(feed);
    else list[index] = feed;
    affected.add(row.region);
    if (list.length > maximumFeeds) throw new Error("A region can contain up to " + maximumFeeds + " feeds.");
  }
  return { next, affected, pending };
}
