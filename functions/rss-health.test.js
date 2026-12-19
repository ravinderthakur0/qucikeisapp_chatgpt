const {test} = require('node:test');
const assert = require('node:assert/strict');
const {report, aggregate} = require('./rss-health');
const source = {country:'CA', category:'Local', url:'https://example.org/news', publisher:'Test'};
const event = {url:source.url, reason:'', status:200, received:4, accepted:3, imageRejected:1, elapsedMs:53};
test('health totals survive installations and replay of a delivered batch', async () => {
  const records = new Map([['public_config/rss-CA',{sources:[source]}]]);
  function client() {
    return {doc:path=>path, runTransaction:fn=>fn({
      get: async ref=>({exists:records.has(ref), data:()=>records.get(ref)}),
      set:(ref,value)=>records.set(ref,value)
    })};
  }
  const first = {country:'CA',batch:'a'.repeat(32),events:[event,{...event,url:'https://example.org/other'}]};
  await report(client(),first,10);
  await report(client(),first,20);
  await report(client(),{...first,batch:'b'.repeat(32),events:[{...event,reason:'http',status:503,received:0,accepted:0,imageRejected:0}]},30);
  assert.equal(records.size,2);
  const health = [...records.values()][1];
  assert.deepEqual([health.lastSuccess,health.successes,health.failures,health.consecutiveFailures,health.accepted,health.imageRejected],[10,1,1,1,3,1]);
  assert.throws(()=>aggregate(health,source,{...event,accepted:5},40));
});
