import {healthOverview, catalogueRevision, workerStatus, sameRows} from './diagnostics.mjs';
import {readPriorityWorkbook,stagePriority,countries,exportPriority} from './prioritized.mjs';
import {priorityFeeds} from './rss-feeds.mjs';
import { initializeAppCheck, ReCaptchaEnterpriseProvider } from "https://www.gstatic.com/firebasejs/13.4.0/firebase-app-check.js";
import { initializeApp } from "https://www.gstatic.com/firebasejs/13.4.0/firebase-app.js";
import {
  getAuth, GoogleAuthProvider, onAuthStateChanged, signInWithPopup, signOut,
  setPersistence, browserSessionPersistence,
} from "https://www.gstatic.com/firebasejs/13.4.0/firebase-auth.js";
import {
  collection, doc, deleteDoc, documentId, getDoc, getDocs, getDocsFromServer, getFirestore, limit, orderBy, query,
  runTransaction, serverTimestamp, setDoc, startAfter, updateDoc, where,
} from "https://www.gstatic.com/firebasejs/13.4.0/firebase-firestore.js";
import { categories, checkFeed, loadImage, publicHttps, regions, requiredText } from "./validation.mjs";
import { countryForRegion, feedAreas, feedCategories, feedRegions, loadWorkbookLibrary, makeFeedWorkbook, mergeWorkbookFeeds, parseFeedWorkbook } from "./feed-workbook.mjs";

const project = "quickiesnewsapp";
const database = "ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a";
const byId = (id) => document.getElementById(id);
const status = byId("status");
const workspace = byId("workspace");
const editor = byId("editor");
const results = byId("results");
const area = byId("region");
const search = byId("search");
const national = "national";
const allAreas = [[national, "National"], ...Object.entries(regions)];
const panels = [...document.querySelectorAll("[data-panel]")];
const contentKinds = { articles: "article", sponsors: "sponsor", announcements: "announcement" };
let view = 0;
let panel = "feeds";
let feedCountry = "CA";
let legacyFeeds = false;
let db;
let auth;

function message(text) { status.textContent = text; }
function report(error) {
  message(error.code === "permission-denied" ? "Firestore denied access for this account." : error.message || "The request failed.");
}
function el(tag, value) {
  const element = document.createElement(tag);
  if (value != null) element.textContent = value;
  return element;
}
function options(select, entries) {
  select.replaceChildren(...entries.map(([value, label]) => new Option(label, value)));
}
function field(name, label, type = "text", attrs = {}) {
  const control = el(Array.isArray(type) ? "select" : type === "textarea" ? "textarea" : "input");
  if (Array.isArray(type)) options(control, type);
  else if (type !== "textarea") control.type = type;
  control.name = name;
  Object.assign(control, attrs);
  const wrapper = el("label", label);
  wrapper.append(control);
  return wrapper;
}
function action(label, invoke, type = "button") {
  const control = el("button", label);
  control.type = type;
  if (invoke) control.onclick = async () => {
    control.disabled = true;
    try { await invoke(); } catch (error) { report(error); }
    finally { control.disabled = false; }
  };
  return control;
}
function editForm(fields, active, save, buttons = []) {
  const form = el("form");
  form.append(...fields);
  const actions = el("div");
  actions.className = "actions";
  actions.append(action(active ? "Save changes" : "Save", null, "submit"), ...buttons);
  form.append(actions);
  form.onsubmit = async (event) => {
    event.preventDefault();
    event.submitter.disabled = true;
    try { await save(new FormData(form)); }
    catch (error) { report(error); }
    finally { event.submitter.disabled = false; }
  };
  const previous = editor.querySelector("form");
  if (previous) previous.replaceWith(form);
  else editor.append(form);
  return form;
}
function listTable(rows, headings) {
  const matching = rows.filter(({ values }) => values.join(" ").toLowerCase().includes(search.value.trim().toLowerCase()));
  if (!matching.length) { results.replaceChildren(el("p", "No matching entries.")); return; }
  const table = el("table");
  const header = table.createTHead().insertRow();
  headings.forEach((label) => header.append(el("th", label)));
  const body = table.createTBody();
  for (const { values, buttons } of matching) {
    const row = body.insertRow();
    for (const value of values) row.insertCell().textContent = value ?? "";
    row.insertCell().append(...buttons());
    row.lastElementChild.className = "actions";
  }
  results.replaceChildren(table);
}
const configRef = (id) => doc(db, "public_config", id);
const contentRef = (region) => collection(db, "reader_content", region, "items");
const categoryChoices = categories.map((category) => [category, category]);
const dateString = (value) => value ? new Date(value - new Date(value).getTimezoneOffset() * 60000).toISOString().slice(0, 16) : "";

async function loadPanel() {
  const ticket = ++view;
  const kind = contentKinds[panel];
  const isFeeds = panel === "feeds";
  const regionNeeded = Boolean(kind) || isFeeds && legacyFeeds;
  workspace.dataset.panel = isFeeds && !legacyFeeds ? "country-feeds" : panel;
  const list = Boolean(kind) || ["radio", "briefs", "podcasts"].includes(panel) || isFeeds && legacyFeeds;
  byId("panel-title").textContent = panels.find((button) => button.dataset.panel === panel).textContent;
  byId("region-label").hidden = !regionNeeded;
  byId("search-label").hidden = !list;
  editor.replaceChildren();
  results.replaceChildren();
  search.oninput = null;
  message("Loading…");
  if (isFeeds && legacyFeeds) await showFeeds(ticket, area.value || national);
  else if (isFeeds) showCountryFeeds(ticket);
  else if (kind) await showContent(ticket, area.value, kind);
  else if (panel === "radio") await showRadio(ticket);
  else if (panel === "briefs" || panel === "podcasts") await showAudioSources(ticket, panel);
  else if (panel === "diagnostics") await showDiagnostics(ticket);
  else if (panel === "analytics") {
    editor.append(el("p", "Aggregate app usage is unavailable in this portal."));
    const link = el("a", "Open Firebase Analytics");
    link.href = "https://console.firebase.google.com/project/quickiesnewsapp/analytics";
    editor.append(link);
  } else await showSettings(ticket, panel === "prompts");
  if (ticket === view) message("");
}

