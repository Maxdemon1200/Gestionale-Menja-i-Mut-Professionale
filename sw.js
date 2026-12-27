const CACHE = 'menja-i-mut-v20261227-produzione-liberta-admin1';
const ASSETS = ['./','./index.html','./styles.css?v=20261227-produzione-liberta-admin1','./app.js?v=20261227-produzione-liberta-admin1','./config.js?v=20261227-produzione-liberta-admin1','./manifest.webmanifest','./assets/logo-originale.jpg'];
self.addEventListener('install', e => e.waitUntil(caches.open(CACHE).then(c => c.addAll(ASSETS)).then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET' || url.hostname.endsWith('supabase.co') || url.hostname.includes('jsdelivr')) return;
  // Network-first: aggiornamenti GitHub Pages visibili subito, cache solo offline.
  e.respondWith(fetch(e.request).then(r => {
    if (r.ok && url.origin === self.location.origin) { const copy = r.clone(); caches.open(CACHE).then(c => c.put(e.request, copy)); }
    return r;
  }).catch(async () => (await caches.match(e.request)) || (await caches.match('./index.html'))));
});
self.addEventListener('push', e => {
  let data = { title: 'Menja i Mut', body: 'Nuovo messaggio' };
  try { data = { ...data, ...e.data.json() }; } catch (_) {}
  e.waitUntil(self.registration.showNotification(data.title, { body: data.body, icon: 'assets/logo-originale.jpg', badge: 'assets/logo-originale.jpg', data: { url: data.url || './index.html#chat' } }));
});
self.addEventListener('notificationclick', e => {
  e.notification.close();
  e.waitUntil(clients.matchAll({type:'window',includeUncontrolled:true}).then(list => {
    const url = new URL(e.notification.data?.url || './index.html#chat', self.location.href).href;
    for (const client of list) if ('focus' in client) { client.navigate?.(url); return client.focus(); }
    return clients.openWindow(url);
  }));
});
