// Chuyến đạp thử: di chuyển trên mạng đường, chọn hướng ở ngã rẽ, bám lộ trình
import { toLL, wrap, clamp, mpu } from './geo.js';
import { step, kcal, autoGear, EFF } from './phys.js';
import { slope } from './terrain.js';
import { headwind, spanAt } from './route.js';
export class Ride {
  constructor(net, cfg) {
    Object.assign(this, { net, route: null, wx: null, mult: 1, eff: 1, auto: true, on: false, brake: false, gear: 2, v: 0, walk: false, cad: 0, d: 0, q: [], jun: null, t: 0, mt: 0, dist: 0, kcal: 0, max: 0, up: 0, g: 0, ele: null, pts: [], roads: [], s: 0, off: 0, turned: false, done: false, start: Date.now(), crank: 0, visited: new Set(), trail: [], goal0: null, ev: () => { } }, cfg);
  }
  place(x, y, h = null) {
    const al = h !== null && this.net.nearest(x, y, 12, h, true), fit = al && (Math.abs(wrap(this.net.head(al.e) - h)) < Math.PI / 2 ? al.e : this.net.rev(al.e)).ok;
    if (this.route && h !== null && !fit) { // lộ trình bắt đầu ở chỗ bản đồ thiếu đường
      const N = this.net, q = this.route.at(12), i = N.x.length; N.x.push(x, q.x); N.y.push(y, q.y); N.adj.push([], []);
      const e = { from: i, to: i + 1, c: 'minor', foot: false, unp: false, n: '', ok: true, ow: false, len: 12 }; N.adj[i].push(e); N.adj[i + 1].push({ ...e, from: i + 1, to: i });
      this.e = e; this.d = 0; this.q = []; this.jun = null; this.first(); this.look(); this.record(true); return true;
    }
    const n = (h !== null && this.net.nearest(x, y, 12, h, true)) || this.net.nearest(x, y, 600, null, !!this.route); if (!n) return false;
    this.e = n.e; let t = n.t; if (!n.e.ok || (h !== null && Math.abs(wrap(this.net.head(n.e) - h)) > Math.PI / 2 && this.net.rev(n.e).ok)) { this.e = this.net.rev(n.e); t = 1 - t; }
    this.d = this.e.len * t; this.q = []; this.jun = null; this.first(); this.look(); this.record(true); return true;
  }
  first() { const p = this.pos(); this.p0 = [p.x, p.y]; }
  pos() { const { net, e } = this, u = clamp(this.d / e.len, 0, 1); return { x: net.x[e.from] + (net.x[e.to] - net.x[e.from]) * u, y: net.y[e.from] + (net.y[e.to] - net.y[e.from]) * u, h: net.head(e) }; }
  /** Hướng nhìn mượt: ngắm điểm phía trước khoảng 18 m */
  view(ahead = 18) {
    const p = this.pos(); let L = this.e.len - this.d, c = this.e, i = 0; while (L < ahead && this.q[i]) { c = this.q[i++]; L += c.len; }
    const u = clamp(1 - (L - ahead) / c.len, 0, 1), n = this.net, x = n.x[c.from] + (n.x[c.to] - n.x[c.from]) * u, y = n.y[c.from] + (n.y[c.to] - n.y[c.from]) * u;
    const dx = x - p.x, dy = y - p.y; return { ...p, h: Math.hypot(dx, dy) > 3 ? Math.atan2(dy, dx) : p.h };
  }
  look() {
    const LA = Math.max(110, this.v * this.mult * 7); let L = this.e.len - this.d; for (const q of this.q) L += q.len;
    if (this.jun && this.jun.k === 'n') { this.jun.dist = L; return; }
    this.jun = null;
    for (let n = 0; n < 400; n++) {
      const c = this.q[this.q.length - 1] || this.e, x = this.net.x[c.to], y = this.net.y[c.to];
      if (![[3, 3], [-3, 3], [3, -3], [-3, -3]].every(([a, b]) => this.net.ready(x + a, y + b))) { this.jun = { k: 'load', dist: L }; return; }
      if (L > LA) return;
      let l = this.net.options(c, { small: this.mult < 5, foot: c.foot || !!this.route }), best = null;
      if (this.route && this.off < 1) {
        const s0 = Math.max(this.route.near(x, y, Math.max(this.s - 20, this.turned ? this.route.turn || 0 : 0), this.s + L + 60).s, this.s); let bd = 28;
        for (const o of this.net.options(c, { small: true, foot: true })) { let len = 30; for (const z of o.path) len += z.len; const r = this.route.near(o.fx, o.fy, s0, s0 + len + 60); if (r.d < bd && r.s > s0 + 3) { bd = r.d; best = o; } }
        if (!best && s0 < this.goal() - 20) best = this.ghost(c, s0);
        if (best) { const m = l.find(o => o.e === best.e); if (m) best = m; else l.push(best); }
        const s = l.filter(o => !o.e.foot || o === best); if (s.length) l = s; l.sort((a, b) => a.rel - b.rel);
      }
      if (!l.length) { this.jun = { k: 'dead', dist: L }; return; }
      if (l.length === 1) { for (const q of l[0].path) { this.q.push(q); L += q.len; } continue; }
      let sel = l.indexOf(best); if (sel < 0) { let b = 9; l.forEach((o, i) => { const a = Math.abs(o.rel) - (o.n && o.n === c.n ? .7 : 0) + (o.e.c === 'service' || o.e.foot ? .4 : 0); if (a < b) { b = a; sel = i; } }); }
      this.jun = { k: 'n', dist: L, l, sel, best: l.indexOf(best), ring: l.some(o => o.ring), node: c.to }; this.ev('junction', this.jun); return;
    }
  }
  goal() { return this.route.turn && !this.turned ? this.route.turn : this.route.len; }
  /** Bản đồ thiếu đoạn nối mà lộ trình có đi qua: dựng tạm đoạn đó từ chính lộ trình */
  ghost(c, s0) {
    const R = this.route, N = this.net, end = this.goal(), pts = []; let hit = null, s = s0 + 12;
    for (; s < Math.min(end, s0 + 400); s += 12) {
      const q = R.at(s); pts.push([q.x, q.y]); if (s < s0 + 20) continue; const n = N.nearest(q.x, q.y, 9, q.h, true); if (!n) continue;
      const e = Math.abs(wrap(N.head(n.e) - q.h)) < Math.PI / 2 ? n.e : N.rev(n.e); if (e.ok && e.to !== c.to && e.to !== c.from) { hit = e; break; }
    }
    if (!pts.length) return null; let a = c.to; const path = [], add = (b, o = {}) => {
      const len = Math.max(.5, Math.hypot(N.x[b] - N.x[a], N.y[b] - N.y[a]) * mpu(N.y[a])), e = { from: a, to: b, c: 'minor', foot: false, unp: false, n: hit ? hit.n : '', ok: true, ow: false, len, ...o };
      path.push(e); if (a !== c.to) N.adj[a].push(e); if (!hit || b !== hit.to) N.adj[b].push({ ...e, from: b, to: a }); a = b;
    };
    for (const [x, y] of pts) { N.x.push(x); N.y.push(y); N.adj.push([]); add(N.x.length - 1); } if (hit) add(hit.to);
    const q = R.at(Math.min(end, s0 + 28)), rel = wrap(Math.atan2(q.y - N.y[c.to], q.x - N.x[c.to]) - N.head(c)); if (Math.abs(rel) > 2.5 && this.dev) return null; return { path, e: path[path.length - 1], rel, n: hit ? hit.n : '', fx: q.x, fy: q.y, rank: 2 };
  }
  choose(i) { if (this.jun && this.jun.k === 'n') { this.jun.sel = i; this.jun.user = true; } }
  uturn() { const r = this.net.rev(this.e); this.d = this.e.len - this.d; this.e = r; this.q = []; this.jun = null; this.v = Math.min(this.v, 1.5); this.look(); this.ev('jundone'); }
  env() { const u = this.unp(); return { unp: u, wind: headwind(this.wx, this.net.head(this.e)) }; }
  unp() { return this.route && this.off < 1 ? !!(spanAt(this.route.r, this.s) || {}).unp || this.e.unp : this.e.unp; }
  tick(dt) {
    if (this.done) return; let T = dt * this.mult; const n = Math.max(1, Math.ceil(T / .12)), h = T / n;
    const p = this.pos(), sl = slope(p.x, p.y, p.h); if (sl) { const k = Math.min(1, dt * 2 * Math.sqrt(this.mult)); this.g += (clamp(sl.g, -.14, .14) - this.g) * k; if (this.ele === null) { this.ele = this.ref = sl.e; } this.ele += (sl.e - this.ele) * k; if (this.ele - this.ref > 5) { this.up += this.ele - this.ref; this.ref = this.ele; } else if (this.ele < this.ref - 5) this.ref = this.ele; }
    const E = this.env();
    for (let i = 0; i < n; i++) {
      if (this.auto && !this.walk) { this.gt = (this.gt || 0) - h; if (this.gt <= 0) { const g = autoGear(this.gear, this.v, this.g, EFF[this.eff].w); if (g !== this.gear) { this.gear = g; this.gt = .7; } } }
      let cap = this.e.foot ? 4 : 99; const j = this.jun; if (j && j.dist < 35 && (j.k !== 'n' || Math.abs(j.l[j.sel].rel) > .8)) cap = j.k === 'n' ? 4.2 : Math.max(1.2, j.dist * .25);
      const r = step(this, h, { on: this.on, brake: this.brake, grade: this.g, unp: E.unp, wind: E.wind, watt: EFF[this.eff].w, kg: this.kg, cap });
      this.t += h; if (this.v > .2) this.mt += h; if (this.v > .2 || this.on) this.kcal += kcal(r.mech, this.cad, h, this.kg); this.crank += this.cad / 60 * h / this.mult * 6.283; this.max = Math.max(this.max, this.v);
      this.move(this.v * h); if (this.done) return;
    }
    this.look(); this.track();
  }
  move(m) {
    this.dist += m; this.d += m; if (this.jun) this.jun.dist -= m;
    while (this.d >= this.e.len) {
      if (!this.q.length) {
        if (this.jun && this.jun.k === 'n') { const j = this.jun, o = j.l[j.sel]; if (j.best >= 0) this.dev = j.sel !== j.best; this.q.push(...o.path); this.jun = null; this.ev('jundone', o); }
        else { this.jun = null; this.look(); if (!this.q.length && !(this.jun && this.jun.k === 'n')) { const back = this.d - this.e.len; this.dist -= back; this.d = this.e.len; this.v = 0; this.ev(this.jun && this.jun.k === 'load' ? 'load' : 'dead'); return; } if (!this.q.length) continue; }
      }
      this.d -= this.e.len; this.e = this.q.shift(); this.enter();
    }
    this.record();
  }
  /** Ghi các nút đã qua, bỏ những vòng lặp, để về lại đúng đường cũ */
  enter() { const n = this.e.from, i = this.trail.indexOf(n); if (i >= 0) this.trail.length = i; this.trail.push(n); }
  oldWay() { const N = this.net, p = this.pos(), l = [[p.x, p.y]]; for (let i = this.trail.length - 1; i >= 0; i--) l.push([N.x[this.trail[i]], N.y[this.trail[i]]]); l.push(this.p0); return l.filter((q, i) => !i || Math.hypot(q[0] - l[i - 1][0], q[1] - l[i - 1][1]) > 1); }
  /** Đổi sang lộ trình mới (r: kết quả make), quay đầu nếu cần */
  follow(line, r) {
    this.route = Object.assign(line, { turn: r.turn || 0, r }); this.s = 0; this.off = 0; this.warned = false; this.dev = false; this.jun = null; this.q = []; if (!r.turn) this.turned = false;
    if (Math.abs(wrap(this.pos().h - line.at(Math.min(20, line.len)).h)) > 2) this.uturn(); else this.look();
  }
  reached() { const g = this.goal0; return !!g && (g.k === 'kcal' ? this.kcal >= g.v : this.t >= g.v * 60); }
  record(f) {
    const p = this.pos(); if (!f && this.t - this.lt < 6 && this.dist - this.ld < 30) return; const ll = toLL(p.x, p.y), nm = this.e.n || '';
    const L = this.roads[this.roads.length - 1], m = this.dist - (this.ld || 0); if (L && L.n === nm) L.m += m; else this.roads.push({ n: nm, m });
    this.lt = this.t; this.ld = this.dist; this.pts.push({ a: +ll[1].toFixed(6), o: +ll[0].toFixed(6), e: this.ele === null ? null : Math.round(this.ele * 10) / 10, s: +this.v.toFixed(2), t: Math.round(this.start + this.t * 1000) });
    this.visited.add(`${Math.floor(p.x / 4096)}/${Math.floor(p.y / 4096)}`);
  }
  track() {
    const R = this.route; if (!R) return; const p = this.pos(), T = R.turn || R.len, lo = this.turned ? T : 0, hi = this.turned ? R.len : T;
    const n = R.near(p.x, p.y, Math.max(lo, this.s - 60), Math.min(hi, this.s + 160 + this.v * this.mult));
    if (n.d < 40) { this.s = n.s; if (this.off) { this.off = 0; this.warned = false; this.dev = false; this.jun = null; this.ev('backon'); } }
    else { this.off += 1; if (this.off > 12 && !this.warned) { const w = R.near(p.x, p.y, lo, hi); if (w.d < 40) { this.s = w.s; this.off = 0; this.jun = null; } else { this.warned = true; this.ev('off'); } } }
    if (!this.turned && R.turn && this.s >= T - 14 && !this.off) { this.turned = true; this.s = T; const h = R.at(Math.min(T + 30, R.len)).h; this.ev('turn'); if (Math.abs(wrap(p.h - h)) > 2) this.uturn(); else this.jun = null; }
    if (this.s >= R.len - 14 && (this.turned || !R.turn) && !this.off) { this.done = true; this.record(true); this.ev('end'); }
  }
  // Cùng kiểu dữ liệu với Ride.toJson của app Hành Trình (id, mode, start, dist, max, elev, kcal, moving, elapsed, pts a/o/e/s/t).
  // dapthu = true: khi ghép phải tách riêng, không cộng vào số km đạp thật.
  json() {
    const e0 = (this.pts.find(p => p.e !== null) || { e: 0 }).e; for (const p of this.pts) if (p.e === null) p.e = e0;
    return { id: String(this.start), kind: 'ride', dapthu: true, mode: 0, start: this.start, dist: this.dist, max: this.max * 3.6, elev: this.up, kcal: this.kcal, moving: Math.round(this.mt), elapsed: Math.round(this.t), pts: this.pts, roads: this.roads.filter(r => r.m > 30) };
  }
}
