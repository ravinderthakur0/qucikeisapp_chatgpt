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
