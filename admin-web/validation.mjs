export const regions = {
  AB: "Alberta", BC: "British Columbia", MB: "Manitoba", NB: "New Brunswick",
  NL: "Newfoundland and Labrador", NS: "Nova Scotia", ON: "Ontario",
  PE: "Prince Edward Island", QC: "Quebec", SK: "Saskatchewan",
  NT: "Northwest Territories", NU: "Nunavut", YT: "Yukon",
};

export const categories = ["Canada", "Politics", "Finance", "Business", "Tech", "Climate", "Sports", "Culture", "World"];

export function publicHttps(raw) {
  const url = new URL(raw);
  if (url.protocol !== "https:" || url.username || url.password || url.port ||
      !url.hostname.includes(".") || /^\d+(?:\.\d+){3}$/.test(url.hostname) ||
      /(?:^|\.)(?:local|localhost|internal|lan|test|invalid)$/.test(url.hostname) || raw.length > 1000) {
    throw new Error("Enter a public HTTPS URL.");
  }
  url.hash = "";
  return url.href;
}

export function requiredText(raw, maximum) {
  const value = String(raw ?? "").trim();
  if (value.length < 1 || value.length > maximum) throw new Error("Complete the required text fields.");
  return value;
}

export async function checkFeed(raw, uploadedFile, audioOnly = false, metrics = null) {
  const url = publicHttps(raw);
  const max = 2_000_000;
  let xml;
  if (uploadedFile?.size) {
    if (uploadedFile.size > max) throw new Error("The RSS document exceeds 2 MB.");
    xml = await uploadedFile.text();
  } else {
    let response;
    try {
      response = await fetch(url, {
        credentials: "omit", referrerPolicy: "no-referrer", redirect: "error",
        signal: AbortSignal.timeout(12_000),
      });
    } catch {
      throw new Error("The publisher blocked browser access, redirected the URL, or timed out. Check the final publisher URL and choose a downloaded RSS XML file to validate its contents.");
    }
    if(metrics) metrics.status=response.status;
    if (!response.ok) throw new Error("The publisher returned HTTP " + response.status + ".");
    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    xml = "";
    let bytes = 0;
    try {
      for (;;) {
        const chunk = await reader.read();
        if (chunk.done) break;
        bytes += chunk.value.byteLength;
        if (bytes > max) throw new Error("The RSS document exceeds 2 MB.");
        xml += decoder.decode(chunk.value, { stream: true });
      }
      xml += decoder.decode();
    } finally {
      await reader.cancel().catch(() => {});
    }
  }
  if (/<!DOCTYPE|<!ENTITY/i.test(xml)) throw new Error("RSS documents with external declarations are unsupported.");
  const document = new DOMParser().parseFromString(xml, "application/xml");
  if (document.querySelector("parsererror") || !["rss", "feed", "rdf"].includes(document.documentElement.localName.toLowerCase())) {
    throw new Error("The response is not a valid RSS or Atom document.");
  }
  const entries = [...document.getElementsByTagName("*")].filter((tag) => ["item", "entry"].includes(tag.localName)).slice(0, 150);
  if (audioOnly) {
    const enclosure = entries.flatMap((item) => [...item.children]).find((tag) =>
      (tag.localName === "enclosure" || (tag.localName === "link" && tag.getAttribute("rel") === "enclosure")) &&
      /^audio\//i.test(tag.getAttribute("type") || ""));
    if (!enclosure) throw new Error("The feed is valid but has no declared audio enclosure.");
    return { items: entries.length, url: publicHttps(new URL(enclosure.getAttribute("url") || enclosure.getAttribute("href"), url).href) };
  }
  const candidates = entries.flatMap((item) => [...item.getElementsByTagName("*")].flatMap((tag) => {
    if (["thumbnail", "content", "enclosure", "link"].includes(tag.localName)) {
      const value = tag.getAttribute("url") || tag.getAttribute("href");
      const type = tag.getAttribute("type") || "";
      if (value && (tag.prefix === "media" || /^image\//.test(type) || /\.(?:jpe?g|png|webp)(?:[?#]|$)/i.test(value))) return [value];
    }
    if (["description", "encoded", "summary"].includes(tag.localName)) {
      return [...tag.textContent.matchAll(/<img\b[^>]*?\bsrc=["']([^"']+)/gi)].map((match) => match[1]);
    }
    return [];
  }));
  if (!entries.length) throw new Error("No RSS or Atom entries were found.");
  if(metrics) metrics.received=entries.length;
  let usable = 0;
  for (const candidate of [...new Set(candidates)].slice(0, 8)) {
    try {
      await loadImage(publicHttps(new URL(candidate, url).href));
      usable++;
      if(metrics) metrics.accepted++;
    } catch {
      if(metrics) metrics.imageRejected++;
      // Some publishers serve a mix of usable and expired thumbnails.
    }
    if (usable >= 2) break;
  }
  if (!usable) throw new Error("None of the sampled entries had a loadable image in the feed itself.");
  return entries.length + " entries, " + usable + " sampled images loaded" + (uploadedFile?.size ? " (uploaded XML)" : "");
}

export function loadImage(url) {
  return new Promise((resolve, reject) => {
    const image = new Image();
    image.referrerPolicy = "no-referrer";
    const failure = () => reject(new Error("The image could not be loaded."));
    const timeout = setTimeout(failure, 6000);
    image.onerror = () => { clearTimeout(timeout); failure(); };
    image.onload = () => {
      clearTimeout(timeout);
      if (image.naturalWidth < 120 || image.naturalHeight < 60) failure();
      else resolve(image);
    };
    image.src = url;
  });
}
