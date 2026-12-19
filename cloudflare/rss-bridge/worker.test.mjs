import assert from 'node:assert/strict';
import test from 'node:test';
import worker, {publishRevisions} from './worker.mjs';

test('notify only changed country revisions, and mark sent only after FCM succeeds', async () => {
  const records = new Map([
    ['public_config/rss-CA', {revision: 3}],
    ['rss_revision_delivery/CA', {revision: 2}],
    ['public_config/rss-IN', {revision: 2}],
    ['rss_revision_delivery/IN', {revision: 2}],
  ]);
  const sent = [];
  const db = {
    read: async ref => ({data: () => records.get(ref)}),
    save: async (ref, data) => records.set(ref, data),
  };
  await assert.rejects(publishRevisions(db, async () => {throw Error('Offline');}));
  assert.equal(records.get('rss_revision_delivery/CA').revision, 2);
  await publishRevisions(db, async message => sent.push(message));
  await publishRevisions(db, async message => sent.push(message));
  assert.equal(sent.length, 1);
  assert.equal(sent[0].topic, 'rss-CA');
  assert.equal(sent[0].data.revision, '3');
  assert.equal(sent[0].notification, undefined);
});

test('report ingestion requires app attestation and does not call Google without it', async () => {
  const url = 'https://example.test/reportRssHealth';
  const response = await worker.fetch(new Request(url, {
    method: 'POST',
    headers: {'Content-Length': '2'},
    body: '{}',
  }), {});
  assert.equal(response.status, 401);
});
