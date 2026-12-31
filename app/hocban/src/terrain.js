import { EXT, mpu } from './geo.js';
import { tile } from './store.js';
const M = new Map(), SZ = 256, K = SZ / (EXT * 4); // ô độ cao mức 12
export const eKey = (x, y) => `e/12/${Math.floor(x / EXT / 4)}/${Math.floor(y / EXT / 4)}`;
export function loadElev(x, y) {
  const k = eKey(x, y), o = M.get(k); if (o && !(o.err && Date.now() - o.err > 8000)) return o.p; const n = {}; M.set(k, n);
  n.p = tile(k).then(async b => {
    const im = await createImageBitmap(new Blob([b], { type: 'image/png' }), { colorSpaceConversion: 'none', premultiplyAlpha: 'none' });
    const c = document.createElement('canvas'); c.width = c.height = SZ; const g = c.getContext('2d', { willReadFrequently: true }); g.drawImage(im, 0, 0);
    const d = g.getImageData(0, 0, SZ, SZ).data, a = new Float32Array(SZ * SZ); for (let i = 0; i < a.length; i++) a[i] = d[i * 4] * 256 + d[i * 4 + 1] + d[i * 4 + 2] / 256 - 32768; n.a = a;
  }).catch(() => { n.err = Date.now(); }); return n.p;
}
function px(gx, gy) { const o = M.get(`e/12/${Math.floor(gx / SZ)}/${Math.floor(gy / SZ)}`); return o && o.a ? o.a[(gy % SZ) * SZ + gx % SZ] : null; }
export function elev(x, y) {
  const fx = x * K - .5, fy = y * K - .5, ix = Math.floor(fx), iy = Math.floor(fy), u = fx - ix, v = fy - iy;
  const a = px(ix, iy), b = px(ix + 1, iy), c = px(ix, iy + 1), d = px(ix + 1, iy + 1); if (a === null || b === null || c === null || d === null) { loadElev(x, y); return null; }
  return (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v;
}
/** Độ cao làm mượt quanh điểm và độ dốc theo hướng h */
export function slope(x, y, h) {
  const k = 1 / mpu(y), D = 90, s = q => { let t = 0; for (const [i, j] of [[0, 0], [35, 0], [-35, 0], [0, 35], [0, -35]]) { const e = elev(x + (Math.cos(h) * q + i) * k, y + (Math.sin(h) * q + j) * k); if (e === null) return null; t += e; } return t / 5; };
  const a = s(-D), b = s(D), m = s(0); return a === null || b === null ? null : { e: m, g: (b - a) / (2 * D) };
}
