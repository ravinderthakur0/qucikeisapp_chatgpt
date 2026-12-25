const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require("@firebase/rules-unit-testing");
const { test, before, after, beforeEach } = require("node:test");
const fs = require("node:fs");

let testEnv;
const PROJECT_ID = process.env.GCP_PROJECT || "demo-quickies-beta";
const READER_UID = "reader_alice";
const OTHER_UID = "reader_bob";
const ADMIN_UID = "admin_preety";
const ADMIN_EMAIL = "preetythakur1992@gmail.com";

const [emulatorHost, emulatorPortStr] = (process.env.FIRESTORE_EMULATOR_HOST || "127.0.0.1:8085").split(":");
const emulatorPort = parseInt(emulatorPortStr, 10);

function validArticlePayload(overrides = {}) {
  const now = new Date(Date.now() - 1000);
  return {
    headline: "Ottawa announces clean grid financing framework",
    summary: "Federal ministers outlined new clean electricity investments across provinces.",
    category: "Canada",
    publisher: "CBC Canada",
    author: "Staff Reporter",
    creditText: "Source: CBC News",
    originalUrl: "https://www.cbc.ca/news/canada/clean-grid-2026",
    canonicalHash: "cbc_clean_grid_2026",
    imageUrl: "https://i.cbc.ca/sample.jpg",
    showImage: true,
    feedId: "cbc_canada",
    status: "review",
    sponsored: false,
    publishedAtIso: "2026-12-02T14:00:00Z",
    publishedAtMs: Date.now() - 60000,
    createdAt: now,
    updatedAt: now,
    ...overrides,
  };
}

function validFeedPayload(overrides = {}) {
  const now = new Date(Date.now() - 1000);
  return {
    name: "CBC Canada",
    url: "https://www.cbc.ca/webfeed/rss/rss-canada",
    category: "Canada",
    publishMode: "review",
    enabled: true,
    showImages: true,
    creditText: "Headline & summary via CBC News",
    importedCount: 0,
    createdAt: now,
    updatedAt: now,
    ...overrides,
  };
}

before(async () => {
  const rules = fs.readFileSync("./firestore.rules", "utf8");
  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules,
      host: emulatorHost,
      port: emulatorPort,
    },
  });
});

after(async () => {
  if (testEnv) {
    await testEnv.cleanup();
  }
});

beforeEach(async () => {
  if (testEnv) {
    await testEnv.clearFirestore();
  }
});

test("Guests: published stories and sanitized public configuration only", async () => {
  const unauthDb = testEnv.unauthenticatedContext().firestore();
  await assertFails(unauthDb.collection("articles").where("status", "==", "published").get());
  await assertFails(unauthDb.collection("feeds").get());
  await assertFails(unauthDb.collection("app_config").doc("editorial").get());
  await assertFails(unauthDb.collection("users").doc(READER_UID).get());
});

test("Articles: readers can only read/list published articles; review queue hidden; writes denied", async () => {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.collection("articles").doc("art_pub").set(validArticlePayload({ status: "published" }));
    await db.collection("articles").doc("art_rev").set(validArticlePayload({ status: "review", canonicalHash: "rev_1" }));
  });

  const readerDb = testEnv.authenticatedContext(READER_UID).firestore();
  // Reader can get published article
  await assertSucceeds(readerDb.collection("articles").doc("art_pub").get());
  // Reader CANNOT get review article
  await assertFails(readerDb.collection("articles").doc("art_rev").get());
  // Reader filtered list of published succeeds (matches NewsRepository)
  await assertSucceeds(readerDb.collection("articles").where("status", "==", "published").limit(100).get());
  // Reader unfiltered list fails
  await assertFails(readerDb.collection("articles").get());
  // Reader cannot create or update articles
  await assertFails(readerDb.collection("articles").doc("art_new").set(validArticlePayload()));
  await assertFails(readerDb.collection("articles").doc("art_pub").update({ status: "unpublished", updatedAt: new Date(Date.now() - 500) }));
});