async function showDiagnostics(ticket) {
  editor.append(action('Refresh checks', () => loadPanel()));
  const codes = Object.values(countries);
  const cutoff = new Date(Date.now() - 29 * 86400000).toISOString().slice(0, 10);
  const [reports, manual, ...checks] = await Promise.allSettled([
    getDocsFromServer(query(collection(db, 'client_health_days'),
      where('day', '>=', cutoff), orderBy('day', 'desc'), limit(180))),
    getDocsFromServer(query(collection(db, 'client_health_manual'),
      orderBy('receivedAt', 'desc'), limit(1))),
    ...codes.map(code => catalogueRevision(project, database, code)),
    ...['D1', 'Radio', 'Podcasts', 'Weather'].map(workerStatus),
  ]);
  if (ticket !== view || !auth.currentUser) return;
  const status = index => checks[index].status === 'fulfilled'
    ? checks[index].value : 'Unavailable or blocked by browser';
  const sections = [
    'Firebase Auth · signed in',
    'Firestore reports · ' + (reports.status === 'fulfilled' ? 'connected' : 'access unavailable'),
    ...['D1', 'Radio', 'Podcasts', 'Weather'].map((label,i) => label + ' · ' + status(i + codes.length)),
  ];
  results.append(el('h3','Connections'), ...sections.map(line => el('p', line)),
    el('h3','Published country revisions'),
    el('p', codes.map((code,i) => code + ' · ' + status(i)).join('   /   ')),
    el('h3', 'Manual diagnostic reports'));
  const lastManual = manual.status === 'fulfilled'
    ? manual.value.docs[0]?.data()?.receivedAt?.toDate()
    : null;
  results.append(el('p', manual.status === 'rejected'
    ? 'Manual reports unavailable. Check administrator access and Firestore rules.'
    : lastManual ? 'Latest receipt · ' + lastManual.toISOString() : 'No report yet'),
    el('h3','Reporting activity · last 30 UTC days'));
  if (reports.status === 'rejected') {
    results.append(el('p','Reports unavailable. Check administrator access and Firestore rules.'));
    return;
  }
  const summary = healthOverview(reports.value.docs.map(doc => doc.data()));
  const stamp = ms => ms ? new Date(ms).toISOString() : 'No report yet';
  results.append(el('p', 'Latest upload · ' + stamp(summary.upload)),
    el('p', 'Last successful RSS sync reported by a device · ' + stamp(summary.sync)),
    el('p', 'Weekly aggregates can lag current activity. Published revisions do not confirm device delivery.'));
  if (!summary.upload) return;
  const table = el('table');
  const header = table.createTHead().insertRow();
  for (const name of ['Service','Failures','Observed attempts']) header.append(el('th', name));
  const body = table.createTBody();
  for (const [name, counts] of Object.entries(summary.services)) {
    const row = body.insertRow();
    for (const value of [name, counts.failed, counts.total]) row.insertCell().textContent = value;
  }
  results.append(table);
}

async function changeList(ref, property, operation, fallback = []) {
  await runTransaction(db, async (transaction) => {
    const snapshot = await transaction.get(ref);
    const data = snapshot.data();
    const current = data?.[property] ?? fallback;
    const updated = operation(current);
    const maximum = ref.id.startsWith('rss-') ? 1000 : property === "sources" ? 400 : 32;
    if (updated.length > maximum) throw new Error("A list can contain up to " + maximum + " entries.");
    const payload = ref.id === "rss" ? { [property]: updated } : { [property]: updated, revision: (data?.revision ?? 0) + 1 };
    transaction.set(ref, payload);
  });
}
const upsert = (entry) => (items) => [...items.filter((item) => item.id !== entry.id), entry];

const feedRef = (region) => configRef(region === national ? "rss" : "local-" + region);
const sourceFallback = (region) => region === national ? builtInFeeds : [];

