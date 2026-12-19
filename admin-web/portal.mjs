import {readPriorityWorkbook,stagePriority,countries,exportPriority,loadWorkbookLibrary} from './prioritized.mjs';
import { initializeApp } from "https://www.gstatic.com/firebasejs/13.4.0/firebase-app.js";
import {
  getAuth, GoogleAuthProvider, onAuthStateChanged, signInWithPopup, signOut,
  setPersistence, browserSessionPersistence,
} from "https://www.gstatic.com/firebasejs/13.4.0/firebase-auth.js";
import {
  collection, doc, deleteDoc, documentId, getDoc, getDocs, getFirestore, limit, orderBy, query,
  runTransaction, serverTimestamp, setDoc, startAfter, updateDoc, where,
} from "https://www.gstatic.com/firebasejs/13.4.0/firebase-firestore.js";
import { categories, checkFeed, loadImage, publicHttps, regions, requiredText } from "./validation.mjs";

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
  const regionNeeded = Boolean(kind);
  const list = Boolean(kind) || ["feeds", "radio", "briefs", "podcasts"].includes(panel);
  byId("panel-title").textContent = panels.find((button) => button.dataset.panel === panel).textContent;
  byId("region-label").hidden = !regionNeeded;
  byId("search-label").hidden = !list;
  editor.replaceChildren();
  results.replaceChildren();
  search.oninput = null;
  message("Loading…");
  if (panel === "feeds") await workbookControls(ticket);
  else if (kind) await showContent(ticket, area.value, kind);
  else if (panel === "radio") await showRadio(ticket);
  else if (panel === "briefs" || panel === "podcasts") await showAudioSources(ticket, panel);
  else if (panel === "analytics") {
    editor.append(el("p", "Aggregate app usage is unavailable in this portal."));
    const link = el("a", "Open Firebase Analytics");
    link.href = "https://console.firebase.google.com/project/quickiesnewsapp/analytics";
    editor.append(link);
  } else await showSettings(ticket, panel === "prompts");
  if (ticket === view && panel !== "feeds") message("");
}

async function changeList(ref, property, operation, fallback = []) {
  await runTransaction(db, async (transaction) => {
    const snapshot = await transaction.get(ref);
    const data = snapshot.data();
    const current = data?.[property] ?? fallback;
    const updated = operation(current);
    const maximum = ref.id.startsWith('rss-') ? 1000 : 32;
    if (updated.length > maximum) throw new Error("A list can contain up to " + maximum + " entries.");
    const payload = { [property]: updated, revision: (data?.revision ?? 0) + 1 };
    transaction.set(ref, payload);
  });
}
const upsert = (entry) => (items) => [...items.filter((item) => item.id !== entry.id), entry];

// Admin probes run independently of the optional App Check client reporter.
async function probeSource(item) {
  const start = performance.now();
  const metrics = {status:0,received:0,accepted:0,imageRejected:0};
  let reason = '';
  try {
    await checkFeed(item.url, null, false, metrics);
  } catch (error) {
    reason = String(error.message).slice(0,200);
  }
  const elapsedMs = Math.min(120000,Math.round(performance.now()-start));
  const bytes = new TextEncoder().encode(item.url);
  const hash = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),n=>n.toString(16).padStart(2,'0')).join('');
  const ref = doc(db,'rss_health','admin-'+hash);
  await runTransaction(db,async tx=>{
    const prior=(await tx.get(ref)).data()??{};
    const {publisher,url,country,category}=item;
    tx.set(ref,{publisher,url,country,category,reason,elapsedMs,status:metrics.status,
      lastAttempt:serverTimestamp(),lastSuccess:reason?(prior.lastSuccess??null):serverTimestamp(),
      successes:(prior.successes??0)+Number(!reason), failures:(prior.failures??0)+Number(!!reason),
      consecutiveFailures:reason?(prior.consecutiveFailures??0)+1:0,
      received:(prior.received??0)+metrics.received,accepted:(prior.accepted??0)+metrics.accepted,
      imageRejected:(prior.imageRejected??0)+metrics.imageRejected});
  });
  message(item.publisher+' · '+(reason||'Sample passed')+' · '+elapsedMs+' ms');
}

