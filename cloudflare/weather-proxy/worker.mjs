// One coordination object for the provider's application-wide upstream limit.
const seconds = 1000;
const hours = 3600 * seconds;
const limitBytes = 600 * 1024;
const upstream = 'https://api.met.no/weatherapi/locationforecast/2.0/compact';
const license = 'https://creativecommons.org/licenses/by/4.0/';
const busy = (wait = 1) => Response.json({error: 'Weather temporarily unavailable'}, {
  status: 503,
  headers: {'Retry-After': String(wait), 'Cache-Control': 'no-store'},
});

export function point(url) {
  const values = ['lat', 'lon'].map(name => url.searchParams.get(name));
  if (values.some(value => !value || !/^-?\d{1,3}(?:\.\d{1,8})?$/.test(value))) return null;
  const [lat, lon] = values.map(Number);
  if (Math.abs(lat) > 90 || Math.abs(lon) > 180) return null;
  return values.map(value => {
    const [whole, fraction = ''] = value.split('.');
    const truncated = fraction.slice(0, 4).padEnd(4, '0');
    return String(Number(whole) || (whole.startsWith('-') && Number(truncated) ? '-0' : '0')) + '.' + truncated;
  });
}

export function expires(headers, now, previous = now + hours) {
  const date = Date.parse(headers.get('Expires') || '');
  const maxAge = /(?:^|,)\s*max-age=(\d+)/i.exec(headers.get('Cache-Control') || '');
  const age = Number(headers.get('Age')) || 0;
  const candidates = [
    Number.isFinite(date) ? date : now,
    maxAge ? now + Math.max(0, Number(maxAge[1]) - age) * seconds : now,
  ];
  return Math.max(now + 60 * seconds, date || maxAge ? Math.max(...candidates) : Math.max(previous, now + hours));
}

function retryAfter(response, now) {
  const header = response.headers.get('Retry-After');
  const parsed = header && /^\d+$/.test(header) ? now + Number(header) * seconds : Date.parse(header || '');
  return Math.max(now + 60 * seconds, Number.isFinite(parsed) ? parsed : 0);
}

async function compact(response) {
  const reader = response.body.getReader();
  const decoder = new TextDecoder();
  let bytes = 0;
  let raw = '';
  try {
    while (true) {
      const {done, value} = await reader.read();
      if (done) break;
      bytes += value.byteLength;
      if (bytes > limitBytes) throw new Error('Oversized forecast');
      raw += decoder.decode(value, {stream: true});
    }
  } finally {
    await reader.cancel();
  }
  const series = JSON.parse(raw + decoder.decode()).properties?.timeseries;
  if (!Array.isArray(series) || series.length === 0) throw new Error('No forecast');
  return JSON.stringify({
    attribution: 'MET Norway',
    license,
    properties: {timeseries: series.slice(0, 192).map((row, index) => {
      if (index < 30) return row;
      const data = row.data || {};
      return {time: row.time, data: {
        instant: {details: {air_temperature: data.instant?.details?.air_temperature}},
        next_6_hours: {summary: data.next_1_hours?.summary || data.next_6_hours?.summary},
      }};
    })},
  });
}

export class WeatherCache {
  constructor(state, env) {
    this.env = env;
    this.sql = state.storage.sql;
    this.sql.exec('CREATE TABLE IF NOT EXISTS forecast (point TEXT PRIMARY KEY, body TEXT, modified TEXT, expires INTEGER)');
    this.sql.exec('CREATE TABLE IF NOT EXISTS gate (id INTEGER PRIMARY KEY, until INTEGER)');
    this.running = new Map();
  }

