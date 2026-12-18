// Run: node tool/sw_timing_test.mjs web/sw.js
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const src = readFileSync(process.argv[2], 'utf8');
function run(nowIso, plans, shownStart = {}) {
  const store = { plan: JSON.stringify({ plans }), shown: JSON.stringify(shownStart) };
  const ctx = {
    self: { addEventListener() {}, registration: {}, clients: {} },
    caches: { open: async () => ({
      match: async (k) => (k in store ? { json: async () => JSON.parse(store[k]) } : undefined),
      put: async (k, r) => { store[k] = r.body; } }) },
    Response: class { constructor(b) { this.body = b; } },
    Date: class extends Date { constructor(...a) { super(...(a.length ? a : [nowIso])); } },
    String, Number, Math, JSON, Object, Promise,
  };
  vm.createContext(ctx); vm.runInContext(src + '\nthis.due = dueNotifications;', ctx);
  return ctx.due().then((d) => ({ ids: d.map((p) => p.id), shown: JSON.parse(store.shown) }));
}
const plans = [
  { id: 1, title: 'Lil Dipper', body: 'pill', at: '2026-12-15T08:00', daily: true },
  { id: 2, title: 'Lil Dipper', body: 'log', at: '2026-12-15T08:15', daily: true },
  { id: 100, title: 'Lil Dipper', body: 'period', at: '2026-12-17T09:00', daily: false },
];
const cases = [
  ['08:02 shows pill only', '2026-12-15T08:02:00', [1]],
  ['08:17 shows log only', '2026-12-15T08:17:00', [2]],
  ['12:00 nothing due -> nudge', '2026-12-15T12:00:00', [0]],
  ['period day first push shows pill+period', '2026-12-17T08:03:00', [1, 100]],
];
for (const [name, iso, want] of cases) {
  const r = await run(iso, plans);
  console.log(JSON.stringify(r.ids) === JSON.stringify(want) ? 'PASS' : 'FAIL', name, r.ids);
}
const again = await run('2026-12-15T08:04:00', plans, { '1@2026-12-15': 1 });
console.log(JSON.stringify(again.ids) === '[0]' ? 'PASS' : 'FAIL', 'repeat push same slot shows no duplicate pill', again.ids);
const mid = await run('2026-12-16T00:05:00', [{ id: 1, at: '2026-12-15T23:58', daily: true, body: 'x' }]);
console.log(JSON.stringify(mid.ids) === '[1]' ? 'PASS' : 'FAIL', 'midnight wrap 23:58 at 00:05', mid.ids);
