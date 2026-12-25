import {createRemoteJWKSet, importPKCS8, jwtVerify, SignJWT} from 'jose';
import rssHealth from '../../functions/rss-health.js';
import {firestore} from './firestore.mjs';

const database = 'ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a';
const countries = ['CA', 'US', 'IN', 'GB', 'AU', 'NZ'];
const issuer = 'https://firebaseappcheck.googleapis.com/';
const googleTokenUrl = 'https://oauth2.googleapis.com/token';
const keys = createRemoteJWKSet(new URL(issuer + 'v1/jwks'), {timeoutDuration: 4000});
const project = 'quickiesnewsapp';
const authKeys = createRemoteJWKSet(new URL(
  'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com'
), {timeoutDuration: 4000});
let cachedToken;

export async function verifyReader(request, resolver = authKeys) {
  const bearer = request.headers.get('Authorization')?.match(/^Bearer ([^ ]{1,8192})$/);
  if (!bearer) return null;
  try {
    const {payload} = await jwtVerify(bearer[1], resolver, {
      algorithms: ['RS256'], issuer: 'https://securetoken.google.com/' + project,
      audience: project, requiredClaims: ['sub', 'exp', 'iat', 'auth_time'],
    });
    const now = Math.floor(Date.now() / 1000);
    if (typeof payload.sub !== 'string' || !payload.sub || payload.sub.length > 128 ||
        !Number.isInteger(payload.auth_time) || payload.auth_time > now ||
        !Number.isInteger(payload.iat) || payload.iat > now ||
        payload.firebase?.sign_in_provider !== 'anonymous') return null;
    return {uid:payload.sub,token:payload};
  } catch {
    return null;
  }
}

async function verifyApp(request, env) {
  const token = request.headers.get('X-Firebase-AppCheck');
  const project = env.FIREBASE_PROJECT_NUMBER;
  const allowed = (env.FIREBASE_APP_IDS || '').split(',').map(id => id.trim()).filter(Boolean);
  if (!token || !/^\d+$/.test(project) || !allowed.length) return false;
  try {
    const {payload} = await jwtVerify(token, keys, {
      algorithms: ['RS256'],
      issuer: issuer + project,
      audience: 'projects/' + project,
      requiredClaims: ['sub', 'exp'],
    });
    return allowed.includes(payload.sub) ? payload.sub : false;
  } catch {
    return false;
  }
}

async function googleToken(env) {
  if (cachedToken?.expires > Date.now()) return cachedToken.value;
  const account = JSON.parse(env.FIREBASE_RELAY_SERVICE_ACCOUNT);
  if (account.project_id !== 'quickiesnewsapp') throw new Error('Wrong Firebase project');
  const key = await importPKCS8(account.private_key, 'RS256');
  const assertion = await new SignJWT({
    scope: 'https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/firebase.messaging',
  }).setProtectedHeader({alg: 'RS256'}).setIssuer(account.client_email)
    .setAudience(googleTokenUrl).setIssuedAt().setExpirationTime('50m').sign(key);
  const response = await fetch(googleTokenUrl, {
    method: 'POST',
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion,
    }),
    signal: AbortSignal.timeout(7000),
  });
  if (!response.ok) throw new Error('Service-account token exchange failed');
  const result = await response.json();
  if (typeof result.access_token !== 'string' || !Number.isFinite(result.expires_in)) {
    throw new Error('Invalid service-account response');
  }
  cachedToken = {value: result.access_token, expires: Date.now() + (result.expires_in - 60) * 1000};
  return cachedToken.value;
}

function cataloguePatch(previous, rows) {
  const before = previous?.sources;
  if (!Array.isArray(before) || !Array.isArray(rows)) return {};
  const equal = (a, b) => JSON.stringify(a) === JSON.stringify(b);
  let start = 0;
  const limit = Math.min(before.length, rows.length);
  while (start < limit && equal(before[start], rows[start])) start++;
  let suffix = 0;
  while (suffix < limit - start && equal(before.at(-1 - suffix), rows.at(-1 - suffix))) suffix++;
  const patch = JSON.stringify({
    base: previous.revision, start, remove: before.length - start - suffix,
    rows: rows.slice(start, rows.length - suffix),
  });
  return new TextEncoder().encode(JSON.stringify(patch)).length <= 1500 ? {patch} : {};
}