test("Articles & Feeds: verified admin succeeds; spoofed unverified email rejected", async () => {
  const verifiedAdminDb = testEnv
    .authenticatedContext(ADMIN_UID, { email: ADMIN_EMAIL, email_verified: true })
    .firestore();
  const spoofedAdminDb = testEnv
    .authenticatedContext("spoof_uid", { email: ADMIN_EMAIL, email_verified: false })
    .firestore();

  // Spoofed unverified email must fail
  await assertFails(spoofedAdminDb.collection("feeds").doc("cbc_canada").set(validFeedPayload()));
  await assertFails(spoofedAdminDb.collection("articles").doc("art_1").set(validArticlePayload()));

  // Verified admin creates feed and review article
  await assertSucceeds(verifiedAdminDb.collection("feeds").doc("cbc_canada").set(validFeedPayload()));
  await assertSucceeds(verifiedAdminDb.collection("articles").doc("art_1").set(validArticlePayload()));

  // Verified admin lists review queue and approves/publishes article
  await assertSucceeds(verifiedAdminDb.collection("articles").where("status", "==", "review").get());
  await assertSucceeds(
    verifiedAdminDb.collection("articles").doc("art_1").update({
      status: "published",
      updatedAt: new Date(Date.now() - 500),
    })
  );

  // Reject ghost field ("id") on create and tampered future timestamp
  await assertFails(
    verifiedAdminDb.collection("articles").doc("art_bad_id").set(validArticlePayload({ id: "art_bad_id" }))
  );
  await assertFails(
    verifiedAdminDb.collection("articles").doc("art_future").set(
      validArticlePayload({ createdAt: new Date(Date.now() + 60000), updatedAt: new Date(Date.now() + 60000) })
    )
  );
});

test("Legacy configuration: verified admin only", async () => {
  const verifiedAdminDb = testEnv
    .authenticatedContext(ADMIN_UID, { email: ADMIN_EMAIL, email_verified: true })
    .firestore();
  const readerDb = testEnv.authenticatedContext(READER_UID).firestore();

  const configPayload = {
    aiPlusEnabled: true,
    dailyAiLimit: 10,
    sponsorshipsEnabled: false,
    sponsorLabel: "Sponsored",
    updatedAt: new Date(Date.now() - 1000),
  };

  await assertFails(readerDb.collection("app_config").doc("editorial").set(configPayload));
  await assertSucceeds(verifiedAdminDb.collection("app_config").doc("editorial").set(configPayload));
  await assertFails(readerDb.collection("app_config").doc("editorial").get());
  await assertFails(readerDb.collection("app_config").get());
});

test("User profile, saved articles & favorite radio stations: strict per-user isolation", async () => {
  const aliceDb = testEnv.authenticatedContext(READER_UID).firestore();
  const bobDb = testEnv.authenticatedContext(OTHER_UID).firestore();
  const now = new Date(Date.now() - 1000);

  // User profile create & partial update
  await assertSucceeds(
    aliceDb.collection("users").doc(READER_UID).set({
      userId: READER_UID,
      displayName: "Alice",
      darkCardTheme: false,
      plusPlan: "free",
      dailyAiDate: "2026-12-02",
      dailyAiUsed: 0,
      createdAt: now,
      updatedAt: now,
    })
  );
  await assertSucceeds(
    aliceDb.collection("users").doc(READER_UID).update({
      darkCardTheme: true,
      updatedAt: new Date(Date.now() - 500),
    })
  );
  // Shadow field injection rejected
  await assertFails(
    aliceDb.collection("users").doc(READER_UID).update({
      role: "admin",
      updatedAt: new Date(Date.now() - 500),
    })
  );
  // Cross-user profile read/write rejected
  await assertFails(bobDb.collection("users").doc(READER_UID).get());
  await assertFails(bobDb.collection("users").get());

  // Saved articles subcollection (including empty list before create)
  await assertSucceeds(aliceDb.collection("users").doc(READER_UID).collection("saved_articles").get());
  await assertSucceeds(
    aliceDb.collection("users").doc(READER_UID).collection("saved_articles").doc("art_pub").set({
      userId: READER_UID,
      articleId: "art_pub",
      headline: "Canada grid update",
      summary: "Summary text.",
      category: "Canada",
      publisher: "CBC Canada",
      originalUrl: "https://www.cbc.ca/news/canada/clean-grid-2026",
      showImage: true,
      publishedAtIso: "2026-12-02T14:00:00Z",
      publishedAtMs: Date.now() - 60000,
      createdAt: now,
    })
  );
  await assertFails(bobDb.collection("users").doc(READER_UID).collection("saved_articles").get());

  // Favorite stations subcollection
  await assertSucceeds(aliceDb.collection("users").doc(READER_UID).collection("favorite_stations").get());
  await assertSucceeds(
    aliceDb.collection("users").doc(READER_UID).collection("favorite_stations").doc("station_cbc1").set({
      userId: READER_UID,
      stationUuid: "station_cbc1",
      name: "CBC Radio One Toronto",
      streamUrl: "https://cbcradiolive.akamaized.net/hls/live/2041036/ES_R1ETR/master.m3u8",
      country: "Canada",
      state: "Ontario",
      tags: "news,talk,canada",
      codec: "AAC",
      bitrate: 128,
      createdAt: now,
    })
  );
  await assertFails(bobDb.collection("users").doc(READER_UID).collection("favorite_stations").get());
});

