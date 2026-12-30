import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import vm from 'node:vm';

const source = await readFile(new URL('../web/custom_service_worker.js', import.meta.url), 'utf8');

function worker(response = new Response('asset', { status: 200 }), options = {}) {
  const handlers = new Map();
  const stored = [];
  let opened = 0;
  let fetched = 0;
  const self = {
    location: new URL('https://office.example/app/flutter_service_worker.js?v=1'),
    registration: { scope: 'https://office.example/app/' },
    addEventListener: (type, handler) => handlers.set(type, handler),
    skipWaiting: async () => {},
  };
  vm.runInNewContext(source, {
    self, URL, Request, Response, Headers,
    caches: {
      open: async () => {
        opened++;
        return {
          match: async () => options.cached,
          put: async (request, value) => {
            if (options.full) throw new Error('quota exceeded');
            stored.push({ request, value });
          },
        };
      },
    },
    fetch: async () => { fetched++; if (options.offline) throw new Error("offline"); return response; },
  });
  return {
    stored,
    get opened() { return opened; },
    get fetched() { return fetched; },
    dispatch(request) {
      let intercepted = false;
      let result;
      handlers.get('fetch')({ request, respondWith(value) { intercepted = true; result = value; } });
      return { intercepted, result };
    },
    async install() {
      let done;
      handlers.get('install')({ waitUntil(value) { done = value; } });
      await done;
    },
    async message(data) {
      let done;
      handlers.get('message')({ data, waitUntil(value) { done = value; } });
      await done;
    },
  };
}

test('authenticated same-origin model discovery bypasses all worker caches', () => {
  const runtime = worker();
  const event = runtime.dispatch(new Request('https://office.example/v1/models', {
    headers: { Authorization: 'Bearer test-placeholder' },
  }));
  assert.equal(event.intercepted, false);
  assert.equal(runtime.opened, 0);
  assert.equal(runtime.fetched, 0);
  assert.equal(runtime.stored.length, 0);
});

test('no-store requests bypass the worker, including static-looking URLs', () => {
  const runtime = worker();
  assert.equal(runtime.dispatch(new Request('https://office.example/account.json', {
    cache: 'no-store',
  })).intercepted, false);
  assert.equal(runtime.opened, 0);
});

test('ordinary application assets still enter the offline cache', async () => {
  const runtime = worker();
  const event = runtime.dispatch(new Request('https://office.example/app/main.dart.js'));
  assert.equal(event.intercepted, true);
  assert.equal(await (await event.result).text(), 'asset');
  assert.equal(runtime.stored.length, 1);
  assert.equal(runtime.stored[0].request.headers.has('authorization'), false);
});

for (const directive of ['private, max-age=60', 'no-store']) {
  test(`responses marked ${directive} are not persisted`, async () => {
    const runtime = worker(new Response('private response', {
      headers: { 'Cache-Control': directive },
    }));
    const event = runtime.dispatch(new Request('https://office.example/app/assets/models.json'));
    await event.result;
    assert.equal(runtime.stored.length, 0);
  });
}

test('inference POSTs and cross-origin provider requests bypass the worker', () => {
  const runtime = worker();
  assert.equal(runtime.dispatch(new Request('https://office.example/v1/chat/completions', {
    method: 'POST', body: 'document prompt',
  })).intercepted, false);
  assert.equal(runtime.dispatch(new Request('https://provider.example/v1/models')).intercepted, false);
  assert.equal(runtime.opened, 0);
});

test('startup caching takes only assets below its own address', async () => {
  const runtime = worker();
  await runtime.message({
    type: 'cache-startup-resources',
    urls: [
      'https://office.example/app/main.dart.js?token=placeholder',
      'https://office.example/app/assets/fonts/a.ttf',
      'https://office.example/app/account.json',
      'https://office.example/v1/models',
      'https://elsewhere.example/app/main.dart.js',
      'not an address',
      1,
    ],
  });
  assert.deepEqual(runtime.stored.map((entry) => entry.request.url), [
    'https://office.example/app/main.dart.js',
    'https://office.example/app/assets/fonts/a.ttf',
  ]);
});

test('startup caching ignores other messages', async () => {
  const runtime = worker();
  await runtime.message({ type: 'other', urls: ['https://office.example/app/main.dart.js'] });
  await runtime.message(undefined);
  assert.equal(runtime.opened, 0);
});

test('same-origin API data and unrelated apps never enter the offline cache', () => {
  const runtime = worker();
  for (const path of ['app/account.json', 'app/api/inbox', 'other/main.dart.js']) {
    assert.equal(runtime.dispatch(new Request('https://office.example/' + path)).intercepted, false);
  }
  assert.equal(runtime.opened, 0);
});

test('offline reload can use the shell and bundled dictionaries', async () => {
  const runtime = worker(undefined, { offline: true, cached: new Response('cached') });
  const shell = runtime.dispatch({
    method: 'GET', mode: 'navigate', headers: new Headers(), url: 'https://office.example/app/',
  });
  assert.equal(await (await shell.result).text(), 'cached');
  const dictionary = worker(undefined, { offline: true, cached: new Response('dictionary') });
  const resource = dictionary.dispatch(new Request('https://office.example/app/assets/arabic.cdr'));
  assert.equal(await (await resource.result).text(), 'dictionary');
  assert.equal(dictionary.fetched, 0);
});

test('an exhausted cache quota still permits online startup', async () => {
  const runtime = worker(undefined, {full: true});
  const event = runtime.dispatch(new Request('https://office.example/app/main.dart.wasm'));
  assert.equal(await (await event.result).text(), 'asset');
});

test('installation requires a cacheable shell and never writes a private response', async () => {
  const locked = worker(new Response('login', { headers: { 'Cache-Control': 'private' } }));
  await assert.rejects(locked.install(), /Uncacheable/);
  assert.equal(locked.stored.length, 0);
  const runtime = worker();
  await runtime.install();
  assert.equal(runtime.stored[0].request.url, 'https://office.example/app/index.html');
});

test('asset URLs with private parameters bypass even populated caches', () => {
  const runtime = worker(undefined, { cached: new Response('unrelated') });
  const event = runtime.dispatch(new Request('https://office.example/app/assets/a?token=sample'));
  assert.equal(event.intercepted, false);
  assert.equal(runtime.opened, 0);
});
