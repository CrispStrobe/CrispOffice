'use strict';

// CrispOffice offline service worker.
//
// Flutter no longer generates a caching service worker itself (the generated
// `flutter_service_worker.js` only unregisters older workers), so this file
// replaces it after the build. The page passes its build version as `?v=`,
// which versions the cache without a second build-time substitution.
const version = new URL(self.location.href).searchParams.get('v') || 'dev';
const CACHE = `crispoffice-${version}`;
const SCOPE = new URL(self.registration.scope);
const CORE = [
  './',
  'index.html',
  'manifest.json',
  'version.json',
  'favicon.png',
  'icons/Icon-192.png',
  'icons/Icon-512.png',
  'icons/Icon-maskable-192.png',
  'icons/Icon-maskable-512.png',
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    (async () => {
      const cache = await caches.open(CACHE);
      // The bootstrap script is inline. Keep the previous worker active if
      // its replacement cannot even serve the shell offline.
      async function preload(path) {
        const request = new Request(new URL(path, SCOPE), { cache: 'reload' });
        const response = await fetch(request);
        if (!cacheable(request, response)) throw new Error('Uncacheable application file');
        await cache.put(request, response);
      }
      await preload('index.html');
      await Promise.allSettled(CORE.filter((path) => path !== 'index.html').map(preload));
      await self.skipWaiting();
    })(),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const names = await caches.keys();
      await Promise.all(
        names
          .filter((name) => name.startsWith('crispoffice-') && name !== CACHE)
          .map((name) => caches.delete(name)),
      );
      await self.clients.claim();
    })(),
  );
});

// Warm the app and renderer that actually ran after the first frame. The
// alternate compiler target stays available for browsers that need it.
self.addEventListener('message', (event) => {
  if (event.data?.type !== 'cache-startup-resources' || !Array.isArray(event.data.urls)) return;
  const paths = new Set();
  for (const value of event.data.urls) {
    if (typeof value !== 'string') continue;
    let url;
    try { url = new URL(value); } catch { continue; }
    if (url.origin !== SCOPE.origin || !url.pathname.startsWith(SCOPE.pathname)) continue;
    const path = url.pathname.slice(SCOPE.pathname.length);
    if (path.startsWith('assets/') || path.startsWith('canvaskit/') ||
        /^main\.dart\.(?:wasm|mjs|js)$/.test(path)) {
      paths.add(url.origin + url.pathname);
    }
  }
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    await Promise.allSettled([...paths].map(async (url) => {
      const request = new Request(url, { cache: 'force-cache' });
      if (await cache.match(request)) return;
      const response = await fetch(request);
      if (cacheable(request, response)) await cache.put(request, response);
    }));
  })());
});

function cacheable(request, response) {
  if (request.headers.has('authorization') || request.cache === 'no-store') {
    return false;
  }
  if (!response || response.redirected || response.status !== 200 || response.type === 'opaque') {
    return false;
  }
  if (/\b(?:no-store|private)\b/i.test(response.headers.get('cache-control') || '')) {
    return false;
  }
  const url = new URL(request.url);
  return url.origin === self.location.origin;
}

// GitHub Pages cannot send COOP/COEP headers. Adding them to navigations from
// the service worker enables cross-origin isolation on later visits, which lets
// Skwasm use its multi-threaded renderer. Same-origin assets need no CORP.
async function isolated(response) {
  if (!response || response.status !== 200) return response;
  try {
    const headers = new Headers(response.headers);
    headers.set('Cross-Origin-Opener-Policy', 'same-origin');
    headers.set('Cross-Origin-Embedder-Policy', 'require-corp');
    return new Response(await response.blob(), {
      status: response.status,
      statusText: response.statusText,
      headers,
    });
  } catch (_) {
    return response;
  }
}

async function networkFirst(request) {
  const cache = await caches.open(CACHE).catch(() => null);
  const navigation = request.mode === 'navigate';
  try {
    const response = await fetch(request);
    if (cache && cacheable(request, response)) {
      // Navigation URLs may include private parameters. Only persist the shell.
      const key = navigation ? new URL('index.html', SCOPE).href : request;
      if (!navigation || !new URL(request.url).search) {
        await cache.put(key, response.clone()).catch(() => {});
      }
    }
    return navigation ? isolated(response) : response;
  } catch (error) {
    if (!cache) throw error;
    const cached = navigation
        ? await cache.match('index.html')
        : await cache.match(request, { ignoreSearch: true });
    if (cached) return navigation ? isolated(cached) : cached;
    throw error;
  }
}

async function cacheFirst(request) {
  const cache = await caches.open(CACHE).catch(() => null);
  const cached = await cache?.match(request, { ignoreSearch: true }).catch(() => null);
  if (cached) return cached;
  const response = await fetch(request, { cache: 'reload' });
  if (cache && cacheable(request, response)) {
    await cache.put(request, response.clone()).catch(() => {});
  }
  return response;
}

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;
  // API requests must bypass Cache Storage completely: caching a Request can
  // persist its Authorization header, even when the response is only models.
  if (request.headers.has('authorization') || request.cache === 'no-store') return;
  const url = new URL(request.url);
  if (url.origin !== SCOPE.origin || !url.pathname.startsWith(SCOPE.pathname)) return;
  const path = url.pathname.slice(SCOPE.pathname.length);
  if (request.mode === 'navigate') {
    if (path === '' || path === 'index.html') event.respondWith(networkFirst(request));
    return;
  }
  // Restrict Cache Storage to application files. A .json suffix alone does
  // not distinguish a resource from a mailbox or account API response.
  if (!CORE.includes(path) && !path.startsWith('assets/') &&
      !path.startsWith('canvaskit/') && !/^main\.dart\.(?:wasm|mjs|js)$/.test(path)) return;
  // A query string may be a signed URL. Never replay a different variant or
  // store its credentials. The startup warmer refetches only bare asset paths.
  if (url.search) return;
  event.respondWith(cacheFirst(request));
});