test("Beta rules expose bounded published queries and permitted public settings", async () => {
  const admin = testEnv.authenticatedContext("iKP09xv3v4Op3dKZc1Zmm5dRsS63", { email: "work.ravinderthakur@gmail.com", email_verified: true, firebase: { sign_in_provider: "google.com" } }).firestore();
  const guest = testEnv.unauthenticatedContext().firestore();
  const reader = testEnv.authenticatedContext(READER_UID).firestore();
  await assertSucceeds(admin.collection("public_config").doc("editorial").set({
    adsEnabled: false, engagementEnabled: false, externalAiProviders: ["ChatGPT"]
  }));
  await assertSucceeds(guest.collection("public_config").doc("editorial").get());
  await assertFails(guest.collection("public_config").get());
  await assertFails(reader.collection("public_config").doc("rss").set({ sources: [] }));
  await assertFails(admin.collection("public_config").doc("editorial").update({ providerSecret: "invalid" }));
  await assertSucceeds(admin.collection("articles").doc("article_test_public").set(validArticlePayload({ status: "published" })));
  await assertSucceeds(guest.collection("articles").where("status", "==", "published").limit(100).get());
  await assertFails(admin.collection("articles").doc("article_test_no_photo").set(validArticlePayload({ status: "published", imageUrl: null })));
  await assertFails(reader.collection("backend_config").doc("ai").get());
  for (const path of ["ai_user_quota", "ai_spending", "engagement", "engagement_actor", "coin_balances"]) {
    await assertFails(reader.collection(path).doc("record").set({ value: 1 }));
    await assertFails(reader.collection(path).doc("record").get());
  }
});

test("Portal: Google UID and verified email are all required; draft and config writes are protected", async () => {
  const { FieldValue } = require("firebase/compat/app").default.firestore;
  const uid = "iKP09xv3v4Op3dKZc1Zmm5dRsS63";
  const email = "work.ravinderthakur@gmail.com";
  const token = { email, email_verified: true, firebase: { sign_in_provider: "google.com" } };
  const admin = testEnv.authenticatedContext(uid, token).firestore();
  const guest = testEnv.unauthenticatedContext().firestore();
  const denied = [
    guest,
    testEnv.authenticatedContext("different_uid", token).firestore(),
    testEnv.authenticatedContext(uid, { ...token, email_verified: false }).firestore(),
    testEnv.authenticatedContext(uid, { ...token, email: "other@example.com" }).firestore(),
    testEnv.authenticatedContext(uid, { ...token, firebase: { sign_in_provider: "password" } }).firestore(),
  ];
  const ref = (client) => client.doc("reader_content/NS/items/test-item");
  const local = (client) => client.doc("public_config/local-NS");
  const access = (client) => client.doc("admin_access/portal");
  const item = { kind: "article", headline: "Regional headline", summary: "Description", publisher: "Publisher",
    category: "Canada", originalUrl: "https://example.com/news", imageUrl: "https://example.com/photo.jpg",
    status: "draft", publishedAtMs: Date.now(), expiresAtMs: 0, updatedAt: FieldValue.serverTimestamp() };
  await assertSucceeds(access(admin).get());
  await assertSucceeds(ref(admin).set(item));
  await assertSucceeds(local(admin).set({ sources: [], revision: 1 }));
  await assertSucceeds(local(guest).get());
  for (const id of ["local-US", "local-US-CA", "local-US-WY", "local-US-DC", "local-IN", "local-IN-PB", "local-IN-DH"]) {
    await assertSucceeds(admin.doc("public_config/" + id).set({ sources: [], revision: 1 }));
    await assertSucceeds(guest.doc("public_config/" + id).get());
    await assertFails(guest.doc("public_config/" + id).set({ sources: [], revision: 2 }));
  }
  await assertFails(admin.doc("public_config/local-US-ZZ").set({ sources: [], revision: 1 }));
  await assertFails(guest.doc("public_config/local-US-ZZ").get());
  await assertFails(admin.doc("public_config/local-IN-ZZ").set({ sources: [], revision: 1 }));
  await assertFails(guest.doc("public_config/local-IN-ZZ").get());
  await assertFails(admin.doc("public_config/local-IN-PB").set({ sources: [] }));
  await assertFails(ref(guest).get());
  await assertFails(guest.collection("reader_content/NS/items").limit(100).get());
  for (const client of denied) {
    await assertFails(access(client).get());
    await assertFails(ref(client).set(item));
    await assertFails(ref(client).delete());
    await assertFails(local(client).set({ sources: [], revision: 2 }));
  }
  await assertFails(ref(admin).update({ originalUrl: "javascript:alert(1)", updatedAt: FieldValue.serverTimestamp() }));
  await assertFails(ref(admin).update({ kind: "sponsor", updatedAt: FieldValue.serverTimestamp() }));
  await assertSucceeds(ref(admin).update({ status: "published", updatedAt: FieldValue.serverTimestamp() }));
  const published = await assertSucceeds(guest.collection("reader_content/NS/items").where("status", "==", "published").limit(100).get());
  if (published.size !== 1) throw new Error("Published article missing from guest query");
  await assertSucceeds(ref(admin).update({ status: "draft", updatedAt: FieldValue.serverTimestamp() }));
  await assertFails(ref(guest).get());
  await assertSucceeds(ref(admin).delete());
});

