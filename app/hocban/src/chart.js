// Biểu đồ độ dốc: 1 chuỗi, chạm để xem từng km
const NS = 'http://www.w3.org/2000/svg', el = (n, a, t) => { const e = document.createElementNS(NS, n); for (const k in a) e.setAttribute(k, a[k]); if (t) e.textContent = t; return e; };
export const vn = (v, d = 1) => v.toFixed(d).replace('.', ',');
export function chart(box, prof, turn, onAt) {
  const W = box.clientWidth || 340, H = 170, L = 50, R = 8, T = 20, B = 22, len = prof[prof.length - 1].s; let lo = Math.min(...prof.map(p => p.e)), hi = Math.max(...prof.map(p => p.e));
  const pad = Math.max(10, (60 - (hi - lo)) / 2); lo -= pad; hi += pad; const st = [10, 20, 50, 100, 200, 500, 1000].find(s => (hi - lo) / s <= 4) || 1000; lo = Math.floor(lo / st) * st; hi = Math.ceil(hi / st) * st;
  const X = s => L + s / len * (W - L - R), Y = e => T + (hi - e) / (hi - lo) * (H - T - B), S = el('svg', { viewBox: `0 0 ${W} ${H}`, height: H, class: 'ch', role: 'img', 'aria-label': 'Biểu đồ độ cao dọc đường' });
  for (let v = lo; v <= hi; v += st) { S.append(el('line', { x1: L, x2: W - R, y1: Y(v), y2: Y(v), stroke: '#e7e7e7' }), el('text', { x: L - 6, y: Y(v) + 4, 'text-anchor': 'end', 'font-size': 12, fill: '#4c5f58' }, v + (v + st > hi ? ' m' : ''))); }
  const ks = [1, 2, 5, 10, 20, 50, 100].find(k => len / 1000 / k <= 5) || 200; for (let k = 0; k * 1000 <= len; k += ks) S.append(el('text', { x: X(k * 1000), y: H - 5, 'text-anchor': k ? 'middle' : 'start', 'font-size': 12, fill: '#4c5f58' }, k ? k + '' : 'km 0'));
  const d = prof.map((p, i) => (i ? 'L' : 'M') + X(p.s).toFixed(1) + ' ' + Y(p.e).toFixed(1)).join('');
  S.append(el('path', { d: d + `L${X(len)} ${Y(lo)}L${L} ${Y(lo)}Z`, fill: '#257de0', opacity: .1 }), el('path', { d, fill: 'none', stroke: '#257de0', 'stroke-width': 2, 'stroke-linejoin': 'round', 'stroke-linecap': 'round' }));
  if (turn) { const x = X(turn); S.append(el('line', { x1: x, x2: x, y1: T, y2: H - B, stroke: '#4c5f58', 'stroke-width': 1.5, 'stroke-dasharray': '6 4' }), el('text', { x, y: 13, 'text-anchor': 'middle', 'font-size': 12, fill: '#12251f' }, 'Điểm đến')); }
  const c = el('line', { y1: T, y2: H - B, stroke: '#12251f', 'stroke-width': 1, visibility: 'hidden' }), o = el('circle', { r: 5, fill: '#257de0', stroke: '#fff', 'stroke-width': 2, visibility: 'hidden' }); S.append(c, o);
  const tip = document.createElement('div'); tip.className = 'tip'; tip.textContent = 'Chạm vào biểu đồ để xem từng đoạn';
  const mv = ev => {
    const r = S.getBoundingClientRect(), s = Math.max(0, Math.min(1, ((ev.clientX - r.left) / r.width * W - L) / (W - L - R))) * len, i = Math.min(prof.length - 2, Math.max(1, Math.round(s / len * (prof.length - 1)))), p = prof[i], g = (prof[i + 1].e - prof[i - 1].e) / (prof[i + 1].s - prof[i - 1].s) * 100;
    for (const [k, v] of [['x1', X(p.s)], ['x2', X(p.s)], ['visibility', 'visible']]) c.setAttribute(k, v); for (const [k, v] of [['cx', X(p.s)], ['cy', Y(p.e)], ['visibility', 'visible']]) o.setAttribute(k, v);
    tip.textContent = `Km ${vn(p.s / 1000)}, cao ${Math.round(p.e)} m, ${Math.abs(g) < .7 ? 'gần như bằng phẳng' : (g > 0 ? 'lên dốc ' : 'xuống dốc ') + vn(Math.abs(g)) + ' %'}`; onAt && onAt(p.s);
  };
  S.addEventListener('pointerdown', mv); S.addEventListener('pointermove', mv); box.replaceChildren(tip, S);
}