  response(row, now) {
    const ttl = Math.max(0, Math.floor((row.expires - now) / seconds));
    return new Response(row.body, {headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': ttl ? `public, max-age=${ttl}` : 'no-store',
      Expires: new Date(Math.max(row.expires, now)).toUTCString(),
      ...(row.modified ? {'Last-Modified': row.modified} : {}),
    }});
  }

  async fetch(request) {
    const coord = point(new URL(request.url));
    if (!coord) return Response.json({error: 'Invalid coordinates'}, {status: 400});
    const key = coord.join(',');
    const now = Date.now();
    const cached = this.sql.exec('SELECT * FROM forecast WHERE point = ?', key).toArray()[0];
    if (cached?.expires > now) return this.response(cached, now);
    let running = this.running.get(key);
    if (!running) {
      const until = this.sql.exec('SELECT until FROM gate WHERE id = 1').toArray()[0]?.until || 0;
      if (until > now || this.running.size >= 8) {
        return cached?.expires > now - 6 * hours
          ? this.response(cached, now) : busy(Math.max(1, Math.ceil((until - now) / seconds)));
      }
      if (!cached && this.sql.exec('SELECT count(*) AS count FROM forecast').one().count >= 2048) {
        this.sql.exec('DELETE FROM forecast WHERE expires < ?', now - 6 * hours);
        if (this.sql.exec('SELECT count(*) AS count FROM forecast').one().count >= 2048) return busy(60);
      }
      // Serialized by the object's synchronous SQL boundary. At most 10 starts
      // per second, including cache misses on different edge locations.
      this.sql.exec('INSERT OR REPLACE INTO gate VALUES (1, ?)', now + 110);
      running = this.refresh(coord, key, cached, now).finally(() => this.running.delete(key));
      this.running.set(key, running);
    }
    const result = await running;
    return result ? this.response(result, Date.now()) : busy(60);
  }

  async refresh([lat, lon], key, cached, now) {
    try {
      const contact = this.env.MET_CONTACT;
      if (!contact) return null;
      const response = await fetch(upstream + '?' + new URLSearchParams({lat, lon}), {
        headers: {
          'User-Agent': `QuickiesWeather/1.0 (${contact})`,
          Accept: 'application/json',
          ...(cached?.modified ? {'If-Modified-Since': cached.modified} : {}),
        },
        signal: AbortSignal.timeout(6500),
      });
      if (response.status === 429 || response.status === 503) {
        this.sql.exec('UPDATE gate SET until = max(until, ?) WHERE id = 1', retryAfter(response, Date.now()));
      }
      if (!response.ok && response.status !== 304) throw new Error('Forecast unavailable');
      if (response.status === 304 && !cached) return null;
      const body = response.status === 304 ? cached.body : await compact(response);
      const modified = response.headers.get('Last-Modified') || cached?.modified || '';
      const validUntil = expires(response.headers, Date.now(), cached?.expires);
      this.sql.exec('INSERT OR REPLACE INTO forecast VALUES (?, ?, ?, ?)', key, body, modified, validUntil);
      return {body, modified, expires: validUntil};
    } catch {
      return cached?.expires > now - 6 * hours ? cached : null;
    }
  }
}

export function clientForecast(reply, now = Date.now()) {
  const headers = new Headers(reply.headers);
  const age = Math.floor((Date.parse(headers.get('Expires') || '') - now) / seconds);
  headers.set('Cache-Control', reply.ok && age > 0 ? `private, max-age=${age}` : 'private, no-store');
  headers.delete('Age');
  headers.set('Access-Control-Allow-Origin', 'https://admin.quickies.online');
  return new Response(reply.body, {status: reply.status, headers});
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname !== '/v1/weather') return new Response(null, {status: 404});
    if (request.method !== 'GET') return new Response(null, {status: 405, headers: {Allow: 'GET'}});
    const coord = point(url);
    if (!coord) return Response.json({error: 'Invalid coordinates'}, {status: 400});
    // Both the durable cache and edge cache share the canonical coordinate key.
    url.search = new URLSearchParams({lat: coord[0], lon: coord[1]}).toString();
    const cacheUrl = new URL(url);
    cacheUrl.searchParams.set('_edge', '2');
    const key = new Request(cacheUrl);
    const edge = caches.default;
    const existing = await edge.match(key);
    if (existing && Date.parse(existing.headers.get('Expires')) > Date.now()) return clientForecast(existing);
    const reply = await env.WEATHER.getByName('met-norway').fetch(new Request(url));
    if (reply.ok && reply.headers.get('Cache-Control') !== 'no-store') {
      await edge.put(key, reply.clone()).catch(() => {});
    }
    return clientForecast(reply);
  },
};
