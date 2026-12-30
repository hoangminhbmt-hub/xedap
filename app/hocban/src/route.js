// Tìm đường (BRouter), thời tiết và bụi mịn (Open-Meteo)
import { Line, wrap } from './geo.js';
import { profile, climb } from './phys.js';
// Máy chủ BRouter miễn phí, dùng chung: chỉ hỏi từng câu một, bận thì chờ rồi hỏi lại
let turnQ = Promise.resolve();
export function brouter(...a) {
  const p = turnQ.then(async () => { for (let n = 0; ; n++) { try { return await ask(...a); } catch (e) { if (!e.busy || n >= 3) throw e; await new Promise(r => setTimeout(r, 1500 * (n + 1))); } } });
  turnQ = p.catch(() => { }); return p;
}
async function ask(a, b, prof, alt = 0) {
  const u = `https://brouter.de/brouter?lonlats=${a.map(v => v.toFixed(6))}|${b.map(v => v.toFixed(6))}&profile=${prof}&alternativeidx=${alt}&format=geojson`;
  let r; try { r = await fetch(u); } catch (e) { throw new Error('Không gọi được máy chủ tìm đường. Kiểm tra mạng rồi thử lại.'); }
  const t = await r.text(); let j; try { j = JSON.parse(t); } catch (e) { if (/not mapped/.test(t)) throw new Error('Có điểm nằm quá xa đường đi. Hãy chọn điểm sát đường hơn.'); throw Object.assign(new Error('Máy chủ tìm đường đang bận hoặc quãng đường quá dài. Chờ một phút rồi thử lại.'), { busy: /watchdog|busy|timeout/i.test(t) || r.status >= 500 }); }
  const f = j.features[0], co = f.geometry.coordinates, line = new Line(co.map(c => [c[0], c[1]])); let last = 0; const ele = co.map(c => last = c[2] ?? last);
  const m = f.properties.messages || [], hd = m[0] || [], iD = hd.indexOf('Distance'), iT = hd.indexOf('WayTags'), spans = []; let s = 0;
  for (const q of m.slice(1)) { const d = +q[iD], g = q[iT], hw = (/highway=(\w+)/.exec(g) || [])[1] || ''; spans.push({ a: s, b: s += d, hw: hw.replace('_link', ''), unp: /surface=(unpaved|dirt|ground|gravel|earth|mud|sand|compacted|fine_gravel)/.test(g) || (hw === 'track' && !/surface=(asphalt|concrete|paved)/.test(g)) }); }
  const k = s ? line.len / s : 1; for (const q of spans) { q.a *= k; q.b *= k; }
  return make(line, ele, spans);
}
export function make(line, ele, spans) {
  const prof = profile(line, ele), big = spans.filter(q => isBig(q.hw)).reduce((t, q) => t + q.b - q.a, 0);
  return { line, ele, spans, prof, up: climb(prof), big };
}
export const isBig = h => h === 'trunk' || h === 'primary' || h === 'motorway';
export const reverse = r => make(new Line([...r.line.ll].reverse()), [...r.ele].reverse(), r.spans.map(q => ({ ...q, a: r.line.len - q.b, b: r.line.len - q.a })).reverse());
export function join(a, b) {
  if (!b) return a; const L = a.line.len, line = new Line([...a.line.ll, ...b.line.ll]), off = line.len - b.line.len;
  return { ...make(line, [...a.ele, ...b.ele], [...a.spans, ...b.spans.map(q => ({ ...q, a: q.a + off, b: q.b + off }))]), turn: L };
}
export const spanAt = (r, s) => r.spans.find(q => s <= q.b) || r.spans[r.spans.length - 1];
/** Dự báo theo giờ tại nhiều điểm. Trả về hàm at(điểm, thời gian ms) */
export async function weather(pts, from, to) {
  const day = t => new Date(t + 7 * 3600e3).toISOString().slice(0, 10), q = `latitude=${pts.map(p => p[1].toFixed(3))}&longitude=${pts.map(p => p[0].toFixed(3))}&timezone=Asia%2FBangkok&timeformat=unixtime&start_date=${day(from)}&end_date=${day(to)}`;
  const get = async u => { const r = await fetch(u), j = await r.json(); if (!r.ok) throw new Error(j.reason || r.status); return Array.isArray(j) ? j : [j]; };
  const [w, a] = await Promise.all([get('https://api.open-meteo.com/v1/forecast?' + q + '&hourly=temperature_2m,precipitation_probability,precipitation,wind_speed_10m,wind_gusts_10m,wind_direction_10m'), get('https://air-quality-api.open-meteo.com/v1/air-quality?' + q + '&hourly=pm2_5').catch(() => null)]);
  const pick = (h, k, t) => { const i = h.time.findIndex(v => v * 1000 > t - 1800e3); return i < 0 ? null : h[k][i] ?? null; };
  return (i, t) => {
    const h = w[Math.min(i, w.length - 1)].hourly;
    return { temp: pick(h, 'temperature_2m', t), prob: pick(h, 'precipitation_probability', t), mm: pick(h, 'precipitation', t), wind: pick(h, 'wind_speed_10m', t), gust: pick(h, 'wind_gusts_10m', t), dir: pick(h, 'wind_direction_10m', t), pm: a ? pick(a[Math.min(i, a.length - 1)].hourly, 'pm2_5', t) : null };
  };
}
/** Gió ngược (m/s, dương là ngược) khi đi theo hướng h (rad, trục x đông, y nam). Giảm còn 60 % vì sát mặt đất */
export const headwind = (w, h) => { if (!w || w.wind == null || w.dir == null) return 0; const from = (w.dir - 90) * Math.PI / 180; return Math.cos(wrap(from - h)) * w.wind / 3.6 * .6; };
export const rush = d => { const t = d.getHours() + d.getMinutes() / 60, wd = d.getDay(); return wd > 0 && wd < 7 && ((t >= 6.5 && t < 8) || (t >= 16.5 && t < 18.5)); };
