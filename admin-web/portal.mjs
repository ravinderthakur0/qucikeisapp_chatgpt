import { initializeApp } from "https://www.gstatic.com/firebasejs/13.4.0/firebase-app.js";
import {
  getAuth, GoogleAuthProvider, onAuthStateChanged, signInWithPopup, signOut,
  setPersistence, browserSessionPersistence,
} from "https://www.gstatic.com/firebasejs/13.4.0/firebase-auth.js";
import {
  collection, doc, getDoc, getDocs, getFirestore, limit, query, serverTimestamp,
  setDoc, updateDoc, where, writeBatch,
} from "https://www.gstatic.com/firebasejs/13.4.0/firebase-firestore-lite.js";

const project = "quickiesnewsapp";
const database = "ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a";
const categories = ["Canada", "Politics", "Finance", "Business", "Tech", "Climate", "Sports", "Culture", "World"];
const byId = (id) => document.getElementById(id);
const status = byId("status");
const workspace = byId("workspace");
const signIn = byId("sign-in");
const signOutButton = byId("sign-out");

for (const select of document.querySelectorAll("[data-categories]")) {
  for (const category of categories) select.add(new Option(category, category));
}

try {
  const response = await fetch("/__/firebase/init.json", { cache: "no-store" });
  if (!response.ok) throw new Error("Firebase Hosting has no web client configuration.");
  const config = await response.json();
  if (config.projectId !== project || !config.appId?.startsWith("1:493413811669:web:")) {
    throw new Error("Register the Quickies Admin web app in the verified Firebase project.");
  }
  const app = initializeApp(config);
  const auth = getAuth(app);
  const db = getFirestore(app, database);
  await setPersistence(auth, browserSessionPersistence);
  let activeUser = null;
  let selected = "feeds";
  const loaded = new Set();

  function report(error) {
    status.textContent = error.code === "permission-denied"
      ? "Firestore denied access. Check administrator membership and the rules for this section."
      : error.message || "The request failed.";
  }

  async function load(panel, user = activeUser) {
    if (panel === "feeds") {
      const snapshot = await getDocs(query(collection(db, "feeds"), limit(100)));
      if (user !== activeUser) return;
      renderList("feed-list", snapshot.docs, (item) => {
        const data = item.data();
        return [data.name, `${data.category} · ${data.enabled ? "Enabled" : "Disabled"}`,
          data.enabled ? "Disable" : "Enable", async () => updateDoc(item.ref, { enabled: !data.enabled, updatedAt: serverTimestamp() })];
      }, () => load(panel));
    } else if (panel === "articles") {
      const snapshot = await getDocs(query(collection(db, "articles"), where("status", "in", ["review", "published", "unpublished"]), limit(100)));
      if (user !== activeUser) return;
      renderList("article-list", snapshot.docs, (item) => {
        const data = item.data();
        const publish = data.status !== "published";
        return [data.headline, `${data.publisher} · ${data.status}`, publish ? "Publish" : "Unpublish", async () => {
          if (publish) validHttps(data.imageUrl);
          if (!window.confirm(publish ? "Publish this article?" : "Unpublish this article?")) return;
          await updateDoc(item.ref, { status: publish ? "published" : "unpublished", updatedAt: serverTimestamp() });
        }];
      }, () => load(panel));
    } else {
      const [editorial, rss] = await Promise.all([
        getDoc(doc(db, "public_config", "editorial")), getDoc(doc(db, "public_config", "rss")),
      ]);
      if (user !== activeUser) return;
      const values = editorial.data() || {};
      const fields = byId("settings-form").elements;
      fields.adsEnabled.checked = values.adsEnabled ?? true;
      fields.sponsorshipsEnabled.checked = values.sponsorshipsEnabled ?? false;
      fields.adFrequency.value = values.adFrequency ?? 6;
      fields.researchMaxArticles.value = values.researchMaxArticles ?? 40;
      fields.masterPrompt.value = values.masterPrompt ?? "";
      byId("rss-form").elements.sources.value = JSON.stringify(rss.data()?.sources ?? [], null, 2);
    }
    if (user === activeUser) loaded.add(panel);
  }

  onAuthStateChanged(auth, async (user) => {
    activeUser = user;
    workspace.hidden = true;
    signIn.hidden = user !== null;
    signOutButton.hidden = user === null;
    loaded.clear();
    byId("feed-list").replaceChildren();
    byId("article-list").replaceChildren();
    document.querySelectorAll("form").forEach((form) => form.reset());
    if (!user) {
      status.textContent = "Sign in with an authorized Quickies administrator account.";
      return;
    }
    status.textContent = "Verifying administrator access…";
    try {
      // The feed query itself is admin-only. Rules verify the account for every subsequent operation.
      await load("feeds", user);
      if (activeUser !== user) return;
      selected = "feeds";
      selectPanel(selected);
      workspace.hidden = false;
      status.textContent = "";
    } catch (error) {
      if (activeUser === user) report(error);
    }
  });

  signIn.onclick = () => signInWithPopup(auth, new GoogleAuthProvider()).catch(report);
  signOutButton.onclick = () => signOut(auth).catch(report);

  function selectPanel(panel) {
    for (const button of document.querySelectorAll("[data-panel]")) {
      button.setAttribute("aria-pressed", String(button.dataset.panel === panel));
      byId(button.dataset.panel).hidden = button.dataset.panel !== panel;
    }
  }

  for (const button of document.querySelectorAll("[data-panel]")) {
    button.onclick = async () => {
      selected = button.dataset.panel;
      selectPanel(selected);
      if (!loaded.has(selected)) await load(selected).catch(report);
    };
  }

  formAction("feed-form", async (data) => {
    await setDoc(doc(collection(db, "feeds")), {
      name: data.get("name").trim(), url: validHttps(data.get("url")), category: data.get("category"),
      publishMode: data.get("publishMode"), enabled: true, showImages: true, importedCount: 0,
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    });
    byId("feed-form").reset();
    await load("feeds");
  }, report);

  formAction("article-form", async (data) => {
    const originalUrl = validHttps(data.get("originalUrl"));
    const imageUrl = validHttps(data.get("imageUrl"));
    const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(originalUrl));
    const canonicalHash = [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
    const id = `manual-${canonicalHash}`;
    const target = doc(db, "articles", id);
    if ((await getDoc(target)).exists()) throw new Error("This article is already in the queue.");
    const publishedAtMs = Date.now();
    await setDoc(target, {
      originalUrl, imageUrl, canonicalHash, headline: data.get("headline").trim(), summary: data.get("summary").trim(),
      publisher: data.get("publisher").trim(), category: data.get("category"), showImage: true,
      sponsored: data.has("sponsored"), sponsorPriority: Number(data.get("sponsorPriority")),
      status: "review", publishedAtMs, publishedAtIso: new Date(publishedAtMs).toISOString(),
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    });
    byId("article-form").reset();
    await load("articles");
  }, report);

  formAction("settings-form", async (data) => {
    const target = doc(db, "public_config", "editorial");
    const snapshot = await getDoc(target);
    const batch = writeBatch(db);
    const fields = {
      adsEnabled: data.has("adsEnabled"), sponsorshipsEnabled: data.has("sponsorshipsEnabled"), adFrequency: Number(data.get("adFrequency")),
      researchMaxArticles: Number(data.get("researchMaxArticles")), masterPrompt: data.get("masterPrompt").trim(),
    };
    if (snapshot.exists()) batch.update(target, fields);
    else batch.set(target, { engagementEnabled: false, externalAiProviders: ["ChatGPT", "Perplexity", "Grok"], ...fields });
    await batch.commit();
  }, report);

  formAction("rss-form", async (data) => {
    const raw = JSON.parse(data.get("sources"));
    if (!Array.isArray(raw) || raw.length > 32) throw new Error("Use an array of up to 32 RSS source objects.");
    const sources = raw.map((item) => {
      if (typeof item.id !== "string" || !/^[a-zA-Z0-9_-]{1,128}$/.test(item.id) ||
          typeof item.publisher !== "string" || !item.publisher.trim() || !categories.includes(item.category)) {
        throw new Error("Each RSS source needs an id, publisher and valid category.");
      }
      return {
        id: item.id, publisher: item.publisher.trim().slice(0, 120), url: validHttps(item.url), category: item.category,
        region: String(item.region || "").slice(0, 100), priority: Math.min(100, Math.max(0, Math.trunc(Number(item.priority) || 0))),
        enabled: item.enabled !== false,
      };
    });
    await setDoc(doc(db, "public_config", "rss"), { sources });
  }, report);
} catch (error) {
  status.textContent = error.message;
}