function workbookControls(ticket) {
  const controls = el("div");
  const reports = el("div");
  controls.className = "workbook-controls";
  const note = el("p");
  const upload = el("input");
  upload.type = "file";
  upload.accept = ".xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
  const label = el("label", "Excel workbook");
  label.append(upload);
  const apply = action("Apply workbook", async () => {
    if (!parsed) return;
    if (!Array.isArray(parsed)) {
      const groups = parsed;
      await runTransaction(db, async tx=>{
        const refs = Object.keys(groups).map(country=>configRef('rss-'+country));
        const snapshots = await Promise.all(refs.map(ref=>tx.get(ref)));
        const previousGroups=Object.fromEntries(snapshots.map((s,i)=>[refs[i].id.slice(4),s.data()?.sources??[]]));
        const staged=stagePriority(previousGroups,groups);
        snapshots.forEach((snap,i)=>{
          const previous=snap.data();
          const sources=staged[refs[i].id.slice(4)];
          if(sources.length>1000) throw Error('Country document exceeds the feed limit.');
          if (sameRows(previous?.sources, sources)) return;
          tx.set(refs[i],{sources,revision:(previous?.revision??0)+1});
        });
      });
      await loadPanel();
      message('Applied changed country catalogues. Previous rows retained. Review pending sources before enabling.');
      return;
    }
    const entries = parsed;
    const result = await runTransaction(db, async transaction => {
      const requested = new Set(entries.map(row => row.region));
      const areas = feedAreas.filter(([code]) => requested.has(code));
      const snapshots = await Promise.all(areas.map(([code]) => transaction.get(feedRef(code))));
      const groups = new Map(areas.map(([code], index) =>
        [code, snapshots[index].data()?.sources ?? sourceFallback(code)]));
      const merged = mergeWorkbookFeeds(groups, entries);
      for (const code of merged.affected) {
        const index = areas.findIndex(([candidate]) => candidate === code);
        const data = snapshots[index].data();
        transaction.set(feedRef(code), code === national
          ? { sources: merged.next.get(code) }
          : { sources: merged.next.get(code), revision: (data?.revision ?? 0) + 1 });
      }
      return merged;
    });
    if (ticket !== view) return;
    await loadPanel();
    message(result.pending.length
      ? entries.length + " feeds applied. Test these imported rows before enabling: " + result.pending.join(", ") + "."
      : entries.length + " feeds applied.");
  });
  apply.hidden = true;
  let parsed;
  upload.onchange = async () => {
    const file = upload.files[0];
    parsed = undefined;
    apply.hidden = true;
    note.textContent = "";
    if (!file) return;
    try {
      if (!file.name.toLowerCase().endsWith(".xlsx") || file.size > 2_000_000) {
        throw new Error("Choose an .xlsx workbook under 2 MB.");
      }
      const xlsx = await loadWorkbookLibrary();
      const bytes=await file.arrayBuffer();
      const book=xlsx.read(bytes,{type:'array'});
      if(book.SheetNames.includes('Defected RSS')){
        const groups=readPriorityWorkbook(xlsx,book);
        if(ticket!==view || upload.files[0]!==file)return;
        parsed=groups;
        const rows=Object.values(groups).flat();
        note.textContent=rows.filter(r=>!r.low).length+' primary and '+rows.filter(r=>r.low).length+' low-priority sources. Apply to update six countries. New sources start disabled.';
        apply.hidden=false;
        return;
      }
      const imported = parseFeedWorkbook(xlsx, bytes);
      if (ticket !== view || upload.files[0] !== file) return;
      parsed = imported;
      note.textContent = parsed.length + " feeds across " + new Set(parsed.map(entry => entry.region)).size +
        " regions ready. Existing rows absent from the workbook are kept. New or changed URLs require testing before they can be enabled.";
      apply.hidden = false;
    } catch (error) {
      if (ticket === view && upload.files[0] === file) note.textContent = error.message;
    }
  };
  controls.append(action("Export legacy feeds (.xlsx)", async () => {
    const [xlsx, snapshots] = await Promise.all([
      loadWorkbookLibrary(), Promise.all(feedAreas.map(([code]) => getDoc(feedRef(code)))),
    ]);
    const groups = new Map(feedAreas.map(([code], index) =>
      [code, snapshots[index].data()?.sources ?? sourceFallback(code)]));
    xlsx.writeFile(makeFeedWorkbook(xlsx, groups), "Quickies-RSS-Feeds.xlsx", { bookType: "xlsx", compression: true });
  }), action('Export all country feeds (.xlsx)', async()=>{
   const xlsx=await loadWorkbookLibrary();
   const groups=Object.fromEntries(await Promise.all(Object.values(countries).map(async code=>{
     const snap=await getDoc(configRef('rss-'+code));
     if(!snap.exists()) throw Error('Import the six-country workbook first.');
     return [code,snap.data().sources];
   })));
   xlsx.writeFile(exportPriority(xlsx,groups),'Quickies_RSS_Prioritized.xlsx',{bookType:'xlsx',compression:true});
 }), action('Export RSS health (.txt)', async ()=>{
    const snapshot=await getDocs(collection(db,'rss_health'));
    const fields=['publisher','url','country','category','status','reason','elapsedMs','successes','failures','consecutiveFailures','lastSuccess','received','accepted','imageRejected'];
    const report=[fields.join('\t'),...snapshot.docs.map(doc=>{
      const row=doc.data();
      return fields.map(key=>String(row[key]?.toDate?.().toISOString()??row[key]??'').replace(/[\t\r\n]/g,' ')).join('\t');
    })].join('\n');
    const link=document.createElement('a');
    link.href=URL.createObjectURL(new Blob([report],{type:'text/plain;charset=utf-8'}));
    link.download='Quickies-RSS-health.txt';
    link.click();
    setTimeout(()=>URL.revokeObjectURL(link.href),1000);
  }), action('Device failure reports', async () => {
    const cutoff = days => new Date(Date.now() - (days - 1) * 86400000).toISOString().slice(0, 10);
    const snapshot = await getDocs(query(collection(db, 'client_health_days'),
      where('day', '>=', cutoff(90)), orderBy('day', 'desc'), limit(540)));
    const rows = snapshot.docs.map(doc => doc.data());
    reports.replaceChildren();
    for (const days of [7, 30, 90]) {
      const totals = new Map();
      const feeds = new Map();
      for (const row of rows.filter(row => row.day >= cutoff(days))) {
        for (const [key, count] of Object.entries(row.counts || {})) {
          totals.set(key, (totals.get(key) || 0) + count);
        }
        for (const feed of Object.values(row.feedFailures || {})) {
          const previous = feeds.get(feed.url) || {publisher: feed.publisher, count: 0};
          previous.count += Object.values(feed.reasons).reduce((n, count) => n + count, 0);
          feeds.set(feed.url, previous);
        }
      }
      const summary = [];
      const services = new Map();
      for (const [key, count] of totals) {
        const [operation, provider, reason, status] = key.split('|');
        const service = operation + ' / ' + provider;
        const row = services.get(service) || {total:0, failures:0, reasons:[]};
        row.total += count;
        if (reason !== 'ok') {
          row.failures += count;
          row.reasons.push(reason + (status === '0' ? '' : ' ' + status) + ' × ' + count);
        }
        services.set(service, row);
      }
      for (const [name, row] of services) {
        summary.push(name + '  ' + row.failures + '/' + row.total + ' failed (' +
          (100 * row.failures / row.total).toFixed(1) + '%)  ' + row.reasons.join(', '));
      }
      for (const [url, feed] of [...feeds].sort((a,b) => b[1].count - a[1].count).slice(0, 20)) {
        summary.push(feed.publisher + '  ' + feed.count + ' failures  ' + url);
      }
      reports.append(el('h3', 'Last ' + days + ' days'),
        el('pre', summary.length ? summary.join('\n') : 'No uploaded observations.'));
    }
  }), label, apply, note, reports, action('Legacy feed settings', async () => {
    legacyFeeds = true;
    options(area, feedAreas);
    await loadPanel();
  }));
  const details = el('details');
  details.className = 'rss-tools';
  details.append(el('summary', 'Excel & reports'), controls);
  return details;
}

