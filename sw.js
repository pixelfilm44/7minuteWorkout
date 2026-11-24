// Offline support for the installed app.
// Bump VERSION whenever index.html (or anything in SHELL) changes.
const VERSION = "v1";
const SHELL_CACHE = `7mw-shell-${VERSION}`;
const LIB_CACHE = "7mw-libs"; // versioned CDN files (kokoro-js and its deps) never change
const SHELL = [
  "./",
  "./index.html",
  "./manifest.webmanifest",
  "./icons/icon-192.png",
  "./icons/icon-512.png",
  "./icons/apple-touch-icon.png",
  "./icons/favicon-32.png",
];

self.addEventListener("install", (e) => {
  e.waitUntil(caches.open(SHELL_CACHE).then((c) => c.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener("activate", (e) => {
  e.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k.startsWith("7mw-shell-") && k !== SHELL_CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener("fetch", (e) => {
  const req = e.request;
  if (req.method !== "GET") return;
  const url = new URL(req.url);

  // App files: try the network so updates show up, fall back to the cache offline.
  if (url.origin === self.location.origin) {
    e.respondWith(
      fetch(req)
        .then((res) => {
          if (res.ok) { const copy = res.clone(); caches.open(SHELL_CACHE).then((c) => c.put(req, copy)); }
          return res;
        })
        .catch(() => caches.match(req, { ignoreSearch: true }).then((r) => r || caches.match("./index.html")))
    );
    return;
  }

  // Voice library from the CDN: cache first. (The voice model itself is cached
  // by the library in its own cache, so it is not duplicated here.)
  if (url.hostname === "cdn.jsdelivr.net") {
    e.respondWith(
      caches.open(LIB_CACHE).then((c) =>
        c.match(req).then((hit) =>
          hit || fetch(req).then((res) => { if (res.ok) c.put(req, res.clone()); return res; })
        )
      )
    );
  }
});
