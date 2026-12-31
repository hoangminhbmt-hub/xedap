// Dựng mạng đường (nút, đoạn, tên đường, hàng quán) từ ô bản đồ OpenStreetMap
import { VectorTile } from '@mapbox/vector-tile';
import Pbf from 'pbf';
import { EXT, mpu, segDist, wrap } from './geo.js';
import { tile } from './store.js';
const USE = { trunk: 1, primary: 1, secondary: 1, tertiary: 1, minor: 1, service: 1, track: 1, path: 1, busway: 0 };
export const BIG = { trunk: 1, primary: 1 };
const C = 64, TOL = 2;
export function prettyRef(r) {
  if (!r) return ''; r = r.split(';')[0].trim();
  const m = /^(QL|ĐT|DT|TL|ĐH|HL)[ .-]*(.+)$/i.exec(r); if (!m) return /^\d/.test(r) ? 'Đường số ' + r : r;
  return ({ QL: 'Quốc lộ ', 'ĐT': 'Đường tỉnh ', DT: 'Đường tỉnh ', TL: 'Đường tỉnh ', 'ĐH': 'Đường huyện ', HL: 'Đường huyện ' })[m[1].toUpperCase()] + m[2];
}
const POI = p => {
  const s = p.subclass, c = p.class;
  if (s === 'bicycle' || s === 'bicycle_repair_station') return 'bike';
  if (c === 'cafe') return 'cafe';
  if (c === 'restaurant' || c === 'fast_food') return 'food';
  if (s === 'convenience' || s === 'supermarket' || s === 'marketplace' || c === 'drinking_water' || s === 'beverages') return 'water';
  return '';
};
export class RoadNet {
  constructor() { this.x = []; this.y = []; this.adj = []; this.h = new Map(); this.g = new Map(); this.tiles = new Map(); this.pois = []; }
  node(x, y) {
    const cx = Math.floor(x / 4), cy = Math.floor(y / 4);
    for (let i = -1; i < 2; i++) for (let j = -1; j < 2; j++) {
      const l = this.h.get((cx + i) + ',' + (cy + j)); if (l) for (const n of l) if (Math.hypot(this.x[n] - x, this.y[n] - y) <= TOL) return n;
    }
    const n = this.x.length; this.x.push(x); this.y.push(y); this.adj.push([]);
    const k = cx + ',' + cy, l = this.h.get(k); l ? l.push(n) : this.h.set(k, [n]); return n;
  }
  load(tx, ty) {
    const k = tx + '/' + ty, t = this.tiles.get(k); if (t && !(t.err && Date.now() - t.at > 5000)) return t.p;
    const o = { ok: false, err: null, at: Date.now() }; this.tiles.set(k, o);
    o.p = tile(`v/14/${k}`).then(b => { if (b.byteLength) this.build(tx, ty, b); o.ok = true; }).catch(e => { o.err = e; o.at = Date.now(); });
    return o.p;
  }
  loadAround(x, y, r = EXT * .55) {
    const a = []; for (let tx = Math.floor((x - r) / EXT); tx <= (x + r) / EXT; tx++) for (let ty = Math.floor((y - r) / EXT); ty <= (y + r) / EXT; ty++) a.push(this.load(tx, ty));
    return Promise.all(a);
  }
  ready(x, y) { const t = this.tiles.get(Math.floor(x / EXT) + '/' + Math.floor(y / EXT)); return !!(t && t.ok); }
  build(tx, ty, buf) {
    const vt = new VectorTile(new Pbf(new Uint8Array(buf))), ox = tx * EXT, oy = ty * EXT, L = vt.layers;
    const segs = [], grid = new Map(), names = new Map();
    const cells = (s, f) => { for (let i = Math.floor((Math.min(s.ax, s.bx) - TOL) / C); i <= (Math.max(s.ax, s.bx) + TOL) / C; i++) for (let j = Math.floor((Math.min(s.ay, s.by) - TOL) / C); j <= (Math.max(s.ay, s.by) + TOL) / C; j++) f(i * 1000 + j); };
    const add = (m, k, v) => { const l = m.get(k); l ? l.push(v) : m.set(k, [v]); };
    const T = L.transportation;
    if (T) for (let i = 0; i < T.length; i++) {
      const f = T.feature(i), p = f.properties; if (f.type !== 2 || !USE[p.class] || p.subclass === 'steps' || p.subclass === 'platform' || p.subclass === 'corridor') continue;
      const a = { c: p.class, foot: p.class === 'path' && p.subclass !== 'cycleway' && p.subclass !== 'pedestrian', unp: p.surface === 'unpaved' || p.class === 'track', l: p.brunnel === 'bridge' ? 1 : p.brunnel === 'tunnel' ? -1 : 0, ow: p.oneway || 0 };
      for (const ln of f.loadGeometry()) for (let q = 1; q < ln.length; q++) {
        const s = clip(ln[q - 1].x, ln[q - 1].y, ln[q].x, ln[q].y); if (!s) continue;
        s.a = a; s.t = []; s.i = segs.length; segs.push(s); cells(s, k => add(grid, k, s));
      }
    }
    const N = L.transportation_name;
    if (N) for (let i = 0; i < N.length; i++) {
      const f = N.feature(i), p = f.properties, nm = p.name || prettyRef(p.ref); if (f.type !== 2 || !nm) continue;
      for (const ln of f.loadGeometry()) for (let q = 1; q < ln.length; q++) { const s = { ax: ln[q - 1].x, ay: ln[q - 1].y, bx: ln[q].x, by: ln[q].y, n: nm }; cells(s, k => add(names, k, s)); }
    }
    const seen = new Set();
    for (const l of grid.values()) for (let i = 0; i < l.length; i++) for (let j = i + 1; j < l.length; j++) {
      const p = l[i], q = l[j]; if (p.a.l !== q.a.l) continue; const id = p.i * 1e6 + q.i; if (seen.has(id)) continue; seen.add(id); cross(p, q);
    }
    for (const s of segs) {
      const ts = [0, ...s.t.sort((a, b) => a - b), 1]; let prev = -1;
      for (const t of ts) {
        const n = this.node(ox + s.ax + (s.bx - s.ax) * t, oy + s.ay + (s.by - s.ay) * t);
        if (prev >= 0 && n !== prev && !this.adj[prev].some(e => e.to === n)) {
          const mx = (this.x[n] + this.x[prev]) / 2 - ox, my = (this.y[n] + this.y[prev]) / 2 - oy, ang = Math.atan2(s.by - s.ay, s.bx - s.ax);
          let nm = '', bd = 5;
          for (const q of names.get(Math.floor(mx / C) * 1000 + Math.floor(my / C)) || []) {
            const da = Math.abs(wrap(Math.atan2(q.by - q.ay, q.bx - q.ax) - ang)); if (da > .3 && da < Math.PI - .3) continue;
            const d = segDist(mx, my, q.ax, q.ay, q.bx, q.by)[0]; if (d < bd) { bd = d; nm = q.n; }
          }
          const len = Math.hypot(this.x[n] - this.x[prev], this.y[n] - this.y[prev]) * mpu(this.y[n]);
          const e = { from: prev, to: n, c: s.a.c, foot: s.a.foot, unp: s.a.unp, n: nm, ok: s.a.ow !== -1, ow: !!s.a.ow, len };
          const r = { ...e, from: n, to: prev, ok: s.a.ow !== 1 }; this.adj[prev].push(e); this.adj[n].push(r);
          const ax = this.x[prev], ay = this.y[prev], bx = this.x[n], by = this.y[n];
          for (let i = Math.floor(Math.min(ax, bx) / 256); i <= Math.max(ax, bx) / 256; i++) for (let j = Math.floor(Math.min(ay, by) / 256); j <= Math.max(ay, by) / 256; j++) add(this.g, i + ',' + j, e);
        }
        prev = n;
      }
    }
    const P = L.poi;
    if (P) for (let i = 0; i < P.length; i++) {
      const f = P.feature(i), k = POI(f.properties); if (!k || f.type !== 1) continue; const q = f.loadGeometry()[0][0];
      if (q.x < 0 || q.y < 0 || q.x >= EXT || q.y >= EXT) continue; this.pois.push({ k, n: f.properties.name || '', x: ox + q.x, y: oy + q.y });
    }
  }
  /** Đoạn đường gần nhất. ang: chỉ nhận đoạn gần song song hướng này */
  nearest(x, y, maxM = 400, ang = null, foot = false) {
    const k = mpu(y), R = Math.ceil(maxM / k / 256); let b = null, bd = maxM / k;
    const cx = Math.floor(x / 256), cy = Math.floor(y / 256);
    for (let r = 0; r <= R; r++) {
      if (b && bd < (r - 1) * 256) break;
      for (let i = -r; i <= r; i++) for (let j = -r; j <= r; j++) {
        if (Math.max(Math.abs(i), Math.abs(j)) !== r) continue;
        for (const e of this.g.get((cx + i) + ',' + (cy + j)) || []) {
          if (e.foot && !foot) continue;
          const [d, t] = segDist(x, y, this.x[e.from], this.y[e.from], this.x[e.to], this.y[e.to]); if (d >= bd) continue;
          if (ang !== null) { const a = Math.abs(wrap(this.head(e) - ang)); if (a > .5 && a < Math.PI - .5) continue; }
          bd = d; b = { e, t, d: d * k };
        }
      }
    }
    return b;
  }
  head(e) { return Math.atan2(this.y[e.to] - this.y[e.from], this.x[e.to] - this.x[e.from]); }
  rev(e) { return this.adj[e.to].find(q => q.to === e.from) || e; }
  exits(e, foot) { return this.adj[e.to].filter(q => q.to !== e.from && q.ok && (foot || !q.foot)); }
  straight(e, l) { const h = this.head(e); return l.reduce((a, b) => Math.abs(wrap(this.head(b) - h)) < Math.abs(wrap(this.head(a) - h)) ? b : a); }
  /** Vòng xoay: đi theo chiều một chiều mà quay lại đúng nút cũ, hình gần tròn */
  ring(e) {
    if (!e.ow || !e.ok) return null;
    const r = [e]; let L = e.len, c = e;
    while (c.to !== e.from) {
      const l = this.exits(c, false).filter(q => q.ow); if (!l.length || L > 450 || r.length > 80) return null;
      let bestE = null, bt = 1.2;
      for (const q of l) { const t = Math.abs(wrap(this.head(q) - this.head(c))); if (t < bt) { bt = t; bestE = q; } }
      if (!bestE) return null; c = bestE; r.push(c); L += c.len;
    }
    if (r.length < 5) return null;
    let X = 0, Y = 0; for (const q of r) { X += this.x[q.from]; Y += this.y[q.from]; } X /= r.length; Y /= r.length;
    const d = r.map(q => Math.hypot(this.x[q.from] - X, this.y[q.from] - Y)), m = d.reduce((a, b) => a + b) / d.length;
    return d.every(v => v > m * .55 && v < m * 1.6) ? r : null;
  }
  /** Hướng của 1 lựa chọn, nhìn xa khoảng 25 m */
  far(path) {
    let c = path[path.length - 1], L = c.len; const f = c.from;
    while (L < 25) { const l = this.exits(c, true); if (l.length !== 1) break; c = l[0]; L += c.len; }
    return { h: Math.atan2(this.y[c.to] - this.y[f], this.x[c.to] - this.x[f]), x: this.x[c.to], y: this.y[c.to] };
  }
  /** Các hướng đi tại cuối đoạn e */
  options(e, { small = true, foot = false } = {}) {
    let hin = this.head(e); const out = [], put = (path, viaRing) => {
      const q = path[path.length - 1], f = this.far(path), rel = wrap(f.h - hin); if (viaRing && Math.abs(rel) > 2.75) return;
      let nm = q.n, L = q.len, c = q; // nhánh ngắn chưa có tên: xem nó dẫn ra đường nào
      while (!nm && L < 160) { const l = this.exits(c, false).filter(z => Math.abs(wrap(this.head(z) - this.head(c))) < .9); if (!l.length) break; c = this.straight(c, l); L += c.len; nm = c.n; }
      out.push({ path, e: q, rel, n: nm, lead: !q.n && !!nm, ring: viaRing, fx: f.x, fy: f.y });
    };
    for (const q of this.exits(e, foot)) {
      const r = this.ring(q);
      if (!r) { put([q], false); continue; }
      for (let i = 0; i < r.length - 1; i++) for (const x of this.exits(r[i], foot)) if (x !== r[i + 1] && !r.some(z => z.to === x.to && z.from === x.from)) put([...r.slice(0, i + 1), x], true);
    }
    const rank = o => (BIG[o.e.c] ? 4 : o.e.c === 'secondary' ? 3 : o.e.c === 'tertiary' ? 2.5 : o.n ? 2 : o.e.c === 'minor' ? 1 : 0);
    let l = small ? out : out.filter(o => rank(o) >= 1 || out.length < 2); if (!l.length) l = out;
    l.forEach(o => o.rank = rank(o));
    const uniq = []; for (const o of l) { const d = uniq.find(u => u.n === o.n && Math.abs(wrap(u.rel - o.rel)) < .35 && u.ring && o.ring); if (!d) uniq.push(o); }
    if (uniq.length > 6) uniq.sort((a, b) => b.rank - a.rank).length = 6;
    return uniq.sort((a, b) => a.rel - b.rel);
  }
}
function clip(ax, ay, bx, by) {
  let t0 = 0, t1 = 1; const dx = bx - ax, dy = by - ay;
  for (const [p, q] of [[-dx, ax], [dx, EXT - ax], [-dy, ay], [dy, EXT - ay]]) {
    if (p === 0) { if (q < 0) return null; } else { const r = q / p; if (p < 0) { if (r > t1) return null; if (r > t0) t0 = r; } else { if (r < t0) return null; if (r < t1) t1 = r; } }
  }
  if (t1 <= t0) return null;
  return { ax: ax + dx * t0, ay: ay + dy * t0, bx: ax + dx * t1, by: ay + dy * t1 };
}
function cross(p, q) {
  const near = (s, x, y) => { const [d, t] = segDist(x, y, s.ax, s.ay, s.bx, s.by); if (d <= TOL && t > 0 && t < 1) { s.t.push(t); return true; } return d <= TOL; };
  let hit = near(p, q.ax, q.ay); hit = near(p, q.bx, q.by) || hit; hit = near(q, p.ax, p.ay) || hit; hit = near(q, p.bx, p.by) || hit; if (hit) return;
  const rx = p.bx - p.ax, ry = p.by - p.ay, sx = q.bx - q.ax, sy = q.by - q.ay, d = rx * sy - ry * sx; if (!d) return;
  const t = ((q.ax - p.ax) * sy - (q.ay - p.ay) * sx) / d, u = ((q.ax - p.ax) * ry - (q.ay - p.ay) * rx) / d;
  if (t > 0 && t < 1 && u > 0 && u < 1) { p.t.push(t); q.t.push(u); }
}
