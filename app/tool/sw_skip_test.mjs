// Run: node tool/sw_skip_test.mjs web/sw.js
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const src = readFileSync(process.argv[2], 'utf8');
function run(nowIso, plans, shownStart = {}, out = {}) {
  const store = { plan: JSON.stringify({ plans }), shown: JSON.stringify(shownStart) };
  const ctx = {
    self: { addEventListener() {}, registration: {}, clients: {} },
    caches: { open: async () => ({
      match: async (k) => (k in store ? { json: async () => JSON.parse(store[k]) } : undefined),
      put: async (k, r) => { store[k] = r.body; } }) },
    Response: class { constructor(b) { this.body = b; } },
    Date: class extends Date { constructor(...a) { super(...(a.length ? a : [nowIso])); } },
    String, Number, Math, JSON, Object, Promise, Array,
  };
  vm.createContext(ctx); vm.runInContext(src + '\nthis.due = dueNotifications;', ctx);
  return ctx.due().then((d) => { out.shown = JSON.parse(store.shown); return d.map((p) => p.id); });
}
let fails = 0;
const check = async (name, iso, plans, want) => {
  const got = await run(iso, plans);
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) fails++;
  console.log(ok ? 'PASS' : 'FAIL', name, got);
};
const pill = (skip) => ({ id: 1, title: 'Lil Dipper', body: 'pill', at: '2026-12-15T21:00', daily: true, skip });
await check('no skip: pill shows', '2026-12-15T21:02:00', [pill([])], [1]);
await check('skip today: nudge instead', '2026-12-15T21:02:00', [pill(['2026-12-15'])], [0]);
await check('skip other day: pill shows', '2026-12-15T21:02:00', [pill(['2026-12-16'])], [1]);
await check('missing skip field (old plan): pill shows', '2026-12-15T21:02:00', [{ id: 1, at: '2026-12-15T21:00', daily: true, body: 'x' }], [1]);
const late = { id: 1, at: '2026-12-15T23:58', daily: true, body: 'x' };
await check('23:58 seen 00:05, yesterday skipped', '2026-12-16T00:05:00', [{ ...late, skip: ['2026-12-15'] }], [0]);
await check('23:58 seen 00:05, today skipped only', '2026-12-16T00:05:00', [{ ...late, skip: ['2026-12-16'] }], [1]);
const early = { id: 1, at: '2026-12-15T00:00', daily: true, body: 'x' };
await check('00:00 seen 23:59.5, tomorrow skipped', '2026-12-15T23:59:30', [{ ...early, skip: ['2026-12-16'] }], [0]);
await check('00:00 seen 23:59.5, today skipped only', '2026-12-15T23:59:30', [{ ...early, skip: ['2026-12-15'] }], [1]);
// A 23:58 reminder pushed at 00:05 and again at 00:10 shows once.
{
  const o = {};
  const first = await run('2026-12-16T00:05:00', [late], {}, o);
  const second = await run('2026-12-16T00:10:00', [late], o.shown);
  const ok = JSON.stringify(first) === '[1]' && JSON.stringify(second) === '[0]';
  if (!ok) fails++;
  console.log(ok ? 'PASS' : 'FAIL', 'late-night reminder not repeated after midnight', first, second, o.shown);
}
// The next evening's 23:58 still shows (keyed to its own day).
{
  const got = await run('2026-12-16T23:59:00', [late], { '1@2026-12-15': 1 });
  const ok = JSON.stringify(got) === '[1]';
  if (!ok) fails++;
  console.log(ok ? 'PASS' : 'FAIL', 'next day still shows', got);
}
process.exit(fails ? 1 : 0);