export async function publishRevisions(db, send) {
  const results = await Promise.allSettled(countries.map(async country => {
    const cursor = 'rss_revision_delivery/' + country;
    const [source, previous] = await Promise.all([
      db.read('public_config/rss-' + country, ['revision']),
      db.read(cursor, ['revision', 'initialized']),
    ]);
    const revision = source.data()?.revision;
    if (!Number.isSafeInteger(revision) || revision < (previous.data()?.revision || 0)) return;
    if (revision === previous.data()?.revision && previous.data()?.initialized) return;
    const [current, base] = await Promise.all([
      db.read('public_config/rss-' + country),
      db.read(cursor),
    ]);
    if (current.data()?.revision !== revision || base.data()?.revision !== previous.data()?.revision) return;
    const sources = current.data()?.sources;
    const checkpoint = {revision, initialized: true};
    if (Array.isArray(sources)) checkpoint.sources = sources;
    if (revision === base.data()?.revision) {
      await db.save(cursor, checkpoint, base);
      return;
    }
    await send({
      topic: 'rss-' + country,
      data: {kind: 'rss_revision', country, revision: String(revision), ...cataloguePatch(base.data(), sources)},
      android: {priority: 'NORMAL', collapse_key: 'rss-' + country},
      apns: {
        headers: {'apns-push-type': 'background', 'apns-priority': '5', 'apns-collapse-id': 'rss-' + country},
        payload: {aps: {'content-available': 1}},
      },
    });
    await db.save(cursor, checkpoint, base);
  }));
  if (results.some(result => result.status === 'rejected')) {
    throw new Error('One or more country revision deliveries failed');
  }
}

const adminOrigin = 'https://admin.quickies.online';
const publicChecks = new Map([
  ['D1', '/health'],
  ['Radio', '/v1/search?kind=radio&limit=1'],
  ['Podcasts', '/v1/search?kind=podcast&limit=1'],
  ['Weather', '/v1/weather?lat=-33.87&lon=151.21'],
]);

export async function adminStatus(request, fetchStatus) {
  if (request.method !== 'GET' || request.headers.get('Origin') !== adminOrigin) {
    return new Response(null, {status: 403});
  }
  const kind = new URL(request.url).searchParams.get('service');
  const path = publicChecks.get(kind);
  const headers = {'Access-Control-Allow-Origin': adminOrigin, 'Vary': 'Origin',
    'Cache-Control': 'private, max-age=30'};
  if (!path) return Response.json({status:'Unknown service'}, {status:400, headers});
  let status;
  try {
    const response = await fetchStatus('https://terminal.quickies.online' + path, {
      redirect: 'manual',
      signal: AbortSignal.timeout(4500),
    }, kind);
    if (!response.ok && (kind !== 'D1' || response.status !== 503)) {
      status = 'HTTP ' + response.status;
    } else {
      const body = await response.json();
      if (kind === 'D1') {
        status = response.ok && body.status === 'ok' && Number.isSafeInteger(body.records) && body.records > 0
          ? body.records + ' records'
          : body.status === 'importing' ? 'Import in progress' : 'Unavailable';
      } else if (body.complete === false) {
        status = 'Partial catalogue';
      } else {
        const items = kind === 'Weather' ? body.properties?.timeseries : body.items;
        status = Array.isArray(items) && items.length ? 'Connected' : 'Empty response';
      }
    }
  } catch {
    status = 'Unavailable';
  }
  return Response.json({status}, {headers});
}

