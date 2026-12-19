// Lil Dipper service worker: offline start, and reminders over Web Push.
//
// Pushes from the server carry no payload: the server only knows the times of
// day this device asked to be woken. What to say is decided here, from the
// plan the app stores in Cache Storage ('ld-push' / 'plan') whenever the
// reminders change. iOS shows every push, so a notification is always shown.
'use strict';

const CACHE = 'ld-push';
// The server pushes at most 5 minutes after a reminder's time (cron runs every
// 5 minutes); allow a little more for delivery delays.
const LATE_MIN = 15;
const EARLY_MIN = 1;


// Opening fast, and offline: each released build of the app is saved once
// in its own cache ('ld-shell-<build>') and opened straight from there, with
// no download and no network round trips. build_web.sh writes the build id
// below; a new deploy changes it, so the browser installs this worker again,
// saves the new build in the background, and the next opening uses it. Only
// same-origin GETs; sync traffic to Supabase is never cached.
const BUILD = '__BUILD__';
const DEV = BUILD.startsWith('__'); // flutter run: always fetch, never serve stale files
const SHELL = DEV ? 'ld-shell-dev' : `ld-shell-${BUILD}`;
const CORE = ['./', 'flutter_bootstrap.js', 'main.dart.js', 'manifest.json', 'sqlite3mc.wasm'];

self.addEventListener('install', (event) => {
  // The new build is saved before this worker takes over; if that fails, the
  // old worker and its build stay in charge.
  event.waitUntil((async () => {
    if (!DEV) {
      const cache = await caches.open(SHELL);
      await cache.addAll(CORE.map((u) => new Request(u, { cache: 'no-cache' })));
    }
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', (event) => event.waitUntil((async () => {
  for (const key of await caches.keys()) {
    if (key.startsWith('ld-shell') && key !== SHELL) await caches.delete(key);
  }
  await self.clients.claim();
})()));

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET' || new URL(req.url).origin !== self.location.origin) return;
  event.respondWith((async () => {
    const cache = await caches.open(SHELL);
    const navigate = req.mode === 'navigate';
    if (!DEV) {
      const hit = await cache.match(navigate ? './' : req, { ignoreSearch: true });
      if (hit) return hit;
    }
    try {
      const res = await fetch(req);
      if (res.ok && res.type === 'basic') await cache.put(navigate ? './' : req, res.clone()).catch(() => {});
      return res;
    } catch (err) {
      const hit = await cache.match(navigate ? './' : req, { ignoreSearch: true });
      if (hit) return hit;
      throw err;
    }
  })());
});

const pad = (n) => String(n).padStart(2, '0');
const ymd = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;

async function readJson(cache, key, fallback) {
  try {
    const r = await cache.match(key);
    return r ? await r.json() : fallback;
  } catch (_) {
    return fallback;
  }
}

async function dueNotifications() {
  const cache = await caches.open(CACHE);
  const plan = await readJson(cache, 'plan', { plans: [] });
  const shown = await readJson(cache, 'shown', {});
  const now = new Date();
  const today = ymd(now);
  const nowMin = now.getHours() * 60 + now.getMinutes();
  const due = [];
  for (const p of plan.plans || []) {
    const [date, time] = String(p.at).split('T');
    const [h, m] = time.split(':').map(Number);
    if (p.daily) {
      // Due if its time is between EARLY_MIN ahead and LATE_MIN ago (wrapping
      // midnight), once per day.
      const ago = (nowMin - (h * 60 + m) + 1440) % 1440;
      // The day this occurrence belongs to: a 23:58 reminder seen at 00:05
      // is yesterday's, a 00:00 one seen at 23:59 is tomorrow's. Skips and
      // the once-only key both use it.
      const slotMin = h * 60 + m;
      let occ = now;
      if (ago <= LATE_MIN && slotMin > nowMin) occ = new Date(now.getTime() - 86400000);
      else if (ago >= 1440 - EARLY_MIN && slotMin < nowMin) occ = new Date(now.getTime() + 86400000);
      const key = `${p.id}@${ymd(occ)}`;
      if (Array.isArray(p.skip) && p.skip.includes(ymd(occ))) continue;
      if ((ago <= LATE_MIN || ago >= 1440 - EARLY_MIN) && !shown[key]) {
        due.push(p);
        shown[key] = 1;
      }
    } else if (date === today && !shown[`${p.id}@${date}`]) {
      // Period reminders ride on the first push of their day.
      due.push(p);
      shown[`${p.id}@${date}`] = 1;
    }
  }
  // Keep yesterday's keys: a reminder just before midnight is keyed to it.
  const yesterday = ymd(new Date(now.getTime() - 86400000));
  for (const k of Object.keys(shown)) if (k.split('@')[1] < yesterday) delete shown[k];
  await cache.put('shown', new Response(JSON.stringify(shown)));
  if (due.length === 0) due.push({ id: 0, title: 'Lil Dipper', body: 'How are you today? Tap to log.' });
  return due;
}

self.addEventListener('push', (event) => {
  event.waitUntil((async () => {
    let due;
    try {
      due = await dueNotifications();
    } catch (_) {
      due = [{ id: 0, title: 'Lil Dipper', body: 'How are you today? Tap to log.' }];
    }
    await Promise.all(due.map((p) => self.registration.showNotification(p.title || 'Lil Dipper', {
      body: p.body,
      tag: `ld-${p.id}`,
      icon: 'icons/Icon-192.png',
    })));
  })());
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  event.waitUntil((async () => {
    const all = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    if (all.length > 0) return all[0].focus();
    return self.clients.openWindow('./');
  })());
});