async function workbookControls(ticket) {
  const controls = el("div");
  controls.className = "workbook-controls";
  const picker=el('select');
  options(picker,Object.entries(countries).map(([name,code])=>[code,name]));
  async function review(){
    const requested=picker.value;
      const ref=configRef('rss-'+requested);
    const snap=await getDoc(ref);
    if(ticket!==view || requested!==picker.value)return;
      const rows=snap.data()?.sources??[];
    const draw=()=>listTable(rows.map(item=>({
      values:[item.publisher,item.province,item.city,item.category,item.url,item.low?'Low':item.grade,item.usagePermission,item.enabled?'Enabled':'Disabled'],
      buttons:()=>{
          const sample=field("sample", "RSS XML if browser fetch is blocked", "file", {accept:".xml,.rss,.atom,application/xml,text/xml"});
          const toggle=action(item.enabled?'Disable':'Test & enable',async()=>{
        let fields={enabled:false};
        if(!item.enabled){
          const file=sample.querySelector('input').files[0];
            const validation=await checkFeed(publicHttps(item.url),file);
            if(ticket!==view || picker.value!==item.country) throw Error('Reload the selected country before enabling a source.');
          if(!confirm(validation+' · '+item.publisher+' · '+item.country+' '+item.province+' '+item.city+' · '+item.category+'\nConfirm publisher, coverage and authorization for commercial feed and image use.'))return;
          fields={enabled:true,usagePermission:'approved',validation,healthStatus:'verified'};
        }
        await changeList(ref,'sources',current=>{
          const row=current.find(s=>s.url===item.url);
          if(!row||row.publisher!==item.publisher||row.enabled!==item.enabled||row.category!==item.category||row.province!==item.province||row.city!==item.city)throw Error('Reload to review changes.');
          return current.map(s=>s.url===item.url?{...s,...fields}:s);
        },[]);
        await review();
        });
        return item.enabled?[action('Check sample',()=>probeSource(item)),toggle]:[toggle,sample];
        }
    })),['Publisher','Region','City','Category','URL','Order','Usage','Status','Actions']);
    search.oninput=draw;
    draw();
    message(rows.length+' prioritized sources · '+rows.filter(r=>r.enabled).length+' enabled');
  }
picker.onchange=()=>review().catch(report);
  controls.append(picker,action('Refresh sources',review));
  const note = el("p");
  const upload = el("input");
  upload.type = "file";
  upload.accept = ".xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
  const label = el("label", "Excel workbook");
  label.append(upload);
  const apply = action("Apply workbook", async () => {
    if (!parsed) return;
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
          tx.set(refs[i],{sources,revision:(previous?.revision??0)+1});
        });
      });
      await loadPanel();
      message('Updated six country catalogues. Previous rows retained. Review pending sources before enabling.');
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
        const groups=readPriorityWorkbook(xlsx,book);
        if(ticket!==view || upload.files[0]!==file)return;
        parsed=groups;
        const rows=Object.values(groups).flat();
        note.textContent=rows.filter(r=>!r.low).length+' primary and '+rows.filter(r=>r.low).length+' low-priority sources. Apply to update six countries. New sources start disabled.';
        apply.hidden=false;
    } catch (error) {
      if (ticket === view && upload.files[0] === file) note.textContent = error.message;
    }
  };
controls.append(action('Export prioritized RSS', async()=>{
   const xlsx=await loadWorkbookLibrary();
   const groups=Object.fromEntries(await Promise.all(Object.values(countries).map(async code=>{
     const snap=await getDoc(configRef('rss-'+code));
     if(!snap.exists()) throw Error('Import the six-country workbook first.');
     return [code,snap.data().sources];
   })));
   xlsx.writeFile(exportPriority(xlsx,groups),'Quickies_RSS_Prioritized.xlsx',{bookType:'xlsx',compression:true});
 }), action('Export RSS health (.txt)', async ()=>{
    const snapshot=await getDocs(collection(db,'rss_health'));
    const fields=['origin','publisher','url','country','category','status','reason','elapsedMs','successes','failures','consecutiveFailures','lastAttempt','lastSuccess','received','accepted','imageRejected'];
    const report=[fields.join('\t'),...snapshot.docs.map(doc=>{
      const row={...doc.data(),origin:doc.id.startsWith('admin-')?'Browser sample':'Reader'};
      return fields.map(key=>String(row[key]?.toDate?.().toISOString()??row[key]??'').replace(/[\t\r\n]/g,' ')).join('\t');
    })].join('\n');
    const link=document.createElement('a');
    link.href=URL.createObjectURL(new Blob([report],{type:'text/plain;charset=utf-8'}));
    link.download='Quickies-RSS-health.txt';
    link.click();
    setTimeout(()=>URL.revokeObjectURL(link.href),1000);
  }), label, apply, note);
  editor.append(controls);
  await review();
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
    field("adFrequency", "Legacy placement interval (Flutter uses 5)", "number", { required: true, min: 3, max: 30, value: current.adFrequency ?? 5 }),
    field("activeRefreshMinutes", "Foreground RSS refresh interval (minutes)", "number", { required: true, min: 5, max: 120, value: current.activeRefreshMinutes ?? 15 }),
  ];
  editForm(fields, true, async (data) => {
    await runTransaction(db, async (transaction) => {
      const previous = (await transaction.get(ref)).data();
      const changes = prompts ? { masterPrompt: JSON.stringify({ version: 2, ...Object.fromEntries(promptKeys.map(key => [key, data.get(key).trim()])) }), masterPromptVersion: Math.min(10000, (previous?.masterPromptVersion ?? 0) + 1) } : {
        adsEnabled: data.has("adsEnabled"),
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

try {
  const result = await fetch("/__/firebase/init.json", { cache: "no-store" });
  if (!result.ok) throw new Error("Firebase Hosting has no web client configuration.");
  const config = await result.json();
  if (config.projectId !== project || !config.appId?.startsWith("1:493413811669:web:")) {
    throw new Error("Firebase Hosting returned an unexpected Quickies client configuration.");
  }
  const app = initializeApp(config);
  auth = getAuth(app);
  db = getFirestore(app, database);
  await setPersistence(auth, browserSessionPersistence);
  byId("login").hidden = false;
  byId("sign-in").onclick = () => signInWithPopup(auth, new GoogleAuthProvider()).catch(report);
  byId("sign-out").onclick = () => signOut(auth).catch(report);
  for (const button of panels) {
    button.onclick = () => {
      panel = button.dataset.panel;
      panels.forEach((entry) => entry.setAttribute("aria-pressed", String(entry === button)));
      options(area, allAreas);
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
