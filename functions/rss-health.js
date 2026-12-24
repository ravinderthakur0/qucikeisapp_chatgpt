const {digest}=require('./policy');
const reasons = new Set(['','timeout','network','http','invalid','empty','blocked','rate_limited']);
function aggregate(previous, source, event, now) {
  const {status,reason,elapsedMs,received,accepted,imageRejected}=event;
  if(!reasons.has(reason) || ![status,elapsedMs,received,accepted,imageRejected].every(n=>Number.isInteger(n)&&n>=0&&n<=120000)
    || status>599 || (!reason && (status<200 || (status>=300 && status!==304))) || accepted+imageRejected>received) throw Error('Invalid observation');
  const {publisher,url,country,category}=source;
  return {publisher,url,country,category,status,reason,elapsedMs,lastAttempt:now,
    successes:(previous.successes||0)+Number(!reason), failures:(previous.failures||0)+Number(!!reason),
    consecutiveFailures:reason?(previous.consecutiveFailures||0)+1:0,
    lastSuccess:reason?(previous.lastSuccess||null):now,
    received:(previous.received||0)+received,accepted:(previous.accepted||0)+accepted,
    imageRejected:(previous.imageRejected||0)+imageRejected};
}
async function report(db, data, now) {
  const {country,batch,events}=data||{};
  if(!['CA','US','IN','GB','AU','NZ'].includes(country)||typeof batch!=='string'||!/^[a-f0-9]{32}$/.test(batch)
    || !Array.isArray(events)||!events.length||events.length>25) throw Error('Invalid batch');
  return db.runTransaction(async tx=>{
    const config=await tx.get(db.doc('public_config/rss-'+country));
    if(!config.exists) throw Error('Catalogue unavailable');
    const sources=new Map(config.data().sources.filter(s=>s.country===country).map(s=>[s.url,s]));
    const updates=new Map();
    for(const event of events) {
      const source=sources.get(event.url);
      if(!source) continue;
      if(!updates.has(source.url)){
        const ref=db.doc('rss_health/'+digest(source.url));
        const saved=(await tx.get(ref)).data()||{};
        updates.set(source.url,{ref,saved});
      }
      const entry=updates.get(source.url);
      if(entry.saved.batches?.includes(batch)) continue;
      entry.value=aggregate(entry.value||entry.saved,source,event,now);
    }
    for(const {ref,value,saved} of updates.values()) if(value) tx.set(ref,{...value,batches:[batch,...(saved.batches||[])].slice(0,64)});
    return {ok:true};
  });
}
module.exports={aggregate,report};

const operations = new Set([
  'rss_sync', 'radio_setup', 'radio_search', 'brief_search', 'podcast_search', 'playback',
]);
const providers = new Set([
  'firestore_catalogue', 'reader', 'local_catalogue', 'radio_browser', 'online_radios', 'icecast',
  'quickies_audio', 'apple', 'radio_stream', 'spoken_stream',
]);
async function reportFailure(db, {country, batch, failure}, now) {
  if (!['CA', 'US', 'IN', 'GB', 'AU', 'NZ'].includes(country) ||
      typeof batch !== 'string' || !/^[a-f0-9]{32}$/.test(batch) ||
      !failure || Object.keys(failure).length !== 4) {
    throw Error('Invalid failure batch');
  }
  const {operation, provider, reason, status} = failure;
  if (!operations.has(operation) || !providers.has(provider) ||
      !new Set(['timeout', 'rate_limited', 'http', 'invalid', 'unavailable']).has(reason) ||
      !Number.isInteger(status) || status < 0 || status > 599) {
    throw Error('Invalid failure observation');
  }
  const ref = db.doc('client_health/' + digest([country, operation, provider, reason, status].join('|')));
  await db.runTransaction(async tx => {
    const previous = (await tx.get(ref)).data() || {};
    const batches = previous.batches || [];
    if (batches.includes(batch)) return;
    tx.set(ref, {
      country, operation, provider, reason, status,
      lastAttempt: now,
      count: (previous.count || 0) + 1,
      batches: [batch, ...batches].slice(0, 64),
    });
  });
  return {ok: true};
}
module.exports.reportFailure = reportFailure;

const summaryReasons = new Set(['', 'timeout', 'rate_limited', 'http', 'invalid', 'empty', 'blocked', 'unavailable']);
const summaryOperations = new Set([...operations, 'rss_feed', 'podcast_feed']);
const summaryProviders = new Set([...providers, 'publisher', 'podcast_publisher']);

async function reportSummary(db, summary, now) {
  const {country, day, batch, entries} = summary || {};
  const when = Date.parse(day + 'T00:00:00Z');
  const current = now.toMillis();
  if (!['CA','US','IN','GB','AU','NZ'].includes(country) ||
      !/^\d{4}-\d{2}-\d{2}$/.test(day) ||
      !Number.isFinite(when) || new Date(when).toISOString().slice(0, 10) !== day ||
      current - when > 29 * 86400000 || current - when < 86400000 ||
      typeof batch !== 'string' || !/^[a-f0-9]{32}-\d{1,4}$/.test(batch) ||
      !Array.isArray(entries) || entries.length < 1 || entries.length > 25) {
    throw Error('Invalid summary');
  }

  for (const row of entries) {
    if (!row || !summaryOperations.has(row.operation) || !summaryProviders.has(row.provider) ||
        !summaryReasons.has(row.reason) || !Number.isInteger(row.status) ||
        row.status < 0 || row.status > 599 || !Number.isInteger(row.count) ||
        row.count < 1 || row.count > 120000 ||
        (row.operation === 'rss_feed' && (typeof row.source !== 'string' || row.source.length > 2000))) {
      throw Error('Invalid summary observation');
    }
  }

  const receipt = db.doc('client_health_receipts/' + digest([country, day, batch]));
  const totals = db.doc('client_health_days/' + day + '-' + country);
  return db.runTransaction(async tx => {
    if ((await tx.get(receipt)).exists) return {ok:true};
    const before = (await tx.get(totals)).data() || {};
    const config = entries.some(row => row.operation === 'rss_feed')
      ? (await tx.get(db.doc('public_config/rss-' + country))).data()
      : null;
    const feeds = new Map((config?.sources || []).map(source => [source.url, source]));
    let lastSuccessUtc = before.lastSuccessUtc || 0;
    const counts = {...before.counts};
    const feedFailures = {...before.feedFailures};
    for (const row of entries) {
      const source = row.operation === 'rss_feed' ? feeds.get(row.source) : null;
      if (row.operation === 'rss_feed' && !source) continue;
      const key = [row.operation, row.provider, row.reason || 'ok', row.status].join('|');
      counts[key] = (counts[key] || 0) + row.count;
      if (source && !row.reason && Number.isSafeInteger(row.successUtc) &&
          row.successUtc >= when && row.successUtc < when + 86400000 &&
          (row.status === 304 || (row.status >= 200 && row.status < 300))) {
        lastSuccessUtc = Math.max(lastSuccessUtc, row.successUtc);
      }
      if (source && row.reason) {
        const id = digest(row.source);
        const past = feedFailures[id] || {publisher: source.publisher, url: source.url, reasons:{}};
        const reason = row.reason + '/' + row.status;
        past.reasons[reason] = (past.reasons[reason] || 0) + row.count;
        feedFailures[id] = past;
      }
    }
    tx.set(totals, {country, day, counts, feedFailures, ...(lastSuccessUtc ? {lastSuccessUtc} : {}), updatedAt: now});
    tx.set(receipt, {country, day, receivedAt: now});
    return {ok:true};
  });
}
module.exports.reportSummary = reportSummary;
