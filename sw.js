const CACHE = 'menja-i-mut-v20261230-cliente-esistente1';
const ASSETS = ['./','./index.html','./styles.css?v=20261230-cliente-esistente1','./app.js?v=20261230-cliente-esistente1','./config.js?v=20261230-cliente-esistente1','./manifest.webmanifest','./assets/logo-originale.jpg','./assets/menja-club-logo.webp','./assets/icon-192.png','./assets/icon-512.png','./assets/icon-maskable-512.png','./assets/icon-180.png'];
self.addEventListener('install', e => e.waitUntil(caches.open(CACHE).then(c => Promise.allSettled(ASSETS.map(a => c.add(a)))).then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET' || url.hostname.endsWith('supabase.co') || url.hostname.includes('jsdelivr')) return;
  e.respondWith(fetch(e.request).then(r => {
    if (r.ok && url.origin === self.location.origin) { const copy = r.clone(); caches.open(CACHE).then(c => c.put(e.request, copy)); }
    return r;
  }).catch(async () => (await caches.match(e.request)) || (e.request.mode==='navigate' ? await caches.match('./index.html') : Response.error())));
});
function safeSection(value) { return /^[a-z-]+$/.test(value || '') ? value : 'dashboard'; }
self.addEventListener('push', e => {
  let data = { title: 'Menja i Mut', body: 'Hai un nuovo aggiornamento', section: 'dashboard' };
  try { data = { ...data, ...e.data.json() }; } catch (_) { try { data.body = e.data.text() || data.body; } catch (_) {} }
  const section = safeSection(data.section);
  const isClub = /menja club|buono compleanno|buono benvenuto/i.test(`${data.title || ''} ${data.body || ''}`);
  const url = new URL(`./index.html#${section}`, self.registration.scope).href;
  e.waitUntil(self.registration.showNotification(String(data.title || 'Menja i Mut').slice(0, 80), {
    body: String(data.body || '').slice(0, 240),
    icon: new URL(isClub ? './assets/menja-club-logo.webp' : './assets/icon-192.png', self.registration.scope).href,
    badge: new URL(isClub ? './assets/menja-club-logo.webp' : './assets/icon-192.png', self.registration.scope).href,
    tag: data.tag || `menja-${section}`,
    renotify: true,
    timestamp: Number(data.timestamp) || Date.now(),
    vibrate: [120, 60, 120],
    data: { url, section }
  }));
});
self.addEventListener('notificationclick', e => {
  e.notification.close();
  const section = safeSection(e.notification.data?.section);
  let target = new URL(e.notification.data?.url || `./index.html#${section}`, self.registration.scope);
  if (target.origin !== self.location.origin) target = new URL(`./index.html#${section}`, self.registration.scope);
  e.waitUntil((async () => {
    const list = await clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of list) {
      const clientUrl = new URL(client.url);
      if (clientUrl.origin === target.origin && clientUrl.pathname === target.pathname) {
        await client.focus();
        client.postMessage({ type: 'menja-notification', section });
        return;
      }
    }
    await clients.openWindow(target.href);
  })());
});
self.addEventListener('pushsubscriptionchange', e => {
  e.waitUntil((async () => {
    try {
      const options = e.oldSubscription?.options;
      if (options?.applicationServerKey) await self.registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: options.applicationServerKey });
    } catch (_) {}
    const list = await clients.matchAll({ type: 'window', includeUncontrolled: true });
    list.forEach(client => client.postMessage({ type: 'menja-push-subscription-changed' }));
  })());
});