function validHttps(raw) {
  const url = new URL(raw);
  if (url.protocol !== "https:" || url.username || url.password || raw.length > 1000) {
    throw new Error("Use a public HTTPS URL.");
  }
  url.hash = "";
  return url.href;
}

function formAction(id, action, report) {
  const form = byId(id);
  form.onsubmit = async (event) => {
    event.preventDefault();
    const button = event.submitter;
    if (button.disabled) return;
    button.disabled = true;
    try {
      await action(new FormData(form));
      status.textContent = "Saved.";
    } catch (error) {
      report(error);
    } finally {
      button.disabled = false;
    }
  };
}

function renderList(id, documents, describe, refresh) {
  const entries = documents.map((item) => {
    const [name, subtitle, actionLabel, action] = describe(item);
    const row = document.createElement("div");
    row.className = "entry";
    const text = document.createElement("div");
    const title = document.createElement("strong");
    const details = document.createElement("small");
    const button = document.createElement("button");
    title.textContent = name;
    details.textContent = subtitle;
    button.textContent = actionLabel;
    button.onclick = async () => {
      button.disabled = true;
      try {
        await action();
        await refresh();
      } catch (error) {
        status.textContent = error.code === "permission-denied" ? "Firestore denied this change." : error.message;
      } finally {
        button.disabled = false;
      }
    };
    text.append(title, details);
    row.append(text, button);
    return row;
  });
  byId(id).replaceChildren(...(entries.length ? entries : [document.createTextNode("No entries.")]));
}