function showCountryFeeds(ticket) {
  editor.append(priorityFeeds({
    country: feedCountry,
    countryChanged: country => { feedCountry = country; },
    tools: workbookControls(ticket),
    read: async country => (await getDoc(configRef('rss-' + country))).data()?.sources ?? [],
    check: async (country, url) => {
      const token = await auth.currentUser.getIdToken();
      const response = await fetch('https://quickies-rss-bridge.quickies-project-weather.workers.dev/checkSavedFeed', {
        method: 'POST',
        body: JSON.stringify({country, url, token}),
        signal: AbortSignal.timeout(12000),
      }).catch(() => ({ok:false}));
      const result = await response.json?.().catch(() => null);
      if (!response.ok) throw Object.assign(new Error(result?.error || 'Server check unavailable.'), {name:'FeedBrowserError'});
      if (result.unavailable) throw Object.assign(new Error(result.error), {name:'FeedBrowserError'});
      if (result.error) throw new Error(result.error);
      if (/<!DOCTYPE|<!ENTITY/i.test(result.xml)) throw new Error('The response contains HTML or unsupported XML declarations.');
      const xml = new DOMParser().parseFromString(result.xml, 'application/xml');
      if (xml.querySelector('parsererror') || !['rss', 'feed', 'rdf'].includes(xml.documentElement?.localName.toLowerCase())) {
        throw new Error('Publisher returned HTML or invalid XML. Use its RSS or Atom URL.');
      }
      const entries = [...xml.getElementsByTagName('*')].filter(el => ['item', 'entry'].includes(el.localName));
      if (!entries.length) throw new Error('The feed contains no articles.');
      return entries.length + ' RSS or Atom entries';
    },
    save: (country, update) => changeList(configRef('rss-' + country), 'sources', update),
    current: () => ticket === view,
    message,
  }));
}

async function showFeeds(ticket, coverage) {
  const snapshot = await getDoc(feedRef(coverage));
  if (ticket !== view) return;
  const entries = (snapshot.data()?.sources ?? sourceFallback(coverage)).map(feed => ({ ...feed, coverage }));
  function formFor(item = {}) {
    let checkedUrl = item.validation || item.enabled ? item.url : null;
    let validation = item.validation ?? "";
    const upload = field("sample", "Downloaded RSS XML (optional)", "file", { accept: ".xml,.rss,.atom,application/xml,text/xml" });
    const form = editForm([
      field("publisher", "Publisher", "text", { required: true, maxLength: 120, value: item.publisher ?? "" }),
      field("url", "Feed URL", "url", { required: true, maxLength: 1000, value: item.url ?? "" }),
      field("coverage", "Country or region", feedAreas),
      field("city", "City subcategory (optional)", "text", { maxLength: 100, value: item.city ?? "" }),
      field("category", "News category", feedCategories.map(category => [category, category])),
      field("language", "Language code (optional)", "text", { maxLength: 24, value: item.language ?? "" }),
      field("priority", "Priority (0 is first)", "number", { min: 0, max: 100, value: item.priority ?? 50, required: true }),
      field("usagePermission", "Feed and image usage", [
        ["", "Legacy approval"], ["unverified", "Unverified"], ["approved", "Approved"], ["restricted", "Restricted"],
      ]),
      field("enabled", "Enabled", "checkbox", { checked: item.enabled ?? false }),
      upload,
    ], item.id, async (values) => {
      const url = publicHttps(values.get("url"));
      const region = values.get("coverage");
      const ref = feedRef(region);
      const fallback = sourceFallback(region);
      const enabled = values.has("enabled");
      if (enabled && checkedUrl !== url) throw new Error("Test this URL and confirm the publisher and coverage before enabling.");
      const id = item.id ?? crypto.randomUUID();
      const usagePermission = String(values.get("usagePermission") ?? "");
      if (enabled && usagePermission !== "approved" && !(usagePermission === "" && item.enabled && item.url === url)) {
        throw new Error("Confirm feed and image permissions before enabling this source.");
      }
      const language = String(values.get("language") ?? "").trim().toLowerCase();
      if (!/^([a-z]{2,3}(-[a-z0-9]{2,8})*)?$/.test(language)) throw new Error("Enter a valid language code.");
      const entry = { id, url, publisher: requiredText(values.get("publisher"), 120), category: values.get("category"),
        enabled, priority: Number(values.get("priority")), region: feedRegions[region] ?? countryForRegion(region),
        language, usagePermission, healthStatus: checkedUrl === url && validation ? "verified" : "unverified",
        country: countryForRegion(region),
        city: feedRegions[region] ? String(values.get("city") ?? "").trim() : "",
        validation: checkedUrl === url ? validation : "" };
      if (entry.city.length > 100) throw new Error("Keep the city name to 100 characters.");
      await changeList(ref, "sources", (items) => {
        if (items.some(other => other.id !== entry.id && other.url === entry.url)) throw new Error("This feed is already configured.");
        return upsert(entry)(items);
      }, fallback);
      area.value = region;
      await loadPanel();
      message("Feed saved.");
    }, [
      action("Test RSS", async () => {
        const data = new FormData(form);
        const url = publicHttps(data.get("url"));
        checkedUrl = null;
        const result = await checkFeed(url, data.get("sample"));
        if (!confirm(result + ". Confirm the publisher and geographic coverage match this section.")) return;
        checkedUrl = url;
        validation = result;
        message(result);
      }),
      action("Clear form", () => formFor()),
    ]);
    form.elements.category.value = item.category ?? "National";
    form.elements.usagePermission.value = item.usagePermission ?? (item.enabled ? "" : "unverified");
    form.elements.coverage.value = item.coverage ?? coverage;
    if (item.id) {
      form.elements.coverage.disabled = true;
      const coverage = el("input");
      coverage.type = "hidden";
      coverage.name = "coverage";
      coverage.value = item.coverage;
      form.append(coverage);
    }
  }
  const draw = () => listTable(entries.map((item) => ({
    values: [item.publisher, countryForRegion(item.coverage), feedRegions[item.coverage] ?? "Nationwide",
      item.city ?? "", item.url, item.category, item.language ?? "", item.priority ?? 50,
      item.enabled ? "Enabled" : "Disabled", item.usagePermission || "Legacy",
      item.validation || "No recorded test"],
    buttons: () => [
      action("Edit", () => formFor(item)),
      action("Remove", async () => {
        if (!confirm("Remove this feed from the catalogue?")) return;
        await changeList(feedRef(item.coverage), "sources", (items) => items.filter((entry) => entry.id !== item.id), sourceFallback(item.coverage));
        await loadPanel();
      }),
    ],
  })), ["Publisher", "Country", "Region", "City", "Feed URL", "News category", "Language", "Priority", "Status", "Usage", "Validation", "Actions"]);
  const legacyActions = el('div');
  legacyActions.className = 'actions rss-legacy-actions';
  legacyActions.append(action('Back to country feeds', async () => {
    legacyFeeds = false;
    await loadPanel();
  }), action('Add legacy feed', () => formFor()));
  editor.prepend(legacyActions, el("p", entries.length + " configured · " + entries.filter((entry) => entry.enabled).length + " enabled"));
  search.oninput = draw;
  draw();
}

