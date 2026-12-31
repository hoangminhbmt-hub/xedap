// Mô phỏng sức đạp: cân nặng, dốc, gió, mặt đường, số xe, calo
import { clamp } from './geo.js';
export const GEARS = [2.2, 2.8, 3.4, 4.1, 4.9, 5.7, 6.6, 7.6]; // mét đi được mỗi vòng bàn đạp
export const EFF = [{ n: 'Nhẹ', w: 65 }, { n: 'Vừa', w: 105 }, { n: 'Gắng sức', w: 165 }];
const G = 9.81, RHO = 1.12, CDA = .5, MAXV = 11.5;
const crr = unp => unp ? .02 : .008;
export const drag = (v, wind) => { const a = v + wind; return .5 * RHO * CDA * a * Math.abs(a); };
/** Lực đạp ra bánh sau theo số và tốc độ */
export function pedal(v, gear, watt) {
  const dev = GEARS[gear], cad = v / dev * 60; let F = Math.min(watt / Math.max(v, .3), 2 * watt / dev);
  if (cad > 95) F *= clamp((125 - cad) / 30, 0, 1); return { F, cad };
}
export function autoGear(gear, v, grade, watt) {
  const cad = v / GEARS[gear] * 60;
  if (cad > 88 && gear < 7 && v / GEARS[gear + 1] * 60 > 62) return gear + 1;
  if ((cad < 58 || (grade > .04 && cad < 66)) && gear > 0) return gear - 1; return gear;
}
/** 1 bước mô phỏng. s: {v, gear, walk, low}; trả về công suất cơ học */
export function step(s, dt, o) {
  const m = o.kg + 14, gF = m * G * Math.sin(Math.atan(o.grade)), rF = m * G * crr(o.unp);
  if (s.walk) {
    if (!o.on || o.grade < .03 || pedal(1.4, 0, o.watt).F > gF + rF + 4) { s.walk = false; s.low = 0; }
    else { s.v += (1.1 - s.v) * Math.min(1, dt * 3); s.cad = 0; return { mech: m * G * o.grade * s.v * .6 + 45, F: 0 }; }
  }
  const p = o.on && !o.brake ? pedal(s.v, s.gear, o.watt) : { F: 0, cad: 0 };
  let a = (p.F - gF - rF * Math.min(1, s.v / .3) - drag(s.v, s.v > .3 ? o.wind || 0 : 0)) / (m + 1);
  if (o.brake) a -= 3.2; const cap = Math.min(MAXV, o.cap || 99); if (s.v > cap) a = Math.min(a, -2);
  s.v = Math.max(0, s.v + a * dt); s.cad = p.F ? p.cad : 0;
  if (o.on && !o.brake && s.v < .9) { s.low = (s.low || 0) + dt; if (s.low > 4 && s.gear === 0 && o.grade > .03) s.walk = true; } else s.low = 0;
  return { mech: p.F * s.v, F: p.F };
}
/** Calo cơ thể đốt: hiệu suất đạp khoảng 23 %, guồng chân quá chậm thì kém hơn; cộng phần nền */
export const kcal = (mech, cad, dt, kg) => (mech / (cad && cad < 50 ? .2 : .23) + 1.15 * kg) * dt / 4184;
/** Ước tính cả lộ trình. prof: [{s,e}], unpAt(s), windAt(s,tSec) */
export function estimate(prof, { kg, watt, unpAt = () => false, windAt = () => 0 }) {
  let t = 0, k = 0; const at = [0];
  for (let i = 1; i < prof.length; i++) {
    const d = prof[i].s - prof[i - 1].s || .01, g = clamp((prof[i].e - prof[i - 1].e) / d, -.18, .18), m = kg + 14, unp = unpAt(prof[i].s), w = windAt(prof[i].s, t);
    const res = v => m * G * (g + crr(unp)) + drag(v, w); let a = .3, b = MAXV;
    for (let n = 0; n < 24; n++) { const v = (a + b) / 2; res(v) * v < watt ? a = v : b = v; }
    let v = a, mech = Math.max(0, res(v) * v); if (v < 1.4) { v = 1.1; mech = m * G * Math.max(0, g) * v * .6 + 45; } if (unp) v = Math.min(v, 5.5);
    const dt = d / v * 1.05; t += dt; k += kcal(Math.min(mech, watt), 70, dt, kg); at.push(t);
  }
  return { t, kcal: k, at };
}
/** Làm mượt độ cao và chia đều bước */
export function profile(line, ele, stepM = 60, win = 160) {
  const raw = s => { const p = line.at(s), a = ele[p.i], b = ele[Math.min(p.i + 1, ele.length - 1)]; return a + (b - a) * p.u; }, out = [];
  const n = Math.max(2, Math.ceil(line.len / stepM));
  for (let i = 0; i <= n; i++) { const s = line.len * i / n; let t = 0, c = 0; for (let q = -win; q <= win; q += 40) { const z = s + q; if (z < 0 || z > line.len) continue; const w = 1 - Math.abs(q) / (win + 40); t += raw(z) * w; c += w; } out.push({ s, e: t / c }); }
  return out;
}
export function climb(prof, st = 5) { let r = prof.length ? prof[0].e : 0, g = 0; for (const p of prof) { if (p.e - r > st) { g += p.e - r; r = p.e; } else if (p.e < r - st) r = p.e; } return g; }