test("Audio source rules expose only enabled sources and restrict management to the portal administrator", async () => {
  const admin = testEnv.authenticatedContext("iKP09xv3v4Op3dKZc1Zmm5dRsS63", {
    email: "work.ravinderthakur@gmail.com", email_verified: true, firebase: { sign_in_provider: "google.com" },
  }).firestore();
  const guest = testEnv.unauthenticatedContext().firestore();
  const collection = "audio_sources";
  const name = "briefs_" + "a".repeat(43);
  const record = {
    kind: "briefs", url: "https://publisher.example/news.xml", name: "Bulletins", publisher: "Publisher",
    site: "https://publisher.example/", terms: "https://publisher.example/terms", artwork: "",
    country: "CA", language: "en", category: "", priority: 50, enabled: true, featured: true,
  };
  await assertFails(guest.collection(collection).doc(name).set(record));
  await assertSucceeds(admin.collection(collection).doc(name).set(record));
  await assertSucceeds(guest.collection(collection).where("enabled", "==", true).limit(150).get());
  await assertFails(guest.collection(collection).get());
  await assertFails(admin.collection(collection).doc(name).update({ providerSecret: "invalid" }));
  await assertSucceeds(admin.collection(collection).doc(name).update({ enabled: false }));
  await assertFails(guest.collection(collection).doc(name).get());
  await assertSucceeds(admin.collection(collection).doc(name).get());
  await assertSucceeds(admin.doc("public_config/audio_directory").set({ apple: true, blocked: [] }));
  await assertSucceeds(guest.doc("public_config/audio_directory").get());
  await assertFails(guest.doc("public_config/audio_directory").update({ apple: false }));
  await assertFails(admin.doc("public_config/audio_directory").update({ appleKey: "invalid" }));
});

