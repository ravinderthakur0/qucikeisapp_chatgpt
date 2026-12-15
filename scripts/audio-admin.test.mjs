import assert from "node:assert/strict";
import { webcrypto } from "node:crypto";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const portal = readFileSync(new URL("../admin-web/portal.mjs", import.meta.url), "utf8");
const first = portal.indexOf("const audioSourcePageSize =");
const last = portal.indexOf("async function probeAudio(raw)", first);
assert(first >= 0 && last > first, "The portal audio data helpers must exist; update extraction if they move.");
const helpers = portal.slice(first, last);
const configRef = "public_config/audio_directory";
const sourceRef = "audio_sources/one";
const feed = "https://example.org/feed.xml";

function harness(initial = []) {
  const documents = new Map(initial.map(([key, value]) => [key, structuredClone(value)]));
  const reads = [];
  const commits = [];
  let afterQuery;
  const context = vm.createContext({
    URL, TextEncoder, crypto: webcrypto, btoa: globalThis.btoa,
    publicHttps: value => String(value), db: {}, view: 1,
    audioSourcesRef: () => "audio_sources", configRef: id => "public_config/" + id,
    documentId: () => "__name__",
    where: (field, operator, value) => ({ type: "where", field, operator, value }),
    orderBy: field => ({ type: "order", field }),
    limit: count => ({ type: "limit", count }),
    startAfter: cursor => ({ type: "cursor", cursor }),
    query: (ref, ...constraints) => ({ ref, constraints }),
    getDocs: async query => {
      reads.push(query);
      let matches = [...documents].filter(([path]) => path.startsWith(query.ref + "/"));
      for (const filter of query.constraints.filter(item => item.type === "where")) {
        assert.equal(filter.operator, "==");
        matches = matches.filter(([, data]) => data[filter.field] === filter.value);
      }
      matches.sort(([a], [b]) => a.localeCompare(b));
      const cursor = query.constraints.find(item => item.type === "cursor")?.cursor;
      const offset = cursor ? matches.findIndex(([path]) => path === query.ref + "/" + cursor.id) + 1 : 0;
      if (cursor) assert(offset > 0, "Cursor must belong to the requested collection and filter.");
      const count = query.constraints.find(item => item.type === "limit")?.count;
      assert(count > 0 && count <= 150, "Every page must remain within the deployed list limit.");
      const docs = matches.slice(offset, offset + count).map(([path, value]) => ({
        id: path.slice(query.ref.length + 1), data: () => structuredClone(value),
      }));
      afterQuery?.(reads.length, context);
      return { docs, size: docs.length };
    },
    runTransaction: async (_, callback) => {
      const pending = [];
      await callback({
        get: async ref => {
          assert.equal(pending.length, 0, "Firestore transactions must finish reads before writes.");
          return { data: () => structuredClone(documents.get(ref)) };
        },
        set: (ref, value) => pending.push({ type: "set", ref, value: structuredClone(value) }),
        update: (ref, value) => {
          assert(documents.has(ref), "Updating a missing source must fail.");
          pending.push({ type: "set", ref, value: { ...documents.get(ref), ...structuredClone(value) } });
        },
        delete: ref => pending.push({ type: "delete", ref }),
      });
      for (const write of pending) {
        if (write.type === "delete") documents.delete(write.ref);
        else documents.set(write.ref, write.value);
      }
      commits.push(pending);
    },
  });
  vm.runInContext(helpers, context, { filename: "portal-audio-data-helpers.mjs" });
  for (const name of ["canonicalFeed", "sourceKey", "loadAudioSourceEntries", "changeAudioSourceBlocks"]) {
    assert.equal(typeof context[name], "function", "Missing production helper: " + name);
  }
  const bounds = vm.runInContext("({ audioSourcePageSize, maxAudioSourcePages, maxBlockedFeeds })", context);
  return { context, documents, reads, commits, bounds, afterQuery: callback => { afterQuery = callback; } };
}

const rows = (count, kind = "podcasts") => Array.from({ length: count }, (_, index) => [
  "audio_sources/" + kind + "_" + String(index).padStart(5, "0"), { kind, name: "Source " + index, enabled: true },
]);
const flags = { apple: false, radioBrowser: true, onlineRadios: false, icecast: true };

test("Audio admin loads more than 250 sources with stable cursors and the requested kind only", async () => {
  const h = harness([...rows(451), ...rows(23, "briefs")]);
  const loaded = await h.context.loadAudioSourceEntries(1, "podcasts");
  assert.equal(loaded.length, 451);
  assert.equal(new Set(loaded.map(item => item.id)).size, 451);
  assert(loaded.every(item => item.kind === "podcasts"));
  assert(h.reads.length >= 4);
  assert(h.reads.every(query => query.constraints.some(item => item.type === "order" && item.field === "__name__")));
  assert(h.reads.slice(1).every(query => query.constraints.some(item => item.type === "cursor")));
});

