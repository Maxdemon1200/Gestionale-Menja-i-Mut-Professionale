const CACHE = 'menja-i-mut-v20270102-profilo-sola-lettura1';
const CDN_ASSETS = ['https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.121.0'];
const ASSETS = ['./','./index.html','./styles.css?v=20270102-profilo-sola-lettura1','./app.js?v=20270102-profilo-sola-lettura1','./config.js?v=20270102-profilo-sola-lettura1','./manifest.webmanifest','./assets/logo-originale.jpg','./assets/menja-club-logo.webp','./assets/icon-192.png','./assets/icon-512.png','./assets/icon-maskable-512.png','./assets/icon-180.png'];
self.addEventListener('install', e => e.waitUntil(caches.open(CACHE).then(async c => {
  const core = ASSETS.slice(0, 6); // guscio app: se manca, meglio non attivare una cache rotta
  const optional = ASSETS.slice(6);
  await Promise.all(core.map(a => c.add(a)));
  await Promise.allSettled(optional.map(a => c.add(a)));
  await Promise.allSettled(CDN_ASSETS.map(a => c.add(a)));
}).then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET' || url.hostname.endsWith('supabase.co')) return;
  if (url.hostname === 'cdn.jsdelivr.net') {
    // Libreria Supabase: cache-first con aggiornamento in background, così
    // l'app si avvia anche offline o con connessione debole.
    e.respondWith(caches.open(CACHE).then(async c => {
      const cached = await c.match(e.request);
      const network = fetch(e.request).then(async r => { if (r.ok) await c.put(e.request, r.clone()).catch(() => null); return r; }).catch(() => cached);
      return cached || network;
    }));
    return;
  }
  const network = fetch(e.request).then(async r => {
    if (r.ok && url.origin === self.location.origin) {
      const copy = r.clone();
      const cache = await caches.open(CACHE);
      await cache.put(e.request, copy).catch(() => null);
    }
    return r;
  });
  e.waitUntil(network.catch(() => null));
  e.respondWith(network.catch(async () => (await caches.match(e.request)) || (e.request.mode==='navigate' ? await caches.match('./index.html') : Response.error())));
});
function safeSection(value) { return /^[a-z-]+$/.test(value || '') ? value : 'dashboard'; }
function alarmType(data) {
  const text = `${data.title || ''} ${data.body || ''}`.toLowerCase();
  if (/nuovo ordine/.test(text)) return 'ordine';
  if (/registrazione|da approvare/.test(text)) return 'registrazione';
  if (/messaggio|chat/.test(text)) return 'chat';
  if (/compleanno/.test(text)) return 'compleanno';
  if (/memoria database|spazio database/.test(text)) return 'memoria';
  if (/menja club/.test(text)) return 'menja-club';
  if (/domani|promemoria/.test(text)) return 'promemoria';
  return safeSection(data.section);
}
function isAdminAlarm(data, type) {
  if (data.alarm === true || data.recipient_role === 'admin' || data.recipientRole === 'admin') return true;
  return ['ordine','registrazione','chat','menja-club','promemoria','compleanno','memoria'].includes(type) &&
    /nuovo ordine|registrazione|da approvare|nuovo messaggio cliente|richiesta menja club|ordini domani|promemoria|compleanno oggi|memoria database/i.test(`${data.title || ''} ${data.body || ''}`);
}
self.addEventListener('push', e => {
  let data = { title: 'Menja i Mut', body: 'Hai un nuovo aggiornamento', section: 'dashboard' };
  try { data = { ...data, ...e.data.json() }; } catch (_) { try { data.body = e.data.text() || data.body; } catch (_) {} }
  const section = safeSection(data.section);
  const type = alarmType(data);
  const alarm = isAdminAlarm(data, type);
  const isClub = /menja club|buono compleanno|buono benvenuto|compleanno oggi/i.test(`${data.title || ''} ${data.body || ''}`);
  const url = new URL(`./index.html#${section}`, self.registration.scope).href;
  const notificationId = String(data.notification_id || data.notificationId || '').trim() ||
    String(data.tag || '').replace(/^menja-/, '').match(/^[0-9a-f]{8}-[0-9a-f-]{27,}$/i)?.[0] || '';
  const title = String(data.title || 'Menja i Mut').slice(0, 80);
  const body = String(data.body || '').slice(0, 240);
  e.waitUntil((async () => {
    // Se l'app è aperta, avvisa la pagina: lì parte la sirena WebAudio (2 cicli).
    // A app chiusa il suono resta quello impostato da Android/Windows per l'app/browser:
    // il service worker non può bypassare silenzioso o Non disturbare.
    if (alarm) {
      const list = await clients.matchAll({ type: 'window', includeUncontrolled: true });
      list.forEach(client => client.postMessage({
        type: 'menja-push-alarm', title, body, section,
        tag: `menja-admin-${type}`, notificationId
      }));
    }
    await self.registration.showNotification(title, {
      body,
      icon: new URL(isClub ? './assets/menja-club-logo.webp' : './assets/icon-192.png', self.registration.scope).href,
      badge: new URL(isClub ? './assets/menja-club-logo.webp' : './assets/icon-192.png', self.registration.scope).href,
      tag: alarm ? `menja-admin-${type}` : (data.tag || `menja-${section}`),
      renotify: true,
      requireInteraction: alarm,
      silent: false,
      timestamp: Number(data.timestamp) || Date.now(),
      vibrate: alarm ? [600, 200, 600, 200, 600, 200, 600] : [120, 60, 120],
      actions: [{ action: 'open', title: 'Apri' }],
      data: { url, section, notificationId, alarm, type }
    });
  })());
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
