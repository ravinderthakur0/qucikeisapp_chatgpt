import assert from 'node:assert/strict';
import test from 'node:test';
import worker, {adminStatus, publishRevisions} from './worker.mjs';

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

test('a country edit sends only the changed slice from the last delivered revision', async () => {
  const rows = [{url:'a'}, {url:'b'}, {url:'c'}];
  const changed = {...rows[1], enabled:false};
  const records = new Map([
    ['public_config/rss-CA', {revision:4, sources:[rows[0], changed, rows[2]]}],
    ['rss_revision_delivery/CA', {revision:3, sources:rows, initialized:true}],
  ]);
  const sent = [];
  await publishRevisions({
    read: async ref => ({data: () => records.get(ref)}),
    save: async (ref, data) => records.set(ref, data),
  }, async message => sent.push(message));
  assert.equal(sent.length, 1);
  assert.deepEqual(JSON.parse(sent[0].data.patch), {base:3, start:1, remove:1, rows:[changed]});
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

test('relay verifies project, token and anonymous sign-in for manual submissions', async () => {
  const {verifyReader} = await import('./worker.mjs');
  const {generateKeyPair, SignJWT} = await import('jose');
  const keys = await generateKeyPair('RS256');
  async function verify(provider, audience = 'quickiesnewsapp') {
    const token = await new SignJWT({firebase:{sign_in_provider:provider},auth_time:Math.floor(Date.now()/1000)})
      .setProtectedHeader({alg:'RS256'}).setIssuer('https://securetoken.google.com/quickiesnewsapp')
      .setSubject('test-user').setAudience(audience).setIssuedAt().setExpirationTime('2m').sign(keys.privateKey);
    return verifyReader(new Request('https://example.test', {headers:{Authorization:'Bearer ' + token}}), keys.publicKey);
  }
  assert.equal((await verify('anonymous')).uid, 'test-user');
  assert.equal(await verify('anonymous','another-project'), null);
  assert.equal(await verify('password'), null);
});

test('partial D1 searches retain imported rows without claiming completeness', async () => {
  const {default:audio} = await import('../audio-api/worker.mjs');
  const previous = globalThis.caches;
  globalThis.caches = {default:{match:async () => null}};
  try {
    const env = {
      SEARCH_LIMIT:{limit:async () => ({success:true})},
      DB:{prepare:() => ({first:async () => null,bind:() => ({all:async () => ({
        results:[{id:1,payload:JSON.stringify({item:{title:'Radio'}})}],
      })})})},
    };
    const reply = await audio.fetch(new Request('https://test.invalid/v1/search?kind=radio'), env, {});
    assert.equal(reply.status,200);
    assert.deepEqual(await reply.json(),{complete:false,items:[{title:'Radio'}],nextCursor:null});
    assert.equal((await audio.fetch(new Request('https://test.invalid/health'),env,{})).status,503);
  } finally {
    globalThis.caches = previous;
  }
});

test('admin status exposes bounded public checks without touching relay credentials', async () => {
  const origin = 'https://admin.quickies.online';
  const url = 'https://example.test/adminStatus?service=D1';
  const fetchStatus = async input => {
    assert.equal(input, 'https://terminal.quickies.online/health');
    return Response.json({status:'importing'}, {status:503});
  };
  const noOrigin = await adminStatus(new Request(url), fetchStatus);
  assert.equal(noOrigin.status, 403);
  const response = await adminStatus(new Request(url, {headers:{Origin:origin}}), fetchStatus);
  assert.equal(response.headers.get('Access-Control-Allow-Origin'), origin);
  assert.deepEqual(await response.json(), {status:'Import in progress'});
  const unexpected = await adminStatus(new Request(
    'https://example.test/adminStatus?service=https://example.net/', {headers:{Origin:origin}},
  ), () => assert.fail('Unexpected upstream request'));
  assert.equal(unexpected.status, 400);
});