test("Changing panels cancels pagination and discards already loaded partial results", async () => {
  const h = harness(rows(451));
  h.afterQuery((page, context) => { if (page === 2) context.view = 2; });
  assert.equal(await h.context.loadAudioSourceEntries(1, "podcasts"), null);
  assert.equal(h.reads.length, 2);
});

test("The bounded pagination limit reports an error instead of silently truncating the list", async () => {
  const h = harness();
  for (const [key, value] of rows(h.bounds.audioSourcePageSize * h.bounds.maxAudioSourcePages + 1)) {
    h.documents.set(key, value);
  }
  await assert.rejects(h.context.loadAudioSourceEntries(1, "podcasts"), /No partial list/);
  assert.equal(h.reads.length, h.bounds.maxAudioSourcePages);
});

test("Disable, enable and remove update the source and its tombstone atomically while preserving provider flags", async () => {
  const h = harness([[configRef, { ...flags, blocked: [] }], [sourceRef, { url: feed, enabled: true }]]);
  const key = await h.context.sourceKey(feed);
  await h.context.changeAudioSourceBlocks([{ url: feed + "?utm_source=test", blocked: true }], async tx => {
    tx.update(sourceRef, { enabled: false });
  });
  assert.equal(h.documents.get(sourceRef).enabled, false);
  assert.deepEqual(h.documents.get(configRef), { ...flags, blocked: [key] });
  assert.equal(h.commits.length, 1);
  assert.equal(h.commits[0].length, 2);

  await h.context.changeAudioSourceBlocks([{ url: feed, blocked: false }], async tx => {
    tx.update(sourceRef, { enabled: true });
  });
  assert.equal(h.documents.get(sourceRef).enabled, true);
  assert.deepEqual(h.documents.get(configRef), { ...flags, blocked: [] });

  await h.context.changeAudioSourceBlocks([{ url: feed, blocked: true }], async tx => { tx.delete(sourceRef); });
  assert.equal(h.documents.has(sourceRef), false);
  assert.deepEqual(h.documents.get(configRef), { ...flags, blocked: [key] });
});

test("The 150-block limit rejects a disable without changing the source or provider settings", async () => {
  const blocked = Array.from({ length: 150 }, (_, index) => String(index).padStart(43, "0"));
  const h = harness([[configRef, { ...flags, blocked }], [sourceRef, { url: feed, enabled: true }]]);
  let operationCalled = false;
  await assert.rejects(h.context.changeAudioSourceBlocks([{ url: feed, blocked: true }], async tx => {
    operationCalled = true;
    tx.update(sourceRef, { enabled: false });
  }), /Nothing was changed/);
  assert.equal(operationCalled, false);
  assert.equal(h.documents.get(sourceRef).enabled, true);
  assert.deepEqual(h.documents.get(configRef), { ...flags, blocked });
  assert.equal(h.commits.length, 0);
});

test("Replacing a feed URL at the block limit suppresses the old URL and unblocks the replacement together", async () => {
  const oldFeed = "https://example.org/old.xml";
  const h = harness([[sourceRef, { url: oldFeed, enabled: true }]]);
  const replacementKey = await h.context.sourceKey(feed);
  const oldKey = await h.context.sourceKey(oldFeed);
  h.documents.set(configRef, { ...flags,
    blocked: [replacementKey, ...Array.from({ length: 149 }, (_, index) => String(index).padStart(43, "0"))],
  });
  await h.context.changeAudioSourceBlocks([{ url: oldFeed, blocked: true }, { url: feed, blocked: false }], async tx => {
    tx.delete(sourceRef);
    tx.set("audio_sources/replacement", { url: feed, enabled: true });
  });
  const { blocked, ...savedFlags } = h.documents.get(configRef);
  assert.deepEqual(savedFlags, flags);
  assert.equal(blocked.length, 150);
  assert(blocked.includes(oldKey));
  assert(!blocked.includes(replacementKey));
  assert.equal(h.documents.has(sourceRef), false);
  assert.equal(h.documents.get("audio_sources/replacement").enabled, true);
  assert.equal(h.commits.length, 1);
});

test("A failed source operation rolls back its writes and does not save a tombstone", async () => {
  const h = harness([[configRef, { ...flags, blocked: [] }], [sourceRef, { url: feed, enabled: true }]]);
  await assert.rejects(h.context.changeAudioSourceBlocks([{ url: feed, blocked: true }], async tx => {
    tx.update(sourceRef, { enabled: false });
    throw new Error("A conflicting source already exists");
  }), /conflicting source/);
  assert.equal(h.documents.get(sourceRef).enabled, true);
  assert.deepEqual(h.documents.get(configRef), { ...flags, blocked: [] });
  assert.equal(h.commits.length, 0);
});
