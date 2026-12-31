// Toạ độ "wu": ô bản đồ mức 14, mỗi ô 4096 đơn vị (khoảng 0,58 m ở Việt Nam)
export const EXT = 4096, Z = 14, W = 2 ** Z * EXT, CIRC = 40075016.686, RAD = Math.PI / 180;
export const toWu = (lon, lat) => { const r = lat * RAD; return [(lon + 180) / 360 * W, (1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2 * W]; };
export const toLL = (x, y) => [x / W * 360 - 180, Math.atan(Math.sinh(Math.PI * (1 - 2 * y / W))) / RAD];
export const mpu = y => CIRC / W / Math.cosh(Math.PI * (1 - 2 * y / W)); // mét trên 1 đơn vị
export const clamp = (v, a, b) => v < a ? a : v > b ? b : v;
export const wrap = a => { a = (a + Math.PI) % (2 * Math.PI); if (a < 0) a += 2 * Math.PI; return a - Math.PI; };
export function distLL(a, b) {
  const dx = (b[0] - a[0]) * RAD * Math.cos((a[1] + b[1]) / 2 * RAD), dy = (b[1] - a[1]) * RAD;
  return Math.hypot(dx, dy) * 6371008.8;
}
/** Khoảng cách từ điểm tới đoạn thẳng; trả về [khoảng cách, vị trí 0..1] */
export function segDist(x, y, ax, ay, bx, by) {
  const vx = bx - ax, vy = by - ay, l = vx * vx + vy * vy, t = l ? clamp(((x - ax) * vx + (y - ay) * vy) / l, 0, 1) : 0;
  return [Math.hypot(x - ax - vx * t, y - ay - vy * t), t];
}
/** Đường gấp khúc theo mét, tra vị trí theo quãng đường và tìm điểm gần nhất */
export class Line {
  constructor(lls) {
    this.ll = lls; this.p = lls.map(q => toWu(q[0], q[1])); this.s = [0];
    this.k = lls.length ? mpu(this.p[0][1]) : 1;
    for (let i = 1; i < lls.length; i++) this.s.push(this.s[i - 1] + distLL(lls[i - 1], lls[i]));
    this.len = this.s[this.s.length - 1] || 0;
  }
  idx(s) { let a = 0, b = this.s.length - 1; while (b - a > 1) { const m = (a + b) >> 1; this.s[m] <= s ? a = m : b = m; } return a; }
  at(s) {
    s = clamp(s, 0, this.len); const i = this.idx(s), j = Math.min(i + 1, this.p.length - 1), d = this.s[j] - this.s[i] || 1, u = (s - this.s[i]) / d;
    const a = this.p[i], b = this.p[j]; return { x: a[0] + (b[0] - a[0]) * u, y: a[1] + (b[1] - a[1]) * u, h: Math.atan2(b[1] - a[1], b[0] - a[0]), i, u };
  }
  near(x, y, s0 = 0, s1 = this.len) {
    let best = { d: 1e9, s: s0 };
    for (let i = this.idx(Math.max(0, s0)); i < this.p.length - 1 && this.s[i] <= s1; i++) {
      const a = this.p[i], b = this.p[i + 1], [d, t] = segDist(x, y, a[0], a[1], b[0], b[1]);
      if (d < best.d) best = { d, s: this.s[i] + (this.s[i + 1] - this.s[i]) * t };
    }
    best.d *= this.k; return best;
  }
}
