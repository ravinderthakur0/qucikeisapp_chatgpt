// No remote fetches, publisher HTML, or redirects are required to preview a link.
const params = new URLSearchParams(location.search);
const status = document.querySelector("#status");
const supplied = params.get("url") || "";
const expected = location.pathname.match(/^\/article\/([A-Za-z0-9_-]{43})\/?$/)?.[1];

try {
  if (!expected || supplied.length > 1600) throw new Error("Invalid article");
  const url = new URL(supplied);
  if (!["https:", "http:"].includes(url.protocol) || url.username || url.password || url.port ||
      !/\.[a-z]{2,}$/i.test(url.hostname) || /\.(local|internal|localhost)$/i.test(url.hostname)) {
    throw new Error("Invalid publisher");
  }
  const bytes = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(supplied)));
  const identity = btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
  if (identity !== expected) throw new Error("Article mismatch");
  document.querySelector("#headline").textContent = (params.get("title") || url.hostname).slice(0, 180);
  document.querySelector("#publisher").textContent = (params.get("publisher") || url.hostname).slice(0, 95);
  const anchor = document.querySelector("#original");
  anchor.href = url.href;
  anchor.hidden = false;
  status.textContent = "Quickies store links will appear here when the app is publicly available.";
} catch {
  status.textContent = "This Quickies article link is incomplete or invalid.";
}
