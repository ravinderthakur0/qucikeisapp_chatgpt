const assert = require('node:assert/strict');
const test = require('node:test');
const {reportFailure} = require('./rss-health');

test('client failures are aggregated and retries do not increase the count', async () => {
  const records = new Map();
  const db = {
    doc: path => path,
    runTransaction: run => run({
      get: async ref => ({data: () => records.get(ref)}),
      set: (ref, record) => records.set(ref, record),
    }),
  };
  const batch = 'a'.repeat(32);
  const failure = {operation:'radio_search',provider:'radio_browser',reason:'http',status:503};
  const input = {country:'CA',batch,failure};
  await reportFailure(db, input, 'first');
  await reportFailure(db, input, 'duplicate');
  await reportFailure(db, {...input,batch:'b'.repeat(32)}, 'latest');
  assert.equal(records.size, 1);
  assert.deepEqual([...records.values()][0], {
    country:'CA', ...failure, lastAttempt:'latest', count:2, batches:['b'.repeat(32),batch],
  });
  await assert.rejects(reportFailure(db, {...input,failure:{...failure,url:'private'}}, 'bad'));
  await assert.rejects(reportFailure(db, {...input,failure:{...failure,provider:'private.example'}}, 'bad'));
});

test('weekly summaries deduplicate chunks and count only approved source identities', async () => {
  const {reportSummary} = require('./rss-health');
  const url = 'https://publisher.example/feed';
  const records = new Map([['public_config/rss-CA', {sources:[{url, publisher:'Publisher'}]}]]);
  const db = {
    doc: path => path,
    runTransaction: run => run({
      get: async ref => ({exists:records.has(ref),data:() => records.get(ref)}),
      set: (ref, value) => records.set(ref, value),
    }),
  };
  const now = {toMillis: () => Date.UTC(2026, 11, 21)};
  const entry = {operation:'rss_feed',provider:'publisher',reason:'http',status:503,source:url,count:2};
  const payload = {country:'CA',day:'2026-12-19',batch:'a'.repeat(32)+'-0',entries:[entry,{...entry,source:'https://unknown.example/rss'}]};
  await reportSummary(db, payload, now);
  await reportSummary(db, payload, now);
  const summary = records.get('client_health_days/2026-12-19-CA');
  assert.deepEqual(summary.counts, {'rss_feed|publisher|http|503':2});
  assert.equal(Object.values(summary.feedFailures)[0].reasons['http/503'], 2);
  await assert.rejects(reportSummary(db, {...payload,day:'2026-11-01'}, now));
});
