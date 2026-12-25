export function sameRows(previous, next) {
  return Array.isArray(previous) && previous.length === next.length && previous.every((row,i) =>
    Object.keys(row).length === Object.keys(next[i]).length &&
    Object.keys(row).every(key => row[key] === next[i][key]));
}

async function read(url) {
  const response = await fetch(url, {cache:'no-store', signal:AbortSignal.timeout(6500)});
  if (!response.ok) return {problem:'HTTP ' + response.status};
  return response.json();
}

export async function catalogueRevision(project, database, code) {
  const doc = await read('https://firestore.googleapis.com/v1/projects/' + project +
    '/databases/' + database + '/documents/public_config/rss-' + code + '?mask.fieldPaths=revision');
  const revision = Number(doc.fields?.revision?.integerValue);
  return doc.problem || (Number.isSafeInteger(revision) && revision > 0 ? String(revision) : 'Missing');
}

export async function workerStatus(kind) {
  const endpoint = new URL('https://quickies-rss-bridge.quickies-project-weather.workers.dev/adminStatus');
  endpoint.searchParams.set('service', kind);
  const result = await read(endpoint);
  return result.problem || result.status || 'Unavailable';
}

export function healthOverview(days) {
  const services = Object.fromEntries(['RSS','Radio','Podcasts and briefs'].map(name => [name,{failed:0,total:0}]));
  let upload = 0, sync = 0;
  for (const day of days) {
    upload = Math.max(upload, day.updatedAt?.toMillis?.() || 0);
    sync = Math.max(sync, day.lastSuccessUtc || 0);
    for (const [key, count] of Object.entries(day.counts || {})) {
      const [op, provider, reason] = key.split('|');
      const row = services[op.startsWith('rss_') ? 'RSS' :
        op.startsWith('radio_') || provider === 'radio_stream' ? 'Radio' : 'Podcasts and briefs'];
      row.total += count;
      if (reason !== 'ok') row.failed += count;
    }
  }
  return {services, upload, sync};
}
