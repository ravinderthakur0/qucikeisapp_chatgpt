import test from 'node:test';
import assert from 'node:assert/strict';
import {sameRows, workerStatus, catalogueRevision} from '../admin-web/diagnostics.mjs';
import audio from '../cloudflare/audio-api/worker.mjs';
import {clientForecast} from '../cloudflare/weather-proxy/worker.mjs';

test('workbook imports leave unchanged revisions alone', () => {
  assert.equal(sameRows([{enabled:true,url:'a'}],[{url:'a',enabled:true}]), true);
  assert.equal(sameRows([{enabled:true}],[{enabled:false}]), false);
});

test('dashboard distinguishes incomplete results and masks Firestore reads', async (t) => {
  t.mock.method(globalThis, 'fetch', async input => {
    const url = new URL(input);
    if (url.pathname.endsWith('/rss-NZ')) {
      assert.equal(url.searchParams.get('mask.fieldPaths'), 'revision');
      return Response.json({fields:{revision:{integerValue:'8'}}});
    }
    assert.equal(url.pathname, '/adminStatus');
    return Response.json({status: url.searchParams.get('service') === 'D1'
      ? 'Import in progress' : 'Partial catalogue'});
  });
  assert.equal(await workerStatus('D1'), 'Import in progress');
  assert.equal(await workerStatus('Podcasts'), 'Partial catalogue');
  assert.equal(await catalogueRevision('demo','db','NZ'),'8');
});

test('admin can read public Worker responses without exposing private bindings', async () => {
  const url = new Request('https://example.invalid/health');
  for (const ready of [null,'120308']) {
    const response = await audio.fetch(url, {DB:{prepare:() => ({first:async () => ready})}});
    assert.equal(response.status,ready ? 200 : 503);
    assert.equal(response.headers.get('Access-Control-Allow-Origin'),'https://admin.quickies.online');
  }
  assert.equal(clientForecast(new Response('test')).headers.get('Access-Control-Allow-Origin'),
    'https://admin.quickies.online');
});
