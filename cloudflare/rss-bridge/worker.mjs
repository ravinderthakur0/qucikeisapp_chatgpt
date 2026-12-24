import {createRemoteJWKSet, importPKCS8, jwtVerify, SignJWT} from 'jose';
import rssHealth from '../../functions/rss-health.js';
import {firestore} from './firestore.mjs';

const database = 'ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a';
const countries = ['CA', 'US', 'IN', 'GB', 'AU', 'NZ'];
const issuer = 'https://firebaseappcheck.googleapis.com/';
const googleTokenUrl = 'https://oauth2.googleapis.com/token';
const keys = createRemoteJWKSet(new URL(issuer + 'v1/jwks'), {timeoutDuration: 4000});
let cachedToken;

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
    return allowed.includes(payload.sub);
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

export async function publishRevisions(db, send) {
  const results = await Promise.allSettled(countries.map(async country => {
    const cursor = 'rss_revision_delivery/' + country;
    const [source, previous] = await Promise.all([
      db.read('public_config/rss-' + country, ['revision']),
      db.read(cursor, ['revision']),
    ]);
    const revision = source.data()?.revision;
    if (!Number.isSafeInteger(revision) || revision <= (previous.data()?.revision || 0)) {
      return;
    }
    await send({
      topic: 'rss-' + country,
      data: {kind: 'rss_revision', country, revision: String(revision)},
      android: {priority: 'NORMAL', collapse_key: 'rss-' + country},
      apns: {
        headers: {'apns-push-type': 'background', 'apns-priority': '5', 'apns-collapse-id': 'rss-' + country},
        payload: {aps: {'content-available': 1}},
      },
    });
    await db.save(cursor, {revision}, previous);
  }));
  if (results.some(result => result.status === 'rejected')) {
    throw new Error('One or more country revision deliveries failed');
  }
}

export default {
  async fetch(request, env) {
    if (new URL(request.url).pathname !== '/reportRssHealth' || request.method !== 'POST') {
      return new Response(null, {status: 404});
    }
    const length = Number(request.headers.get('Content-Length'));
    if (!Number.isInteger(length) || length < 1 || length > 64000) {
      return Response.json({error: 'Invalid report size'}, {status: 413});
    }
    if (!await verifyApp(request, env)) return Response.json({error: 'App attestation required'}, {status: 401});
    let summary;
    try {
      const body = await request.text();
      if (body.length > 64000) return Response.json({error: 'Invalid report size'}, {status: 413});
      const data = JSON.parse(body).data;
      if (data?.diagnostic === true) return Response.json({result:{diagnostic:true}});
      summary = data?.summary;
    } catch {
      return Response.json({error: 'Invalid JSON'}, {status: 400});
    }
    try {
      const now = new Date();
      now.toMillis = () => now.getTime();
      const result = await rssHealth.reportSummary(
        firestore(database, await googleToken(env)), summary, now,
      );
      return Response.json({result});
    } catch (error) {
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
