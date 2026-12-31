// Kho lưu trên điện thoại: ô bản đồ, chuyến đi, lộ trình
let dbp;
const open = () => dbp ||= new Promise((ok, no) => {
  const r = indexedDB.open('hocbando', 1);
  r.onupgradeneeded = () => { const d = r.result; d.createObjectStore('tiles', { keyPath: 'k' }).createIndex('t', 't'); d.createObjectStore('trips', { keyPath: 'id' }); };
  r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error);
});
const req = r => new Promise((ok, no) => { r.onsuccess = () => ok(r.result); r.onerror = () => no(r.error); });
const st = async (n, m = 'readonly') => (await open()).transaction(n, m).objectStore(n);
export const trips = {
  all: async () => (await req((await st('trips')).getAll())).sort((a, b) => b.start - a.start),
  get: async id => req((await st('trips')).get(id)),
  put: async t => req((await st('trips', 'readwrite')).put(t)),
  del: async id => {
    const t = await trips.get(id); await req((await st('trips', 'readwrite')).delete(id));
    const keep = new Set((await trips.all()).flatMap(x => x.tiles || []));
    for (const k of (t && t.tiles) || []) if (!keep.has(k)) { const s = await st('tiles', 'readwrite'), o = await req(s.get(k)); if (o) { o.p = 0; await req(s.put(o)); } }
  }
};
let tpl = localStorage.getItem('tileUrl') || '', tplAt = 0;
async function template() {
  if (tpl && (Date.now() - tplAt < 6 * 3600e3)) return tpl;
  try {
    const j = await (await fetch('https://tiles.openfreemap.org/planet')).json();
    tpl = j.tiles[0]; tplAt = Date.now(); localStorage.setItem('tileUrl', tpl);
  } catch (e) { if (!tpl) throw e; tplAt = Date.now() - 6 * 3600e3 + 60e3; }
  return tpl;
}
const url = async k => {
  const [t, z, x, y] = k.split('/');
  return t === 'v' ? (await template()).replace('{z}', z).replace('{x}', x).replace('{y}', y) : `https://s3.amazonaws.com/elevation-tiles-prod/terrarium/${z}/${x}/${y}.png`;
};
const busy = new Map(); let puts = 0, active = 0; const wait = [];
const slot = async f => { if (active >= 4) await new Promise(r => wait.push(r)); active++; try { return await f(); } finally { active--; const n = wait.shift(); n && n(); } };
/** Lấy 1 ô (k: 'v/z/x/y' bản đồ, 'e/z/x/y' độ cao): trong máy trước, không có thì tải */
export function tile(k) {
  if (busy.has(k)) return busy.get(k);
  const p = (async () => {
    const o = await req((await st('tiles')).get(k)).catch(() => null);
    if (o) return o.b;
    const b = await slot(async () => {
      const r = await fetch(await url(k)); if (r.status === 404 || r.status === 204) return new ArrayBuffer(0);
      if (!r.ok) throw new Error('Máy chủ bản đồ báo lỗi ' + r.status); return r.arrayBuffer();
    });
    req((await st('tiles', 'readwrite')).put({ k, b, t: Date.now(), p: 0 })).catch(() => { });
    if (++puts % 200 === 0) trim();
    return b;
  })();
  busy.set(k, p); const done = () => busy.delete(k); p.then(done, done); return p;
}
async function trim() { // chỉ giữ khoảng 2500 ô xem tạm, ô đã lưu theo chuyến thì không xoá
  const s = await st('tiles', 'readwrite'); let n = await req(s.count()) - 2500; if (n <= 0) return;
  s.index('t').openCursor().onsuccess = e => { const c = e.target.result; if (!c || n <= 0) return; if (!c.value.p) { c.delete(); n--; } c.continue(); };
}
/** Lưu vùng bản đồ: mỗi lần tối đa 3000 ô và 50 MB theo điều khoản OpenFreeMap */
export async function pinTiles(keys, onProg) {
  keys = keys.slice(0, 2900); let i = 0, ok = 0, bytes = 0; const saved = [];
  const run = async () => {
    while (i < keys.length && bytes < 48e6) {
      const k = keys[i++];
      try { const b = await tile(k); bytes += b.byteLength; await req((await st('tiles', 'readwrite')).put({ k, b, t: Date.now(), p: 1 })); saved.push(k); ok++; } catch (e) { }
      onProg && onProg((ok) / keys.length);
    }
  };
  await Promise.all([run(), run(), run(), run()]); return { saved, bytes, full: ok === keys.length, total: keys.length };
}