async function showContent(ticket, region, kind) {
  const ref = contentRef(region);
  const snapshot = await getDocs(query(ref, limit(100)));
  if (ticket !== view) return;
  const entries = snapshot.docs.filter((entry) => entry.data().kind === kind);
  const announcement = kind === "announcement";
  const sponsor = kind === "sponsor";
  function formFor(item = {}, target) {
    const fields = [
      field("headline", "Headline", "text", { required: true, maxLength: 300, value: item.headline ?? "" }),
      field("summary", "Description", "textarea", { required: true, maxLength: 2500, value: item.summary ?? "" }),
      field("start", sponsor ? "Start date" : "Publication date", "datetime-local", { required: true, value: dateString(item.publishedAtMs ?? Date.now()) }),
      field("end", "Expiration date", "datetime-local", { required: sponsor, value: dateString(item.expiresAtMs) }),
    ];
    if (!announcement) fields.push(
      field("publisher", sponsor ? "Advertiser" : "Publisher", "text", { required: true, maxLength: 120, value: item.publisher ?? "" }),
      field("originalUrl", sponsor ? "Destination URL" : "Original URL", "url", { required: true, maxLength: 1000, value: item.originalUrl ?? "" }),
      field("imageUrl", "Image URL", "url", { required: true, maxLength: 1000, value: item.imageUrl ?? "" }),
      field("category", "Category", categoryChoices),
    );
    function article(values) {
      const publishedAtMs = Date.parse(values.get("start"));
      const expiresAtMs = values.get("end") ? Date.parse(values.get("end")) : 0;
      if (!Number.isFinite(publishedAtMs) || (expiresAtMs && expiresAtMs <= publishedAtMs)) throw new Error("Expiration must follow the start date.");
      return { kind, headline: requiredText(values.get("headline"), 300), summary: requiredText(values.get("summary"), 2500),
        publisher: announcement ? "Quickies" : requiredText(values.get("publisher"), 120),
        originalUrl: announcement ? "" : publicHttps(values.get("originalUrl")),
        imageUrl: announcement ? "" : publicHttps(values.get("imageUrl")), category: values.get("category") ?? "Canada",
        publishedAtMs, expiresAtMs, updatedAt: serverTimestamp() };
    }
    async function save(values, state) {
      const entry = article(values);
      if (state === "published" && !announcement) await loadImage(entry.imageUrl);
      if (state === "published" && !confirm("Publish this item to " + (regions[region] ?? "the national audience") + "?")) return;
      await setDoc(target ?? doc(ref), { ...entry, status: state });
      await loadPanel();
      message(state === "published" ? "Published." : "Draft saved.");
    }
    const form = editForm(fields, Boolean(target), (data) => save(data, item.status === "published" ? "published" : "draft"), [
      action("Preview", async () => {
        if (!form.reportValidity()) return;
        const draft = article(new FormData(form));
        const preview = el("div");
        preview.className = "preview";
        if (sponsor) preview.append(el("strong", "Sponsored"));
        preview.append(el("h3", draft.headline), el("p", draft.summary), el("p", draft.publisher));
        if (!announcement) preview.prepend(await loadImage(draft.imageUrl));
        editor.querySelector(".preview")?.remove();
        editor.append(preview);
      }),
      action("Publish", async () => { if (form.reportValidity()) await save(new FormData(form), "published"); }),
      action("Clear form", () => formFor()),
    ]);
    if (!announcement) form.elements.category.value = item.category ?? "Canada";
  }
  formFor();
  if (announcement) editor.prepend(el("p", "Announcements appear inside Quickies. This page does not send push notifications."));
  const draw = () => listTable(entries.map((entry) => {
    const item = entry.data();
    return {
      values: [item.headline, item.publisher, item.status, new Date(item.publishedAtMs).toLocaleString()],
      buttons: () => [
        action("Edit", () => formFor(item, entry.ref)),
        ...(item.status === "published" ? [action("Unpublish", async () => {
          await updateDoc(entry.ref, { status: "draft", updatedAt: serverTimestamp() });
          await loadPanel();
        })] : []),
        action("Remove", async () => {
          if (!confirm("Permanently remove this item?")) return;
          await deleteDoc(entry.ref);
          await loadPanel();
        }),
      ],
    };
  }), ["Headline", "Publisher", "Status", "Publication date", "Actions"]);
  search.oninput = draw;
  draw();
}

