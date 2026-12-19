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
