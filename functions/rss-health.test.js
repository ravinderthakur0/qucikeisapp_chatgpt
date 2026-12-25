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

test('manual reports require auth, attestation, safe counters and atomic rolling limits', async () => {
  const {reportManual} = require('./rss-health');
  const records = new Map();
  const db = {
    doc: id => ({id}),
    runTransaction: run => run({
      get: async ref => ({exists:records.has(ref.id),data:() => records.get(ref.id)}),
      set: (ref, value) => records.set(ref.id, value),
    }),
  };
  let t = 100000000;
  const manual = {install:'a'.repeat(32),receipt:'b'.repeat(32),catalogue:[1,2,3,4],
    events:[['feed','internet','http',2,350,503,1,1]]};
  const send = (changes={},auth=true,app=true) => reportManual(db, {
    auth:auth && {uid:'reader',token:{firebase:{sign_in_provider:'anonymous'}}},
    app:app && {appId:'quickies'},data:{manual:{...manual,...changes}},
  },{toMillis:()=>t});
  await assert.rejects(send({},false));
  await assert.rejects(send({},true,false));
  await assert.rejects(send({raw:'private'}));
  await assert.rejects(send({events:[['secret','internet','ok',1,0,0,0,0]]}));
  await assert.rejects(send({events:Array(61).fill(manual.events[0])}));
  assert.equal((await send()).received,t);
  t++;
  assert.equal((await send()).received,t-1);
  const second = {receipt:'c'.repeat(32)};
  await assert.rejects(send(second));
  await assert.rejects(send({...second,install:'d'.repeat(32)}));
  t += 86400000;
  records.set('client_health_limits/manual',{day:Math.floor(t/86400000),daily:500});
  await assert.rejects(send(second));
  records.delete('client_health_limits/manual');
  assert.equal((await send(second)).ok,true);
});