async function showSettings(ticket, prompts) {
  const ref = configRef("editorial");
  const snapshot = await getDoc(ref);
  if (ticket !== view) return;
  const current = snapshot.data() ?? {};
  let promptFields = [];
  const promptKeys = ["shared", "ChatGPT", "Perplexity", "Grok"];
  if (prompts) {
    const response = await fetch(new URL("./default-research.json", import.meta.url));
    if (!response.ok) throw new Error("Could not load the shipped research prompts.");
    const defaults = await response.json();
    if (ticket !== view) return;
    let saved;
    try { saved = JSON.parse(current.masterPrompt ?? ""); } catch { saved = null; }
    if (saved?.version !== 2) {
      saved = current.masterPrompt ? { shared: defaults.shared + "\n\nEditorial formatting: " + current.masterPrompt } : {};
    }
    promptFields = promptKeys.map(key => field(key, key === "shared" ? "Shared research instructions" : key,
      "textarea", { maxLength: key === "shared" ? 3500 : 650, value: saved[key] || defaults[key] }));
    editor.append(el("p", defaults.evidence));
  }
  const fields = prompts ? promptFields : [
    field("adsEnabled", "Enable AdMob native ads", "checkbox", { checked: current.adsEnabled ?? true }),
    field("sponsorshipsEnabled", "Enable sponsored cards", "checkbox", { checked: current.sponsorshipsEnabled ?? false }),
    field("androidNativeAdVariant", "Android native ad unit", [["primary", "Quickies News Feed Ad"], ["alternate", "quickiesNEW"]], { value: current.androidNativeAdVariant ?? "primary" }),
    field("adFrequency", "News cards between placements", "number", { required: true, min: 3, max: 30, value: current.adFrequency ?? 6 }),
    field("activeRefreshMinutes", "Foreground RSS refresh interval (minutes)", "number", { required: true, min: 5, max: 120, value: current.activeRefreshMinutes ?? 15 }),
  ];
  editForm(fields, true, async (data) => {
    await runTransaction(db, async (transaction) => {
      const previous = (await transaction.get(ref)).data();
      const changes = prompts ? { masterPrompt: JSON.stringify({ version: 2, ...Object.fromEntries(promptKeys.map(key => [key, data.get(key).trim()])) }), masterPromptVersion: Math.min(10000, (previous?.masterPromptVersion ?? 0) + 1) } : {
        adsEnabled: data.has("adsEnabled"),
        androidNativeAdVariant: data.get("androidNativeAdVariant") === "alternate" ? "alternate" : "primary",
        sponsorshipsEnabled: data.has("sponsorshipsEnabled"),
        activeRefreshMinutes: Number(data.get("activeRefreshMinutes")), adFrequency: Number(data.get("adFrequency")),
      };
      transaction.set(ref, { adsEnabled: true, engagementEnabled: false, externalAiProviders: ["ChatGPT", "Perplexity", "Grok"], ...previous, ...changes });
    });
    message("Settings saved.");
  });
}

const audioCategories = ["All", "News", "Comedy", "Culture", "Business", "Sports", "Education", "Technology", "True Crime", "Health"];
const audioSourcesRef = () => collection(db, "audio_sources");
const audioSourcePageSize = 150;
const maxAudioSourcePages = 100;
const maxBlockedFeeds = 150;

function canonicalFeed(raw) {
  const url = new URL(publicHttps(raw));
  for (const key of [...url.searchParams.keys()]) if (/^(utm_|fbclid$)/i.test(key)) url.searchParams.delete(key);
  return url.href;
}
async function sourceKey(url) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(url));
  return btoa(String.fromCharCode(...new Uint8Array(digest))).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

async function loadAudioSourceEntries(ticket, kind) {
  const entries = [];
  let cursor;
  for (let page = 0; page < maxAudioSourcePages; page++) {
    const constraints = [where("kind", "==", kind), orderBy(documentId()), limit(audioSourcePageSize)];
    if (cursor) constraints.push(startAfter(cursor));
    const snapshot = await getDocs(query(audioSourcesRef(), ...constraints));
    if (ticket !== view) return null;
    entries.push(...snapshot.docs.map((entry) => ({ ...entry.data(), id: entry.id })));
    if (snapshot.size < audioSourcePageSize) return entries;
    cursor = snapshot.docs.at(-1);
  }
  throw new Error("The audio catalogue is too large to load safely. No partial list was displayed.");
}

async function changeAudioSourceBlocks(changes, operation) {
  const updates = await Promise.all(changes.map(async ({ url, blocked }) => ({
    key: await sourceKey(canonicalFeed(url)), blocked,
  })));
  const ref = configRef("audio_directory");
  await runTransaction(db, async (transaction) => {
    const previous = (await transaction.get(ref)).data() ?? {};
    const before = new Set(previous.blocked ?? []);
    const blocked = new Set(before);
    for (const update of updates) {
      if (update.blocked) blocked.add(update.key);
      else blocked.delete(update.key);
    }
    if (blocked.size > maxBlockedFeeds) {
      throw new Error("The blocked-feed list is full (150). Unblock an existing feed before disabling or removing another. Nothing was changed.");
    }
    await operation(transaction);
    if (blocked.size !== before.size || [...blocked].some((key) => !before.has(key))) {
      transaction.set(ref, { ...previous, blocked: [...blocked] });
    }
  });
}
async function probeAudio(raw) {
  let response;
  try {
    response = await fetch(publicHttps(raw), {
      method: "GET", headers: { Range: "bytes=0-0" }, credentials: "omit",
      referrerPolicy: "no-referrer", redirect: "error", signal: AbortSignal.timeout(10_000),
    });
  } catch {
    throw new Error("The origin blocked the browser, redirected the request, or timed out. The browser could not verify this stream.");
  }
  await response.body?.cancel().catch(() => {});
  if (!response.ok) throw new Error("The stream returned HTTP " + response.status + ".");
  if (!/^(audio\/|application\/(?:vnd\.apple\.mpegurl|x-mpegurl|octet-stream))/i.test(response.headers.get("Content-Type") || "")) {
    throw new Error("The stream did not return a supported audio content type.");
  }
  message("Audio response verified.");
}