// Check only URLs already saved in the selected country catalogue.
async function checkSavedFeed(request) {
  if (request.method !== 'POST' || request.headers.get('Origin') !== adminOrigin) {
    return new Response(null, {status: 403});
  }
  const headers = {'Access-Control-Allow-Origin': adminOrigin, 'Cache-Control': 'no-store'};
  const reply = (value, status = 200) => Response.json(value, {status, headers});
  try {
    const input = request.body?.getReader();
    if (!input) return reply({error:'Missing request body.'}, 400);
    const inputDecoder = new TextDecoder();
    let body = '', bytesRead = 0;
    try {
      for (;;) {
        const {done, value} = await input.read();
        if (done) break;
        bytesRead += value.byteLength;
        if (bytesRead > 8192) return reply({error:'Request exceeded the size limit.'}, 400);
        body += inputDecoder.decode(value, {stream:true});
      }
    } finally {
      await input.cancel().catch(() => {});
    }
    const {country, url, token} = JSON.parse(body + inputDecoder.decode());
    if (!countries.includes(country) || typeof token !== 'string' || token.length > 6500 ||
        typeof url !== 'string' || url.length > 1000) return reply({error:'Invalid feed selection.'}, 400);
    const db = firestore(database, token);
    // Firestore rules authorize this read even when the probe document is absent.
    await db.read('admin_access/portal');
    const catalogue = await db.read('public_config/rss-' + country, ['sources']);
    if (!catalogue.data()?.sources?.some(row => row.url === url)) {
      return reply({error:'Feed is no longer in this catalogue.'}, 404);
    }
    const original = new URL(url);
    if (original.protocol !== 'https:' || original.username || original.password || original.port ||
        !/^(?:[a-z0-9-]+\.)+[a-z]{2,}$/i.test(original.hostname) ||
        /\.(?:localhost|local|internal|lan|test|invalid)$/i.test(original.hostname)) {
      return reply({error:'Use a public HTTPS feed URL.'}, 400);
    }
    const signal = AbortSignal.timeout(7000);
    let target = original;
    let response;
    for (let hop = 0; hop < 3; hop++) {
      response = await fetch(target, {redirect:'manual', signal,
        headers:{Accept:'application/rss+xml, application/atom+xml, application/xml, text/xml'}});
      if (response.status < 300 || response.status >= 400) break;
      const location = response.headers.get('Location');
      if (!location) break;
      const next = new URL(location, target);
      if (next.origin !== original.origin || next.username || next.password) break;
      await response.body?.cancel();
      target = next;
    }
    if (!response.ok) return reply({error: 'Publisher returned HTTP ' + response.status + '.'});
    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    let xml = '', bytes = 0;
    try {
      for (;;) {
        const {done, value} = await reader.read();
        if (done) break;
        bytes += value.byteLength;
        if (bytes > 2_000_000) return reply({error:'Feed exceeded the 2 MB test limit.'});
        xml += decoder.decode(value, {stream:true});
      }
    } finally {
      await reader.cancel().catch(() => {});
    }
    return reply({xml:xml + decoder.decode()});
  } catch {
    return reply({unavailable:true, error:'Server could not reach the feed or verify admin access.'});
  }
}

export default {
  async fetch(request, env) {
    const path = new URL(request.url).pathname;
    if (path === '/checkSavedFeed') return checkSavedFeed(request);
    if (path === '/adminStatus') {
      return adminStatus(request, (url, options, kind) => {
        const backend = kind === 'Weather' ? env.WEATHER_STATUS : env.AUDIO_STATUS;
        return backend.fetch(new Request(url, options));
      });
    }
    if (path !== '/reportRssHealth' || request.method !== 'POST') {
      return new Response(null, {status: 404});
    }
    const length = Number(request.headers.get('Content-Length'));
    if (!Number.isInteger(length) || length < 1 || length > 64000) {
      return Response.json({error: 'Invalid report size'}, {status: 413});
    }
    const appId = await verifyApp(request, env);
    if (!appId) return Response.json({error: 'App attestation required'}, {status: 401});
    let data;
    try {
      const body = await request.text();
      if (body.length > 64000) return Response.json({error: 'Invalid report size'}, {status: 413});
      data = JSON.parse(body).data;
      if (data?.diagnostic === true) return Response.json({result:{diagnostic:true}});
      if (!data?.summary && !data?.manual) return Response.json({error:'Missing report'}, {status:400});
    } catch {
      return Response.json({error: 'Invalid JSON'}, {status: 400});
    }
    try {
      const now = new Date();
      now.toMillis = () => now.getTime();
      const auth = data.manual ? await verifyReader(request) : null;
      if (data.manual && !auth) return Response.json({error:'Identity required'}, {status:401});
      const db = firestore(database, await googleToken(env));
      const result = data.manual
        ? await rssHealth.reportManual(db, {data,auth,app:{appId}}, now)
        : await rssHealth.reportSummary(db, data.summary, now);
      return Response.json({result});
    } catch (error) {
      if (error.message.endsWith(' limit')) return Response.json({error:'Report limit'}, {status:429});
      if (error.message.startsWith('Invalid ')) {
        return Response.json({error: 'Invalid summary'}, {status: 400});
      }
      return Response.json({error: 'Reporting temporarily unavailable'}, {status: 503});
    }
  },

  async scheduled(_event, env) {
    const token = await googleToken(env);
    await publishRevisions(firestore(database, token), async message => {
      const response = await fetch('https://fcm.googleapis.com/v1/projects/quickiesnewsapp/messages:send', {
        method: 'POST',
        headers: {Authorization: 'Bearer ' + token, 'Content-Type': 'application/json'},
        body: JSON.stringify({message}),
        signal: AbortSignal.timeout(7000),
      });
      if (!response.ok) throw new Error('FCM send failed');
    });
  },
};