test("RSS catalogue accepts expanded admin lists and keeps the size and access boundaries", async () => {
  const admin = testEnv.authenticatedContext("iKP09xv3v4Op3dKZc1Zmm5dRsS63", {
    email: "work.ravinderthakur@gmail.com", email_verified: true, firebase: { sign_in_provider: "google.com" },
  }).firestore();
  const guest = testEnv.unauthenticatedContext().firestore();
  const sources = Array.from({ length: 80 }, (_, index) => ({
    id: "rss" + index, url: "https://news.example/" + index, publisher: "Example", category: "Culture",
  }));
  await assertSucceeds(admin.doc("public_config/rss").set({ sources }));
  await assertSucceeds(admin.doc("public_config/local-NS").set({ sources, revision: 1 }));
  await assertSucceeds(guest.doc("public_config/local-NS").get());
  await assertFails(guest.doc("public_config/rss").set({ sources: [] }));
  const priority = {sources, revision:1};
  await assertSucceeds(admin.doc("public_config/rss-CA").set(priority));
  await assertSucceeds(guest.doc("public_config/rss-CA").get());
  await assertFails(guest.doc("public_config/rss-CA").set(priority));
  await assertFails(admin.doc("public_config/rss-CA").set({...priority,revision:0}));
  await assertFails(guest.collection("rss_health").get());
  await assertFails(guest.doc("rss_health/report").set({failures:0}));
  await assertSucceeds(admin.collection("rss_health").get());
  await assertFails(guest.collection("client_health_manual").get());
  await assertFails(guest.doc("client_health_manual/fake").set({events:[]}));
  await assertFails(admin.doc("client_health_manual/fake").set({events:[]}));
  await assertSucceeds(admin.collection("client_health_manual").get());
  await assertFails(guest.doc("client_health_limits/manual").get());
  const {report}=require('./functions/rss-health');
  const assert=require('node:assert/strict');
  const codes=['CA','US','IN','GB','AU','NZ'];
  const catalogues=codes.map(code=>JSON.parse(fs.readFileSync('flutter_app/assets/news/rss-'+code+'.json','utf8')));
  const all=catalogues.flat();
  assert.equal(new Set(all.map(r=>r.url)).size,1241);
  assert.equal(all.filter(r=>r.low).length,467);
  await assertSucceeds(admin.runTransaction(async tx=>{
    const refs=codes.map(c=>admin.doc('public_config/rss-'+c));
    await Promise.all(refs.map(ref=>tx.get(ref)));
    refs.forEach((ref,i)=>tx.set(ref,{sources:catalogues[i],revision:2}));
  }));
  for(const [i,code] of codes.entries()){
    assert.deepEqual((await guest.doc('public_config/rss-'+code).get()).data().sources,catalogues[i]);
  }
  const event={url:all[0].url,status:503,reason:'http',elapsedMs:40,received:0,accepted:0,imageRejected:0};
  const send=(key,events)=>testEnv.withSecurityRulesDisabled(async ctx=>{
    await report(ctx.firestore(),{country:'CA',batch:key.repeat(32),events},new Date());
  });
  await send('a',[event]);
  await send('a',[event]);
  await send('b',[{...event,status:200,reason:'',received:5,accepted:3,imageRejected:2}]);
  const saved=(await admin.collection('rss_health').get()).docs;
  assert.equal(saved.length,1);
  const row=saved[0].data();
  assert.deepEqual([row.failures,row.successes,row.consecutiveFailures,row.received,row.accepted,row.imageRejected],[1,1,0,5,3,2]);
  assert.ok(row.lastSuccess);
  await assert.rejects(send('c',[{...event,accepted:5000}]));

  const {reportSummary} = require('./functions/rss-health');
  const {healthOverview} = await import('./admin-web/diagnostics.mjs');
  const now = require('firebase/compat/app').default.firestore.Timestamp.now();
  const successUtc = now.toMillis() - 8 * 86400000;
  const summary = {country:'CA', day:new Date(successUtc).toISOString().slice(0,10),
    batch:'d'.repeat(32)+'-0', entries:[
      {operation:'rss_feed',provider:'publisher',source:event.url,status:200,reason:'',count:5,successUtc},
      {operation:'rss_feed',provider:'publisher',source:event.url,status:503,reason:'http',count:2},
      {operation:'playback',provider:'radio_stream',status:0,reason:'timeout',count:3},
      {operation:'podcast_feed',provider:'podcast_publisher',status:0,reason:'invalid',count:1},
    ]};
  await testEnv.withSecurityRulesDisabled(async ctx => {
    const db = ctx.firestore();
    await reportSummary(db, summary, now);
    await reportSummary(db, summary, now);
  });
  const snapshots = await admin.collection('client_health_days').get();
  const result = healthOverview(snapshots.docs.map(doc => doc.data()));
  assert.equal(result.sync, successUtc);
  assert.equal(result.upload, now.toMillis());
  assert.deepEqual(result.services.RSS, {failed:2,total:7});
  assert.equal(result.services.Radio.failed, 3);
  assert.equal(result.services['Podcasts and briefs'].failed, 1);
  await assertFails(guest.collection('client_health_days').get());
  await assertFails(guest.doc('client_health_days/fake').set({country:'CA'}));

  await assertFails(admin.doc("public_config/rss").set({ sources: Array(401).fill(sources[0]) }));
});