async function audioProviderSettings(buttons) {
  const ref = configRef("audio_directory");
  const existing = (await getDoc(ref)).data() ?? {};
  const box = el("details");
  box.append(el("summary", "Discovery providers and blocked feeds"));
  const form = el("form");
  for (const [key, name] of buttons) form.append(field(key, name, "checkbox", { checked: existing[key] !== false }));
  form.append(field("block", "Block or unblock a public feed URL", "url", { maxLength: 1000 }));
  form.append(action("Save provider settings", null, "submit"));
  form.onsubmit = async (event) => {
    event.preventDefault();
    try {
      const data = new FormData(form);
      const changes = Object.fromEntries(buttons.map(([key]) => [key, data.has(key)]));
      const raw = String(data.get("block") ?? "").trim();
      const blockedKey = raw ? await sourceKey(canonicalFeed(raw)) : "";
      await runTransaction(db, async (transaction) => {
        const snapshot = await transaction.get(ref);
        const previous = snapshot.data() ?? {};
        const blocked = new Set(previous.blocked ?? []);
        if (blockedKey) {
          if (blocked.has(blockedKey)) blocked.delete(blockedKey);
          else blocked.add(blockedKey);
        }
        if (blocked.size > maxBlockedFeeds) throw new Error("The blocked-feed list is full.");
        transaction.set(ref, { ...previous, ...changes, blocked: [...blocked] });
      });
      form.elements.block.value = "";
      message(blockedKey ? "Provider settings and blocked-feed list updated." : "Provider settings saved.");
    } catch (error) { report(error); }
  };
  box.append(form);
  return box;
}

async function showAudioSources(ticket, kind) {
  const entries = await loadAudioSourceEntries(ticket, kind);
  if (entries === null) return;
  const providers = await audioProviderSettings(kind === "podcasts" ? [["apple", "Apple Podcasts discovery"]] : []);
  if (ticket !== view) return;
  const categoryChoices = audioCategories.slice(1).map((name) => [name, name]);
  function formFor(item = {}) {
    const form = editForm([
      field("name", "Display name", "text", { required: true, maxLength: 150, value: item.name ?? "" }),
      field("publisher", "Official publisher", "text", { required: true, maxLength: 150, value: item.publisher ?? "" }),
      field("url", "Public RSS URL", "url", { required: true, maxLength: 1000, value: item.url ?? "" }),
      field("site", "Official publisher page", "url", { required: true, maxLength: 1000, value: item.site ?? "" }),
      field("terms", "Permission or terms URL", "url", { required: true, maxLength: 1000, value: item.terms ?? "" }),
      field("artwork", "Artwork URL", "url", { maxLength: 1000, value: item.artwork ?? "" }),
      field("language", "Language code (e.g. en, fr)", "text", { maxLength: 12, value: item.language ?? "" }),
      field("country", "Country code (e.g. CA, US)", "text", { maxLength: 2, value: item.country ?? "" }),
      ...(kind === "podcasts" ? [field("category", "Category", categoryChoices, { value: item.category ?? "News" })] : []),
      field("priority", "Priority (0 is first)", "number", { min: 0, max: 100, value: item.priority ?? 50, required: true }),
      field("enabled", "Enabled", "checkbox", { checked: item.enabled !== false }),
      field("featured", "Featured and recommended", "checkbox", { checked: item.featured === true }),
      field("rssFile", "Optional downloaded RSS file for validation", "file", { accept: ".xml,.rss,.atom" }),
    ], item.id, async (data) => {
      const url = canonicalFeed(data.get("url"));
      const id = kind + "_" + await sourceKey(url);
      const record = {
        kind, url, name: requiredText(data.get("name"), 150), publisher: requiredText(data.get("publisher"), 150),
        site: publicHttps(data.get("site")), terms: publicHttps(data.get("terms")),
        artwork: data.get("artwork") ? publicHttps(data.get("artwork")) : "",
        language: String(data.get("language")).trim().toLowerCase(), country: String(data.get("country")).trim().toUpperCase(),
        category: kind === "podcasts" ? data.get("category") : "", priority: Number(data.get("priority")),
        enabled: data.has("enabled"), featured: data.has("featured"),
      };
      if (!/^([a-z]{2,3}(-[a-z0-9]{2,8})?)?$/.test(record.language) || !/^([A-Z]{2})?$/.test(record.country)) {
        throw new Error("Enter a valid language and country code or leave them blank.");
      }
      const changes = [{ url, blocked: !record.enabled }];
      if (item.id && item.id !== id) changes.unshift({ url: item.url, blocked: true });
      await changeAudioSourceBlocks(changes, async (transaction) => {
        const target = doc(audioSourcesRef(), id);
        if (id !== item.id && (await transaction.get(target)).exists()) throw new Error("That feed is already listed.");
        transaction.set(target, record);
        if (item.id && item.id !== id) transaction.delete(doc(audioSourcesRef(), item.id));
      });
      await loadPanel();
      message("Audio source saved.");
    }, [
      action("Test feed", async () => {
        const feed = await checkFeed(form.elements.url.value, form.elements.rssFile.files[0], true);
        message("Valid feed with an audio enclosure. Entries checked: " + feed.items);
      }),
      action("Test audio", async () => {
        const feed = await checkFeed(form.elements.url.value, form.elements.rssFile.files[0], true);
        await probeAudio(feed.url);
      }),
      action("Clear form", () => formFor()),
    ]);
  }
  formFor();
  editor.append(providers);
  const draw = () => listTable(entries.map((item) => ({
    values: [item.name, item.publisher, item.country, item.language, item.enabled ? "Enabled" : "Disabled", item.url],
    buttons: () => [
      action("Edit", () => formFor(item)),
      action(item.enabled ? "Disable" : "Enable", async () => {
        const enabled = !item.enabled;
        await changeAudioSourceBlocks([{ url: item.url, blocked: !enabled }], async (transaction) => {
          transaction.update(doc(audioSourcesRef(), item.id), { enabled });
        });
        await loadPanel();
      }),
      action("Remove", async () => {
        if (!confirm("Remove this audio source?")) return;
        await changeAudioSourceBlocks([{ url: item.url, blocked: true }], async (transaction) => {
          transaction.delete(doc(audioSourcesRef(), item.id));
        });
        await loadPanel();
      }),
    ],
  })), ["Name", "Publisher", "Country", "Language", "Status", "Feed", "Actions"]);
  search.oninput = draw;
  draw();
}

