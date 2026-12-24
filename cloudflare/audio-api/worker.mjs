const kinds = new Set(["radio", "podcast", "brief"]);
const adminOrigin = { "Access-Control-Allow-Origin": "https://admin.quickies.online" };
const publicCache = { ...adminOrigin, "Cache-Control": "public, max-age=300" };

export function searchKey(text) {
  return text.normalize("NFKD").replace(/\p{M}/gu, "").toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, " ").trim();
}

function badRequest() {
  return Response.json({ error: "Invalid search parameters" }, { status: 400 });
}

export function searchQuery(url) {
  const params = url.searchParams;
  const kind = params.get("kind");
  const text = params.get("q") ?? "";
  const language = (params.get("language") ?? "").toLowerCase();
  const category = searchKey(params.get("category") ?? "");
  const country = (params.get("country") ?? "").toUpperCase();
  const limit = Number(params.get("limit") ?? "10");
  if (!kinds.has(kind) || text.length > 100 || language.length > 24 ||
      category.length > 70 || !/^([A-Z]{2})?$/.test(country) ||
      !Number.isInteger(limit) || limit < 1 || limit > 30) return null;

  const prefix = searchKey(text);
  if (text.trim() && !prefix) return null;
  const encoded = params.get("cursor");
  let after;
  if (encoded) {
    try {
      if (encoded.length > 4096) return null;
      after = JSON.parse(encoded);
      if (!Array.isArray(after) || after.length !== 2 ||
          typeof after[0] !== "string" || after[0].length > 2000 ||
          !Number.isSafeInteger(after[1]) || after[1] < 1) return null;
    } catch {
      return null;
    }
  }
  const filters = ["kind = ?"];
  const values = [kind];
  for (const [column, value] of Object.entries({ language, category, country })) {
    if (!value) continue;
    filters.push(column + " = ?");
    values.push(value);
  }
  if (prefix) {
    // Append the next Unicode scalar to form an exclusive index range.
    const characters = [...prefix];
    const last = characters.pop().codePointAt(0);
    const upper = characters.join("") + String.fromCodePoint(last === 0xd7ff ? 0xe000 : last + 1);
    filters.push("title_key >= ?", "title_key < ?");
    values.push(prefix, upper);
  }
  if (after) {
    filters.push("(title_key, id) > (?, ?)");
    values.push(...after);
  }
  const sql = `SELECT id, title_key, payload FROM audio
    WHERE ${filters.join(" AND ")} AND json_extract(payload, '$.available') = 1
    ORDER BY title_key, id LIMIT ?`;
  const cacheUrl = new URL(url.origin + "/v1/search");
  for (const [name, value] of Object.entries({
    kind, q: prefix, language, category, country, limit, cursor: after && JSON.stringify(after),
  })) {
    if (value) cacheUrl.searchParams.set(name, value);
  }
  return { sql, values: [...values, limit + 1], limit, cacheUrl };
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (request.method !== "GET") {
      return new Response(null, { status: 405, headers: { Allow: "GET" } });
    }
    if (url.pathname === "/health") {
      let ready;
      try {
        ready = await env.DB.prepare("SELECT value FROM migration WHERE key = 'ready'").first("value");
      } catch {
        return Response.json({status:"unavailable"}, {status:503, headers:adminOrigin});
      }
      if (!ready) return Response.json({ status: "importing" }, { status: 503, headers: adminOrigin });
      return Response.json({ status: "ok", records: Number(ready) }, { headers: publicCache });
    }
    if (url.pathname !== "/v1/search") return new Response(null, { status: 404 });
    if (url.search.length > 7500) return badRequest();
    const query = searchQuery(url);
    if (!query) return badRequest();
    try {
      const key = request.headers.get("CF-Connecting-IP") ?? "anonymous";
      if (!(await env.SEARCH_LIMIT.limit({ key })).success) {
        return Response.json({ error: "Rate limit exceeded" }, {
          status: 429, headers: { "Retry-After": "60" },
        });
      }
      const cacheRequest = new Request(query.cacheUrl);
      const cached = await caches.default.match(cacheRequest);
      if (cached) return cached;
      const ready = await env.DB.prepare("SELECT value FROM migration WHERE key = 'ready'").first("value");
      if (!ready) return Response.json({ error: "Catalogue unavailable" }, { status: 503 });
      const { results } = await env.DB.prepare(query.sql).bind(...query.values).all();
      const page = results.slice(0, query.limit);
      const last = page.at(-1);
      const response = Response.json({
        complete: true,
        items: page.map(({ payload }) => JSON.parse(payload).item),
        nextCursor: results.length > query.limit
          ? JSON.stringify([last.title_key, last.id])
          : null,
      }, { headers: publicCache });
      ctx.waitUntil(caches.default.put(cacheRequest, response.clone()));
      return response;
    } catch {
      // Clients switch to their existing directory providers on a D1 quota
      // error, a transient API outage or a missing binding.
      return Response.json({ error: "Catalogue temporarily unavailable" }, {
        status: 503, headers: { "Retry-After": "300" },
      });
    }
  },
};
