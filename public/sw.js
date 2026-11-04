/*
 * Service worker: makes the app open and navigate with no signal.
 *
 * All app pages are static shells that render from IndexedDB, so they can be served
 * from cache. Data never passes through here (Supabase is cross-origin, not intercepted).
 *
 *  - App pages:        stale-while-revalidate, cached by pathname (query ignored)
 *  - /_next/static/*:  cache-first (file names are content hashes, so they never change)
 *  - RSC requests:     network only; on failure Next falls back to a full page load,
 *                      which is then served from cache
 *  - /login, /auth/*:  network only
 */
const SHELL = "shell-v1";
const ASSETS = "assets-v1";
const PAGES = ["/", "/plan", "/stats", "/log", "/day", "/exercise", "/settings"];
const STATIC = ["/manifest.webmanifest", "/icons/icon-192.png", "/icons/icon-512.png", "/icons/apple-touch-icon.png", "/icon.png"];

const isPageResponse = (res, path) =>
  res.ok && !res.redirected && res.type === "basic" && new URL(res.url).pathname === path;

/** Find every hashed asset a page needs (scripts, CSS, and the fonts inside the CSS). */
async function cacheAssetsOf(html, assets) {
  const urls = new Set([...html.matchAll(/\/_next\/static\/[^"'\s)\\<>]+/g)].map((m) => m[0]));
  await Promise.all([...urls].map(async (u) => {
    if (await assets.match(u)) return;
    const res = await fetch(u).catch(() => null);
    if (!res?.ok) return;
    if (u.endsWith(".css")) {
      const css = await res.clone().text();
      for (const m of css.matchAll(/\/_next\/static\/media\/[^"')\s]+/g)) {
        await assets.add(m[0]).catch(() => {});
      }
    }
    await assets.put(u, res);
  }));
}

async function precache() {
  const [shell, assets] = await Promise.all([caches.open(SHELL), caches.open(ASSETS)]);
  await Promise.all(PAGES.map(async (path) => {
    const res = await fetch(path, { cache: "no-store" }).catch(() => null);
    if (!res || !isPageResponse(res, path)) return; // e.g. redirected to /login
    await cacheAssetsOf(await res.clone().text(), assets);
    await shell.put(path, res);
  }));
  await Promise.all(STATIC.map((u) => shell.add(u).catch(() => {})));
}

self.addEventListener("install", (event) => {
  event.waitUntil(precache().then(() => self.skipWaiting()));
});

self.addEventListener("activate", (event) => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      if (key !== SHELL && key !== ASSETS) await caches.delete(key);
    }
    await self.clients.claim();
  })());
});

// The page asks for a refresh after each deploy is detected or on demand.
self.addEventListener("message", (event) => {
  if (event.data === "precache") event.waitUntil(precache());
});

async function page(event, path) {
  const shell = await caches.open(SHELL);
  const cached = await shell.match(path);
  const network = fetch(event.request).then(async (res) => {
    if (isPageResponse(res, path)) {
      const assets = await caches.open(ASSETS);
      await cacheAssetsOf(await res.clone().text(), assets);
      await shell.put(path, res.clone());
    }
    return res;
  });
  if (cached) {
    event.waitUntil(network.catch(() => {}));
    return cached;
  }
  return network.catch(async () => (await shell.match("/")) ?? Response.error());
}

async function asset(request) {
  const assets = await caches.open(ASSETS);
  const hit = await assets.match(request);
  if (hit) return hit;
  const res = await fetch(request);
  if (res.ok) await assets.put(request, res.clone());
  return res;
}

self.addEventListener("fetch", (event) => {
  const req = event.request;
  const url = new URL(req.url);
  if (req.method !== "GET" || url.origin !== self.location.origin) return;
  if (url.pathname.startsWith("/login") || url.pathname.startsWith("/auth")) return;

  if (url.pathname.startsWith("/_next/static/")) {
    event.respondWith(asset(req));
    return;
  }
  if (req.headers.get("RSC") === "1" || url.searchParams.has("_rsc")) {
    event.respondWith(fetch(req).catch(() => Response.error()));
    return;
  }
  if (req.mode === "navigate" && PAGES.includes(url.pathname)) {
    event.respondWith(page(event, url.pathname));
    return;
  }
  if (STATIC.includes(url.pathname)) {
    event.respondWith(caches.match(url.pathname).then((hit) => hit ?? fetch(req)));
  }
});