async function showRadio(ticket) {
  const ref = configRef("radio");
  const entries = (await getDoc(ref)).data()?.stations ?? [];
  const providers = await audioProviderSettings([["radioBrowser", "Radio Browser"], ["onlineRadios", "Online Radios"], ["icecast", "Icecast"]]);
  if (ticket !== view) return;
  function formFor(item = {}) {
    const form = editForm([
      field("name", "Station name", "text", { required: true, maxLength: 150, value: item.name ?? "" }),
      field("url", "Stream URL", "url", { required: true, maxLength: 1000, value: item.url ?? "" }),
      field("country", "Country", "text", { maxLength: 100, value: item.country ?? "" }),
      field("language", "Language", "text", { maxLength: 80, value: item.language ?? "" }),
    ], item.id, async (data) => {
      await changeList(ref, "stations", upsert({ id: item.id ?? crypto.randomUUID(), name: requiredText(data.get("name"), 150),
        url: publicHttps(data.get("url")), country: data.get("country").trim(), language: data.get("language").trim() }));
      await loadPanel();
      message("Station saved.");
    }, [action("Test stream", () => probeAudio(form.elements.url.value)), action("Clear form", () => formFor())]);
  }
  formFor();
  editor.append(providers);
  const draw = () => listTable(entries.map((item) => ({
    values: [item.name, item.country, item.language, item.url],
    buttons: () => [
      action("Edit", () => formFor(item)),
      action("Remove", async () => {
        if (!confirm("Remove this administrator-provided station?")) return;
        await changeList(ref, "stations", (items) => items.filter((entry) => entry.id !== item.id));
        await loadPanel();
      }),
    ],
  })), ["Station", "Country", "Language", "Stream", "Actions"]);
  search.oninput = draw;
  draw();
}

const builtInFeeds = [
  ["cbc_canada", "CBC Canada", "https://www.cbc.ca/webfeed/rss/rss-canada", "Canada"],
  ["cbc_politics", "CBC Politics", "https://www.cbc.ca/webfeed/rss/rss-politics", "Politics"],
  ["cbc_business", "CBC Business", "https://www.cbc.ca/webfeed/rss/rss-business", "Finance"],
  ["cbc_sports", "CBC Sports", "https://www.cbc.ca/webfeed/rss/rss-sports", "Sports"],
  ["cbc_tech", "CBC Tech", "https://www.cbc.ca/webfeed/rss/rss-technology", "Tech"],
  ["global_news", "Global News", "https://globalnews.ca/canada/feed/", "Canada"],
].map(([id, publisher, url, category]) => ({ id, publisher, url, category, region: "Canada", priority: 50, enabled: true }));

try {
  const result = await fetch("/__/firebase/init.json", { cache: "no-store" });
  if (!result.ok) throw new Error("Firebase Hosting has no web client configuration.");
  const config = await result.json();
  if (config.projectId !== project || !config.appId?.startsWith("1:493413811669:web:")) {
    throw new Error("Firebase Hosting returned an unexpected Quickies client configuration.");
  }
  const app = initializeApp(config);
  if (location.origin === "https://admin.quickies.online") {
    initializeAppCheck(app, {
      provider: new ReCaptchaEnterpriseProvider("6LeJTFAuAAAAAAvkscGrzl5V3a0Ctq9CBeZygTc2"),
      isTokenAutoRefreshEnabled: true,
    });
  }
  auth = getAuth(app);
  db = getFirestore(app, database);
  await setPersistence(auth, browserSessionPersistence);
  byId("login").hidden = false;
  byId("sign-in").onclick = () => signInWithPopup(auth, new GoogleAuthProvider()).catch(report);
  byId("sign-out").onclick = () => signOut(auth).catch(report);
  for (const button of panels) {
    button.onclick = () => {
      panel = button.dataset.panel;
      legacyFeeds = false;
      panels.forEach((entry) => entry.setAttribute("aria-pressed", String(entry === button)));
      options(area, panel === "feeds" ? feedAreas : allAreas);
      search.value = "";
      loadPanel().catch(report);
    };
  }
  area.onchange = () => loadPanel().catch(report);
  onAuthStateChanged(auth, async (user) => {
    const ticket = ++view;
    workspace.hidden = true;
    byId("login").hidden = Boolean(user);
    byId("sign-out").hidden = !user;
    editor.replaceChildren();
    results.replaceChildren();
    if (!user) { message(""); return; }
    message("Verifying administrator access…");
    try {
      await getDoc(doc(db, "admin_access", "portal"));
      if (ticket !== view || auth.currentUser?.uid !== user.uid) return;
      workspace.hidden = false;
      panels[0].click();
    } catch (error) {
      if (ticket === view) report(error);
    }
  });
} catch (error) {
  report(error);
}
