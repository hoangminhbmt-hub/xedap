import * as SunCalc from 'suncalc';
import { createMap, line, fc } from './map.js';
import { RoadNet, BIG } from './roads.js';
import { Ride } from './ride.js';
import { Line, toWu, toLL, distLL, clamp, wrap, mpu } from './geo.js';
import { P, bare, search } from './places.js';
import { trips, tile, pinTiles } from './store.js';
import { brouter, reverse, join, make, isBig, spanAt, weather, headwind, rush } from './route.js';
import { estimate, EFF, GEARS } from './phys.js';
import { loadElev, eKey, elev } from './terrain.js';
import { chart, vn } from './chart.js';
// Bổ sung hàm còn thiếu trên nhân web cũ (Android chưa cập nhật)
for (const C of [Array, String, Uint8Array, Float32Array]) if (!C.prototype.at) Object.defineProperty(C.prototype, 'at', { value(i) { return this[i < 0 ? this.length + i : i]; }, writable: true, configurable: true });
for (const C of [Element, Document, DocumentFragment]) if (!C.prototype.replaceChildren) C.prototype.replaceChildren = function (...a) { while (this.firstChild) this.removeChild(this.firstChild); this.append(...a); };
const May = window.MayAndroid, ui = document.getElementById('ui'), $ = (q, r = ui) => r.querySelector(q);
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => '&#' + c.charCodeAt(0) + ';');
const cfg = Object.assign({ city: ['Buôn Ma Thuột', 108.0436, 12.679, 'Đắk Lắk'], tinh: 'Đắk Lắk', kg: 65, eff: 1, auto: true, say: true }, JSON.parse(localStorage.getItem('caidat') || '{}'));
/* Khi nằm trong app Hành Trình: địa chỉ có ?hanhtrinh=1&kg=..&mo=luu */
const Q = new URLSearchParams(location.search), HT = Q.has('hanhtrinh') && !!May, CHI_LUU = HT && Q.get('mo') === 'luu'; if (HT && +Q.get('kg') > 0) cfg.kg = clamp(+Q.get('kg'), 30, 150);
const keep = () => localStorage.setItem('caidat', JSON.stringify(cfg));
const km = m => vn(m / 1000, m < 99950 ? 1 : 0) + ' km', hm = d => d.toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit', hour12: false }), day = d => d.toLocaleDateString('vi-VN', { weekday: 'long', day: 'numeric', month: 'numeric', year: 'numeric' });
const dur = s => { const m = Math.round(s / 60); return m < 60 ? m + ' phút' : Math.floor(m / 60) + ' giờ' + (m % 60 ? ' ' + String(m % 60).padStart(2, '0') + ' phút' : ''); };
const clock = s => { s = Math.floor(s); const h = Math.floor(s / 3600), p = v => String(v).padStart(2, '0'); return (h ? h + ':' : '') + p(Math.floor(s / 60) % 60) + ':' + p(s % 60); };
let tt; const toast = (t, ms = 2400) => { const e = document.getElementById('toast'); e.textContent = t; e.classList.add('on'); clearTimeout(tt); tt = setTimeout(() => e.classList.remove('on'), ms); };
const buzz = n => May ? May.rung(n) : navigator.vibrate && navigator.vibrate(n), say = t => { if (cfg.say && May) May.noi(t); };
const map = createMap([cfg.city[1], cfg.city[2]]), net = new RoadNet(); window.__m = map;
let mapOk = false; const mapReady = new Promise(r => map.on('style.load', () => { mapOk = true; r(); }));
const setSrc = async (k, f) => { if (!mapOk) await mapReady; map.getSource(k).setData(fc(f)); };
const clearMap = () => ['go', 'back', 'big', 'track', 'opts', 'marks', 'dot'].forEach(k => setSrc(k, []));
let back = null, ride = null, token = 0;
function show(html, onBack, cls = '') { ride = null; token++; document.body.className = cls; ui.innerHTML = html; back = onBack || null; const b = $('[data-back]'); if (b) b.onclick = onBack; }
window.appBack = () => { if (back) { back(); return true; } return false; };
const on = (q, f) => { const e = $(q); if (e) e.onclick = f; }, all = (q, f) => ui.querySelectorAll(q).forEach((e, i) => e.onclick = () => f(e, i));
const interact = v => ['dragPan', 'scrollZoom', 'touchZoomRotate', 'doubleClickZoom', 'touchPitch', 'dragRotate'].forEach(k => map[k][v ? 'enable' : 'disable']());
const hd = t => `<div class="hd"><button data-back aria-label="Quay lại">‹</button><h1>${esc(t)}</h1></div>`;
const seg = (id, l, i) => `<div class="seg" id="${id}">${l.map((t, k) => `<button class="${k === i ? 'on' : ''}">${t}</button>`).join('')}</div>`;
const segOn = (id, f) => all(`#${id} button`, (e, i) => { ui.querySelectorAll(`#${id} button`).forEach(b => b.classList.toggle('on', b === e)); f(i); });
const nums = l => `<div class="nums">${l.map(([a, b]) => `<div><small>${a}</small><b>${b}</b></div>`).join('')}</div>`;
const goto = (ll, o = {}) => map.flyTo({ center: ll, zoom: 14.6, pitch: 50, bearing: 0, padding: { top: 0, bottom: 0, left: 0, right: 0 }, duration: 900, ...o });

/* ---------- Màn hình chính ---------- */
function home(fly = true) {
  show(`<div class="top">${HT ? '<button class="sq" id="dong" aria-label="Về Hành Trình">‹</button>' : ''}<button class="pill" id="city"><small class="sub">Đang xem</small><b>${esc(cfg.city[0])}, ${esc(cfg.tinh)}</b></button><button class="sq" id="set" aria-label="Cài đặt">⚙️</button></div>
  <div class="card"><h1>Học đường trước khi đạp thật</h1><div class="big"><button id="free"><b>Tự khám phá</b><span>Chọn chỗ bắt đầu, tới ngã rẽ tự chọn hướng</span></button><button id="plan"><b>Đặt trước lộ trình</b><span>Điểm đến, đường về, thời tiết, độ dốc</span></button></div><button class="btn" id="saved">Chuyến và lộ trình đã lưu</button></div>`);
  interact(true); clearMap(); if (fly) goto([cfg.city[1], cfg.city[2]]);
  on('#dong', () => May.dong()); on('#city', cities); on('#set', settings); on('#saved', savedList); on('#plan', () => planForm());
  on('#free', () => picker('Chọn chỗ bắt đầu', 'Bắt đầu đạp tại đây', null, p => goalForm(g => startFree(p.ll, g), () => home(false)), () => home(false)));
}
function cities() {
  show(`<div class="page">${hd('Chọn tỉnh, thành')}<input class="in" id="q" placeholder="Gõ tên tỉnh mới, tỉnh cũ hoặc thành phố" autocomplete="off"><div id="l"></div></div>`, () => home(false));
  const draw = () => {
    const q = bare($('#q').value.trim()); let h = '';
    P.forEach(([t, c], i) => c.forEach((x, j) => { if (!q || bare(t + ' ' + x[0] + ' ' + x[3]).includes(q)) h += `<button class="li" data-i="${i}" data-j="${j}"><div><b>${esc(x[0])}</b><small>${esc(t)}${x[3] !== t ? ', trước là ' + esc(x[3]) : ''}</small></div></button>`; }));
    $('#l').innerHTML = h || '<p class="sub" style="padding:16px 0">Không thấy tên này. Thử gõ tên tỉnh hoặc thành phố khác.</p>';
    all('.li', e => { const [t, c] = P[e.dataset.i]; cfg.city = c[e.dataset.j]; cfg.tinh = t; keep(); home(); });
  }; $('#q').oninput = draw; draw();
}
function settings() {
  show(`<div class="page">${hd('Cài đặt')}${HT ? `<p class="sub">Cân nặng ${vn(cfg.kg, 0)} kg, lấy theo Cài đặt của Hành Trình.</p>` : `<label class="f" for="kg">Cân nặng của bạn (kg), dùng để tính sức đạp và calo</label><input class="in" id="kg" type="number" inputmode="numeric" min="30" max="150" value="${cfg.kg}">`}
  <span class="f">Sức đạp thường ngày</span>${seg('eff', EFF.map(e => e.n), cfg.eff)}<span class="f">Sang số</span>${seg('auto', ['Tự sang số', 'Tự bấm'], cfg.auto ? 0 : 1)}<span class="f">Đọc tên đường bằng giọng nói</span>${seg('say', ['Bật', 'Tắt'], cfg.say ? 0 : 1)}
  <h2>Nguồn dữ liệu</h2><p class="sub">Bản đồ: người đóng góp OpenStreetMap, OpenMapTiles, OpenFreeMap. Tìm đường: BRouter. Tìm địa điểm: Photon. Thời tiết và bụi mịn: Open-Meteo, CAMS. Độ cao: Terrain Tiles (Mapzen, SRTM). Các dịch vụ này miễn phí, đôi lúc có thể chậm.</p></div>`, () => { if (!HT) cfg.kg = clamp(+$('#kg').value || 65, 30, 150); keep(); home(false); });
  segOn('eff', i => cfg.eff = i); segOn('auto', i => cfg.auto = !i); segOn('say', i => cfg.say = !i);
}
/* ---------- Chọn điểm trên bản đồ ---------- */
function picker(title, ok, at, cb, cancel) {
  show(`<div class="top"><button class="sq" data-back aria-label="Quay lại">‹</button><input class="in" id="q" style="min-height:52px;box-shadow:0 2px 10px #12251f26;border:0" placeholder="Tìm địa điểm, tên đường" enterkeyhint="search" autocomplete="off"></div><div class="res" id="r" hidden></div><div class="cross"></div><div class="card"><h1>${esc(title)}</h1><p class="sub" style="margin:4px 0 12px" id="w">Kéo bản đồ để vòng tròn nằm trên đường</p><button class="btn go" id="ok">${esc(ok)}</button></div>`, cancel);
  interact(true); map.easeTo({ center: at || map.getCenter(), zoom: Math.max(15, at ? 15 : map.getZoom()), pitch: 0, bearing: 0, padding: { top: 0, bottom: 0, left: 0, right: 0 }, duration: 500 });
  const my = token; let name = '', moved = 0; const upd = async () => {
    if (my !== token) return void map.off('moveend', upd); const c = map.getCenter(), [x, y] = toWu(c.lng, c.lat), n = ++moved; await net.loadAround(x, y, 700); if (my !== token || n !== moved) return;
    const e = net.nearest(x, y, 150); $('#w').textContent = e ? 'Gần ' + (e.e.n || 'đường chưa có tên') : 'Chưa thấy đường ở sát đây'; if (!name) $('#w').dataset.n = e && e.e.n || '';
  }; map.on('moveend', upd); upd(); map.on('dragstart', () => name = '');
  $('#q').onkeydown = async ev => {
    if (ev.key !== 'Enter') return; const q = ev.target.value.trim(); if (!q) return; ev.target.blur(); const box = $('#r'); box.hidden = false; box.innerHTML = '<p class="sub" style="padding:14px 0">Đang tìm…</p>';
    try { const c = map.getCenter(), l = await search(q, [c.lng, c.lat]); if (my !== token) return; box.innerHTML = l.map(p => `<button class="li"><div><b>${esc(p.n)}</b><small>${esc(p.d)}</small></div></button>`).join('') || '<p class="sub" style="padding:14px 0">Không thấy. Thử tên khác hoặc kéo bản đồ tới nơi cần.</p>'; box.querySelectorAll('.li').forEach((b, i) => b.onclick = () => { box.hidden = true; name = l[i].n; $('#q').value = name; map.easeTo({ center: l[i].ll, zoom: 16, duration: 500 }); }); }
    catch (e) { if (my === token) box.innerHTML = '<p class="sub" style="padding:14px 0">Chưa tìm được, có thể do mạng. Bạn vẫn kéo bản đồ để chọn được.</p>'; }
  };
  on('#ok', () => { const c = map.getCenter(); cb({ ll: [c.lng, c.lat], n: name || $('#w').dataset.n || 'Điểm trên bản đồ' }); });
}
/* ---------- Đặt trước lộ trình ---------- */
let F = null;
function planForm() {
  if (!F) { const d = new Date(Date.now() + 864e5); d.setHours(5, 30, 0, 0); F = { from: null, to: null, ret: null, dep: +d, diff: 0 }; }
  const p = (k, c, l, v) => `<button class="pick" data-k="${k}"><i style="background:${c}"></i><div><small>${l}</small><b>${esc(v)}</b></div></button>`, d = new Date(F.dep), loc = new Date(F.dep - d.getTimezoneOffset() * 6e4).toISOString().slice(0, 16);
  show(`<div class="page">${hd('Đặt trước lộ trình')}${p('from', 'var(--go)', 'Điểm bắt đầu', F.from ? F.from.n : 'Chạm để chọn')}${p('to', 'var(--red)', 'Điểm đến', F.to ? F.to.n : 'Chạm để chọn')}${p('ret', 'var(--vio)', 'Điểm quay về', F.ret ? F.ret.n : 'Về lại điểm bắt đầu')}
  <span class="f">Đường về</span>${seg('diff', ['Khác đường đi', 'Như đường đi', 'Không về'], F.diff)}<label class="f" for="dep">Ngày giờ dự định đi</label><input class="in" id="dep" type="datetime-local" value="${loc}"><span class="f">Sức đạp</span>${seg('eff', EFF.map(e => e.n), cfg.eff)}
  <div style="height:18px"></div><button class="btn go" id="go">Tính lộ trình</button><p class="sub" id="st" style="margin-top:10px" role="status"></p></div>`, () => home(false));
  segOn('diff', i => F.diff = i); segOn('eff', i => { cfg.eff = i; keep(); }); $('#dep').onchange = e => { const v = +new Date(e.target.value); if (v) F.dep = v; };
  all('.pick', e => { const k = e.dataset.k, t = { from: 'Điểm bắt đầu', to: 'Điểm đến', ret: 'Điểm quay về' }[k]; picker(t, 'Chọn điểm này', (F[k] || F.to || F.from || { ll: [cfg.city[1], cfg.city[2]] }).ll, q => { F[k] = q; if (k === 'ret' && F.diff === 2) F.diff = 0; planForm(); }, planForm); });
  on('#go', calc);
}
async function calc() {
  const st = $('#st'), go = $('#go'); if (!F.from || !F.to) { st.textContent = 'Hãy chọn điểm bắt đầu và điểm đến trước.'; return; } if (distLL(F.from.ll, F.to.ll) < 100) { st.textContent = 'Điểm đến quá gần điểm bắt đầu.'; return; }
  const my = token, ret = F.ret || F.from, live = () => my === token; go.disabled = true; st.textContent = 'Đang tìm hai kiểu đường…';
  try {
    const one = async pf => { const a = await brouter(F.from.ll, F.to.ll, pf); if (F.diff === 2) return a; if (F.diff === 1 && !F.ret) return join(a, reverse(a)); let b; try { b = await brouter(F.to.ll, ret.ll, pf, F.diff === 0 && !F.ret ? 1 : 0); } catch (e) { b = await brouter(F.to.ll, ret.ll, pf); } return join(a, b); };
    const rs = await Promise.allSettled([one('trekking'), one('safety')]); if (!live()) return; const l = rs.filter(r => r.status === 'fulfilled').map(r => r.value); if (!l.length) throw rs[0].reason;
    l.sort((a, b) => a.big - b.big || a.line.len - b.line.len); if (l[1] && Math.abs(l[0].line.len - l[1].line.len) < 60 && Math.abs(l[0].big - l[1].big) < 60) l.length = 1;
    const plan = { id: 'k' + Date.now(), kind: 'plan', from: F.from, to: F.to, ret: F.diff === 2 ? null : ret, dep: F.dep, kg: cfg.kg, eff: cfg.eff, ways: l, sel: l[1] && l[0].line.len > l[1].line.len * 1.35 ? 1 : 0, info: [] };
    st.textContent = 'Đang lấy thời tiết và bụi mịn…'; await wx(plan); if (!live()) return; result(plan);
  } catch (e) { if (live()) { st.textContent = e.message; go.disabled = false; } }
}
async function wx(p) {
  const r = p.ways[p.sel], L = r.line, pts = [0, .5, 1].map(f => { const q = L.at(L.len * f); return toLL(q.x, q.y); }), to = p.dep + 14 * 3600e3; p.wxAt = null; p.wxErr = '';
  if (p.dep > Date.now() + 15 * 864e5) p.wxErr = 'Ngày đi còn xa hơn 15 ngày nên chưa có dự báo.'; else if (p.dep < Date.now() - 2 * 864e5) p.wxErr = 'Giờ dự định đã qua, không có dự báo.';
  else try { const f = await weather(pts, p.dep, to); p.wxAt = (s, t) => f(Math.round(s / L.len * 2), t); } catch (e) { p.wxErr = 'Chưa lấy được thời tiết. Kiểm tra mạng rồi tính lại.'; }
}
function analyse(p, i) {
  if (p.info[i]) return p.info[i]; const r = p.ways[i], L = r.line, w = p.wxAt, est = estimate(r.prof, { kg: p.kg, watt: EFF[p.eff].w, unpAt: s => !!(spanAt(r, s) || {}).unp, windAt: (s, t) => w ? headwind(w(s, p.dep + t * 1000), L.at(s).h) : 0 });
  const sAt = t => { let k = est.at.findIndex(v => v >= t); return r.prof[k < 0 ? r.prof.length - 1 : k].s; }, tAt = s => est.at[Math.min(est.at.length - 1, Math.round(s / L.len * (r.prof.length - 1)))], rows = [];
  if (w) for (let t = 0; t < est.t + 3500 && rows.length < 16; t += 3600) { const tt = Math.min(t, est.t), s = sAt(tt), x = w(s, p.dep + tt * 1000); rows.push({ t: p.dep + tt * 1000, s, ...x, head: headwind(x, L.at(s).h) }); if (tt === est.t) break; }
  const rushM = r.spans.filter(q => isBig(q.hw) && rush(new Date(p.dep + tAt(q.a) * 1000))).reduce((a, q) => a + q.b - q.a, 0);
  let steep = 0, sm = 0; const pr = r.prof; for (let k = 3; k < pr.length; k++) { const g = (pr[k].e - pr[k - 3].e) / (pr[k].s - pr[k - 3].s); if (g > steep) { steep = g; sm = pr[k].s; } }
  return p.info[i] = { t: est.t, kcal: est.kcal, rows, rushM, steep, sm, unp: r.spans.filter(q => q.unp).reduce((a, q) => a + q.b - q.a, 0), secs: null, pois: null };
}
function drawRoute(p, fit = true) {
  const r = p.ways[p.sel], ll = r.line.ll, k = r.turn ? r.line.idx(r.turn) + 1 : ll.length; const cut = q => { const a = r.line.idx(q.a), b = r.line.idx(q.b) + 1; return line(ll.slice(a, b + 1)); };
  setSrc('go', [line(ll.slice(0, k + 1))]); setSrc('back', r.turn ? [line(ll.slice(k))] : []); setSrc('big', r.spans.filter(q => isBig(q.hw) && q.b - q.a > 5).map(cut));
  const m = (i, n, c) => ({ type: 'Feature', properties: { i, n }, geometry: { type: 'Point', coordinates: c } }); setSrc('marks', [m('A', p.from.n, p.from.ll), m('B', p.to.n, p.to.ll), ...(p.ret && distLL(p.ret.ll, p.from.ll) > 60 ? [m('C', p.ret.n, p.ret.ll)] : [])]);
  if (fit) { const x = ll.map(c => c[0]), y = ll.map(c => c[1]); map.fitBounds([[Math.min(...x), Math.min(...y)], [Math.max(...x), Math.max(...y)]], { padding: { top: 90, left: 40, right: 40, bottom: innerHeight * .5 }, pitch: 0, bearing: 0, duration: 600 }); }
}
const windWord = v => v > 2 ? 'gió ngược' : v < -2 ? 'gió xuôi' : 'gió ngang hoặc nhẹ';
function advice(p, i) {
  const r = p.ways[p.sel], out = [], put = (c, t) => out.push([c, t]), R = i.rows, sun = SunCalc.getTimes(new Date(p.dep), p.from.ll[1], p.from.ll[0]), end = p.dep + i.t * 1000;
  if (p.dep < +sun.sunrise - 9e5) put('bad', `Xuất phát trước khi trời sáng ${dur((+sun.sunrise - p.dep) / 1000)}. Cần đèn trước, đèn sau.`); if (end > +sun.sunset) put('bad', `Dự tính về lúc ${hm(new Date(end))}, sau khi mặt trời lặn. Nên đi sớm hơn hoặc mang đèn.`);
  const mx = k => Math.max(...R.map(x => x[k] ?? -99)); if (R.length) {
    const rain = R.find(x => (x.prob ?? 0) >= 60 || (x.mm ?? 0) >= 1); if (rain) put('bad', `Dễ mưa khoảng ${hm(new Date(rain.t))} (khả năng ${rain.prob ?? '?'} %). Mang áo mưa hoặc đổi giờ.`); if (mx('temp') >= 34) put('', `Nóng tới ${Math.round(mx('temp'))} độ, mang thêm nước.`);
    if (mx('head') > 4) put('', 'Có đoạn gió ngược mạnh, sẽ tốn sức hơn.'); const pm = mx('pm'); if (pm > 55) put('bad', `Bụi mịn cao (${Math.round(pm)} microgam/m³). Nên hoãn hoặc đeo khẩu trang lọc bụi.`); else if (pm > 35) put('', `Bụi mịn hơi cao (${Math.round(pm)} microgam/m³), nên đeo khẩu trang.`);
  }
  if (i.rushM > 300) put('bad', `Khoảng ${km(i.rushM)} đường lớn rơi vào giờ cao điểm (6:30 đến 8:00, 16:30 đến 18:30).`); if (i.steep > .06) put('', `Dốc gắt nhất khoảng ${Math.round(i.steep * 100)} %, ở km ${vn(i.sm / 1000)}.`); if (i.unp > 500) put('', `Có ${km(i.unp)} đường đất hoặc sỏi.`);
  if (!out.length) put('ok', 'Chưa thấy điều gì đáng lo trên lộ trình này.'); return { out, sun };
}
function result(p, scroll = 0) {
  const i = analyse(p, p.sel), r = p.ways[p.sel], { out, sun } = advice(p, i), end = p.dep + i.t * 1000, n = v => v == null ? '–' : Math.round(v), saved = p.saved;
  const quiet = p.ways[1] && p.ways[1].big - p.ways[0].big > 300;
  show(`<button class="sq" data-back style="position:absolute;left:12px;top:calc(12px + var(--st))" aria-label="Quay lại">‹</button><div class="card" id="sh" style="top:46%;overflow-y:auto;overscroll-behavior:contain">
  <h1>${esc(p.from.n)} đến ${esc(p.to.n)}</h1><p class="sub">${day(new Date(p.dep))}, đi lúc ${hm(new Date(p.dep))}, xong khoảng ${hm(new Date(end))}</p>
  ${nums([['Tổng đường', km(r.line.len)], ['Thời gian đạp', dur(i.t)], ['Tiêu hao', Math.round(i.kcal) + ' calo'], ['Leo dốc', Math.round(r.up) + ' m'], ['Lượt đi', km(r.turn || r.line.len)], ['Lượt về', r.turn ? km(r.line.len - r.turn) : 'Không']])}
  ${p.ways.length > 1 ? `<h2>Chọn kiểu đường</h2><div class="two">${p.ways.map((w, k) => `<button class="way ${k === p.sel ? 'on' : ''}"><b>${quiet ? (k ? 'Nhiều đường lớn' : 'Vắng hơn') : (w.line.len === Math.min(...p.ways.map(z => z.line.len)) ? 'Ngắn hơn' : 'Dài hơn')}</b><small>${km(w.line.len)}, đường lớn ${km(w.big)}</small></button>`).join('')}</div>` : ''}
  <p class="sub" style="margin-top:10px"><span style="color:var(--blue)">━</span> lượt đi &nbsp; ${r.turn ? '<span style="color:var(--vio)">━</span> lượt về &nbsp; ' : ''}<span style="color:var(--red)">┅</span> đường lớn, thường đông xe</p>
  <h2>Cần lưu ý</h2>${out.map(([c, t]) => `<div class="note ${c}">${t}</div>`).join('')}
  <div class="stack" style="margin-top:16px"><button class="btn go" id="ride">Đạp thử lộ trình này</button><button class="btn" id="save">${saved ? 'Đã lưu, xem được khi không có mạng' : 'Lưu lộ trình và bản đồ về điện thoại'}</button>${HT ? '<button class="btn" id="dan">Đi thật: dẫn đường tới điểm đến</button>' : ''}</div>
  <h2>Độ dốc</h2><div id="ch"></div>
  <h2>Thời tiết và bụi mịn dọc đường</h2>${i.rows.length ? `<table><tr><th>Giờ</th><th>Độ C</th><th>Mưa</th><th>Gió km/h</th><th>Bụi mịn</th></tr>${i.rows.map(x => `<tr><td>${hm(new Date(x.t))}<br><small class="sub">km ${vn(x.s / 1000, 0)}</small></td><td>${n(x.temp)}</td><td>${n(x.prob)} %</td><td>${n(x.wind)}<br><small class="sub">${windWord(x.head)}</small></td><td>${x.pm == null ? 'chưa có' : n(x.pm)}</td></tr>`).join('')}</table><p class="sub">Bụi mịn tính bằng microgam/m³, dưới 15 là tốt; chỉ dự báo trước vài ngày.</p>` : `<p class="sub">${esc(p.wxErr || 'Chưa có dự báo.')}</p>`}
  <p style="margin-top:10px">Mặt trời mọc ${hm(sun.sunrise)}, lặn ${hm(sun.sunset)}.</p>
  <h2>Từng đoạn đường</h2><div id="secs"><p class="sub">Đang đọc tên đường…</p></div><h2>Hàng quán và chỗ sửa xe dọc đường</h2><div id="poi"><p class="sub">Đang tìm…</p></div>
  <p class="sub" style="margin-top:14px">Đường đông xe và giờ cao điểm là ước đoán theo loại đường, không phải số đo thực tế. Hàng quán lấy từ OpenStreetMap nên có thể thiếu hoặc đã đổi.</p></div>`, saved ? savedList : planForm);
  interact(true); drawRoute(p); const my = token; $('#sh').scrollTop = scroll; chart($('#ch'), r.prof, r.turn, s => { const q = r.line.at(s); setSrc('dot', [{ type: 'Feature', properties: {}, geometry: { type: 'Point', coordinates: toLL(q.x, q.y) } }]); });
  on('#dan', () => May.danDuong(p.to.n, p.to.ll[1], p.to.ll[0])); all('.way', (e, k) => { p.sel = k; result(p, $('#sh').scrollTop); }); on('#ride', () => goalForm(g => startPlan(p, g), () => result(p))); on('#save', async e => { if (p.saved) return; e.target.disabled = true; await savePlan(p, t => { if (my === token) e.target.textContent = t; }); });
  details(p, p.sel).then(d => { if (my !== token) return; paintDetails(d, r); }).catch(() => { if (my === token) $('#secs').innerHTML = $('#poi').innerHTML = '<p class="sub">Chưa tải được bản đồ dọc đường. Kiểm tra mạng rồi mở lại.</p>'; });
}
const KN = { cafe: '☕ Quán cà phê', food: '🍜 Quán ăn', bike: '🔧 Tiệm sửa, bán xe đạp', water: '💧 Chỗ mua nước' };
function paintDetails(d, r) {
  $('#secs').innerHTML = d.secs.map(s => `<div class="li"><div><b>${esc(s.n || 'Đường chưa có tên')}</b><small>${r.turn ? (s.a < r.turn - 5 ? 'Lượt đi' : 'Lượt về') + ', ' : ''}từ km ${vn(s.a / 1000)}${s.big ? ', đường lớn đông xe' : ''}</small></div><span>${km(s.b - s.a)}</span></div>`).join('') + `<div class="li"><div><b>Tổng cộng</b></div><span>${km(r.line.len)}</span></div>${d.miss ? '<p class="sub">Một số đoạn chưa tải được tên đường.</p>' : ''}`;
  $('#poi').innerHTML = Object.keys(KN).map(k => { const l = d.pois.filter(q => q.k === k); return `<details><summary class="li"><div><b>${KN[k]}</b><small>${l.length ? 'Chạm để xem danh sách' : 'Chưa có trên bản đồ, nên chuẩn bị trước'}</small></div><span>${l.length}</span></summary>${l.slice(0, 40).map(q => `<div class="li"><div>${esc(q.n || 'Chưa ghi tên')}<small>cách đường ${Math.round(q.d)} m</small></div><span>km ${vn(q.s / 1000)}</span></div>`).join('')}</details>`; }).join('');
}
/** Đọc bản đồ dọc đường: tên từng đoạn, hàng quán */
async function details(p, i) {
  const inf = analyse(p, i); if (inf.secs) return inf; const r = p.ways[i], L = r.line, ts = new Map(); let miss = false;
  for (let s = 0; s <= L.len; s += 120) { const q = L.at(s); for (const [a, b] of [[0, 0], [500, 0], [-500, 0], [0, 500], [0, -500]]) { const tx = Math.floor((q.x + a) / 4096), ty = Math.floor((q.y + b) / 4096); ts.set(tx + '/' + ty, [tx, ty]); } }
  const l = [...ts.values()].slice(0, 400); if (ts.size > 400) miss = true; await Promise.all(l.map(t => net.load(...t))); const bad = l.filter(t => !net.tiles.get(t.join('/')).ok).length; if (bad === l.length) throw 0; if (bad) miss = true;
  let secs = []; for (let s = 10; s < L.len; s += 25) { const q = L.at(s), e = net.nearest(q.x, q.y, 14, q.h, true), n = e ? e.e.n : '', c = secs[secs.length - 1], brk = r.turn && c && c.a < r.turn && s >= r.turn; if (c && c.n === n && !brk) c.b = s + 15; else { if (c) c.b = brk ? r.turn : s - 10; secs.push({ n, a: brk ? r.turn : c ? s - 10 : 0, b: s + 15 }); } }
  if (secs.length) secs[secs.length - 1].b = L.len; const same = (a, b) => !(r.turn && a.a < r.turn - 5 && b.a >= r.turn - 5);
  for (const lim of [60, 130]) { const o = []; for (const s of secs) { const c = o[o.length - 1]; if (c && same(c, s) && (c.n === s.n || s.b - s.a < lim)) c.b = s.b; else if (c && same(c, s) && c.b - c.a < lim) { c.n = s.n; c.b = s.b; } else o.push({ ...s }); } secs = o; }
  for (const s of secs) s.big = r.spans.filter(q => isBig(q.hw)).reduce((t, q) => t + Math.max(0, Math.min(q.b, s.b) - Math.max(q.a, s.a)), 0) > (s.b - s.a) / 2;
  const pois = [], xs = L.p.map(q => q[0]), ys = L.p.map(q => q[1]), M = 1300, x0 = Math.min(...xs) - M, x1 = Math.max(...xs) + M, y0 = Math.min(...ys) - M, y1 = Math.max(...ys) + M, seen = new Set();
  for (const q of net.pois) { if (q.x < x0 || q.x > x1 || q.y < y0 || q.y > y1) continue; const id = q.k + Math.round(q.x) + ',' + Math.round(q.y); if (seen.has(id)) continue; seen.add(id); const d = L.near(q.x, q.y); if (d.d < (q.k === 'bike' ? 600 : 150)) pois.push({ k: q.k, n: q.n, s: d.s, d: d.d, ll: toLL(q.x, q.y) }); }
  pois.sort((a, b) => a.s - b.s); return Object.assign(inf, { secs, pois, miss });
}
/* ---------- Lưu về điện thoại ---------- */
function tilesFor(pts) { // pts: wu
  const v = new Set(), e = new Set(); for (const [x, y] of pts) { for (const [a, b] of [[0, 0], [700, 700], [-700, 700], [700, -700], [-700, -700]]) v.add(Math.floor((x + a) / 4096) + '/' + Math.floor((y + b) / 4096)); e.add(eKey(x, y)); }
  const out = new Set(); for (const k of v) { let [x, y] = k.split('/').map(Number); for (let z = 14; z >= 0; z--) { out.add(`v/${z}/${x}/${y}`); if (z < 14 && z > 7) for (let i = -1; i < 2; i++) for (let j = -1; j < 2; j++) out.add(`v/${z}/${x + i}/${y + j}`); x >>= 1; y >>= 1; } } return [...e, ...out];
}
async function pinFor(pts, st) { const r = await pinTiles(tilesFor(pts), f => st(`Đang lưu bản đồ ${Math.round(f * 100)} %`)); return r; }
const serWay = w => ({ ll: w.line.ll, ele: w.ele, spans: w.spans, turn: w.turn || 0 }), deWay = w => { const r = make(new Line(w.ll), w.ele, w.spans); if (w.turn) r.turn = w.turn; return r; };
async function savePlan(p, st) {
  try { const d = await details(p, p.sel).catch(() => analyse(p, p.sel)), w = p.ways[p.sel], pts = []; for (let s = 0; s <= w.line.len; s += 200) { const q = w.line.at(s); pts.push([q.x, q.y]); } const r = await pinFor(pts, st);
    await trips.put({ id: p.id, kind: 'plan', start: p.dep, name: p.from.n + ' đến ' + p.to.n, from: p.from, to: p.to, ret: p.ret, dep: p.dep, kg: p.kg, eff: p.eff, way: serWay(w), info: d, dist: w.line.len, tiles: r.saved }); p.saved = true; st(r.full ? `Đã lưu (${vn(r.bytes / 1e6)} MB), xem được khi không có mạng` : 'Đã lưu lộ trình, nhưng bản đồ chưa tải đủ'); }
  catch (e) { st('Chưa lưu được, chạm để thử lại'); const b = $('#save'); if (b) b.disabled = false; }
}
async function savedList() {
  show(`<div class="page">${hd('Đã lưu trên điện thoại')}${HT ? '<p class="sub">Các chuyến này chỉ là đạp thử, không cộng vào số km, calo và bảo dưỡng.</p>' : ''}<div id="l"></div></div>`, () => CHI_LUU ? May.dong() : home()); clearMap(); const l = await trips.all().catch(() => []); if (!$('#l')) return;
  $('#l').innerHTML = l.map(t => `<button class="li"><div><b>${esc(t.name)}</b><small>${t.kind === 'plan' ? 'Lộ trình, ' : 'Chuyến đạp thử, '}${day(new Date(t.start))}</small></div><span>${km(t.dist)}</span></button>`).join('') || '<p class="sub" style="padding:16px 0">Chưa có gì. Đạp thử một chuyến rồi bấm lưu, hoặc lưu một lộ trình.</p>';
  all('.li', (e, i) => l[i].kind === 'plan' ? openPlan(l[i]) : tripPage(l[i]));
}
function openPlan(t) { const p = { ...t, ways: [deWay(t.way)], sel: 0, info: [t.info], saved: true }; result(p); const b = document.createElement('button'); b.className = 'btn red'; b.textContent = 'Xoá lộ trình này'; b.style.marginTop = '18px'; b.onclick = () => del(t, b); $('#sh').append(b); }
async function del(t, b) { if (!b.dataset.ok) { b.dataset.ok = 1; b.textContent = 'Chạm lần nữa để xoá hẳn'; return; } await trips.del(t.id); savedList(); }
function tripPage(t) {
  const lls = t.pts.map(p => [p.o, p.a]);
  show(`<button class="sq" data-back style="position:absolute;left:12px;top:calc(12px + var(--st))" aria-label="Quay lại">‹</button><div class="card" style="top:46%;overflow-y:auto"><h1>${esc(t.name)}</h1><p class="sub">Chuyến đạp thử, ${day(new Date(t.start))}</p>${nums(rideNums(t))}${detail(t)}
  <div class="stack" style="margin-top:18px"><button class="btn" id="gpx">Gửi đường đi sang ứng dụng khác (GPX)</button><button class="btn red" id="del">Xoá chuyến này</button></div></div>`, savedList);
  interact(true); drawTrip(lls); slope(t, lls);
  on('#del', e => del(t, e.target)); on('#gpx', () => gpx(t));
}
const rideNums = t => [['Quãng đường', km(t.dist)], ['Thời gian', dur(t.elapsed)], ['Tiêu hao', Math.round(t.kcal) + ' calo'], ['Trung bình', vn(t.moving ? t.dist / t.moving * 3.6 : 0) + ' km/h'], ['Nhanh nhất', vn(t.max) + ' km/h'], ['Leo dốc', Math.round(t.elev) + ' m']];
const roadList = t => { const m = new Map(); for (const r of t.roads) m.set(r.n, (m.get(r.n) || 0) + r.m); return [...m].sort((a, b) => b[1] - a[1]).slice(0, 30).map(([n, d]) => `<div class="li"><div>${esc(n || 'Đường chưa có tên')}</div><span>${d < 1000 ? Math.round(d) + ' m' : km(d)}</span></div>`).join(''); };
/* Phần đầy đủ của một chuyến: độ dốc, các đường, hàng quán đã đi qua */
const detail = t => `${t.pts.length > 3 ? '<h2>Độ dốc</h2><div id="ch"></div>' : ''}<h2>Các đường đã đi</h2>${roadList(t)}${(t.quan || []).length ? `<h2>Hàng quán đã đi qua</h2>${t.quan.map(q => `<div class="li"><div>${esc(q)}</div></div>`).join('')}` : ''}`;
function slope(t, lls) {
  if (lls.length < 4) return; const L = new Line(lls), prof = [], n = Math.min(300, lls.length - 1); for (let i = 0; i <= n; i++) { const s = L.len * i / n, q = L.at(s); prof.push({ s, e: t.pts[q.i].e }); }
  chart($('#ch'), prof, 0, s => { const q = L.at(s); setSrc('dot', [{ type: 'Feature', properties: {}, geometry: { type: 'Point', coordinates: toLL(q.x, q.y) } }]); });
}
function drawTrip(lls) { clearMap(); if (lls.length < 2) return; setSrc('track', [line(lls)]); const x = lls.map(c => c[0]), y = lls.map(c => c[1]); map.fitBounds([[Math.min(...x), Math.min(...y)], [Math.max(...x), Math.max(...y)]], { padding: { top: 80, left: 40, right: 40, bottom: innerHeight * .56 }, maxZoom: 16, pitch: 0, bearing: 0, duration: 500 }); }
function gpx(t) {
  const x = `<?xml version="1.0" encoding="UTF-8"?>\n<gpx version="1.1" creator="Hoc ban do dap xe" xmlns="http://www.topografix.com/GPX/1/1"><trk><name>${esc(t.name)} (đạp thử)</name><trkseg>\n${t.pts.map(p => `<trkpt lat="${p.a}" lon="${p.o}"><ele>${p.e}</ele><time>${new Date(p.t).toISOString()}</time></trkpt>`).join('\n')}\n</trkseg></trk></gpx>`;
  if (May) May.chiaSe('dap_thu_' + t.id + '.gpx', x); else toast('Chỉ gửi được trong ứng dụng trên điện thoại');
}
/* ---------- Mức nhắc quay về ---------- */
function goalForm(cb, cancel) {
  const K = ['', 'kcal', 'min'], g = cfg.goal || (cfg.goal = { k: '', kcal: 300, min: 45 }), PR = { kcal: [150, 300, 500, 800], min: [30, 45, 60, 120] };
  const draw = () => {
    const f = $('#gf'); if (!g.k) { f.innerHTML = '<p class="sub" style="margin-top:12px">Đạp tới khi bạn tự bấm kết thúc.</p>'; return; }
    f.innerHTML = `<label class="f" for="gv">${g.k === 'kcal' ? 'Nhắc khi đã tiêu hao (calo)' : 'Nhắc khi đã đạp (phút)'}</label><input class="in" id="gv" type="number" inputmode="numeric" min="1" value="${g[g.k]}"><div class="seg" style="margin-top:8px">${PR[g.k].map(v => `<button>${v}</button>`).join('')}</div><p class="sub" style="margin-top:10px">Tới mức này xe dừng lại để bạn chọn về đường cũ hay đường mới. Lượt về sẽ tốn thêm calo và thời gian.</p>`;
    $('#gv').oninput = e => { const v = Math.round(+e.target.value); if (v > 0) g[g.k] = Math.min(v, 9999); }; f.querySelectorAll('.seg button').forEach((b, i) => b.onclick = () => { g[g.k] = PR[g.k][i]; $('#gv').value = g[g.k]; });
  };
  show(`<div class="page">${hd('Khi nào thì quay về?')}${seg('gk', ['Không đặt', 'Theo calo', 'Theo thời gian'], K.indexOf(g.k))}<div id="gf"></div><div style="height:20px"></div><button class="btn go" id="ok">Bắt đầu đạp</button></div>`, cancel);
  segOn('gk', i => { g.k = K[i]; draw(); }); draw(); on('#ok', () => { keep(); cb(g.k ? { k: g.k, v: g[g.k] } : null); });
}
/* ---------- Đạp thử ---------- */
async function begin(ll, opt, onQuit) {
  show('<div class="card"><h1>Đang tải bản đồ khu vực…</h1><p class="sub" id="w">Lần đầu cần có mạng.</p></div>', onQuit); const my = token, [x, y] = toWu(...ll); await Promise.all([net.loadAround(x, y), loadElev(x, y)]); if (my !== token) return;
  const r = new Ride(net, { kg: cfg.kg, eff: cfg.eff, auto: cfg.auto, ...opt }); if (!r.place(x, y, opt.h0 ?? null)) { toast(net.ready(x, y) ? 'Không thấy đường gần điểm này, hãy chọn chỗ khác' : 'Chưa tải được bản đồ, kiểm tra mạng', 3500); onQuit(); return; } rideUI(r, onQuit);
}
function startFree(ll, g) { begin(ll, { goal0: g }, () => home(false)); const t = Date.now(); weather([ll], t, t).then(f => { if (ride && !ride.route) ride.wx = f(0, Date.now()); }).catch(() => { }); }
function startPlan(p, g) {
  const w = p.ways[p.sel], L = Object.assign(new Line(w.line.ll), { turn: w.turn || 0, r: w }), at = p.wxAt, rows = (p.info[p.sel] || {}).rows || []; clearMap(); drawRoute(p, false);
  begin(w.line.ll[0], { goal0: g, route: L, start: p.dep, h0: L.at(15).h, plan: p, wx: at ? at(0, p.dep) : rows[0] || null, wxOf: r => at ? at(r.s, p.dep + r.t * 1000) : rows[Math.min(rows.length - 1, Math.round(r.t / 3600))] }, () => result(p));
}
const arrow = rel => `<svg viewBox="0 0 24 24" aria-hidden="true" style="transform:rotate(${rel}rad)"><path d="M12 21V4M5 11l7-7 7 7" fill="none" stroke="#12251f" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"/></svg>`;
const word = r => { const a = Math.abs(r); return a < .4 ? 'Đi thẳng' : a > 2.6 ? 'Quay ngược' : (a < 1 ? 'Chếch ' : 'Rẽ ') + (r < 0 ? 'trái' : 'phải'); };
const rname = e => e.n || (e.foot ? 'Lối đi bộ' : e.c === 'track' || e.c === 'path' ? 'Đường mòn' : e.c === 'service' ? 'Hẻm, lối nhỏ' : 'Đường chưa có tên');
const oname = o => o.lead ? 'Ra ' + o.n : rname(o.e);
const LV = [1, 2, 5, 10, 20];
function rideUI(r, onQuit) {
  show(`<svg id="rider" viewBox="0 0 64 92"></svg><div class="rh"><div class="nm" id="nm"></div><div class="nx" id="nx"></div><div class="rs">${[['v', 'km/h'], ['d', 'km'], ['t', r.goal0 && r.goal0.k === 'min' ? '/' + r.goal0.v + ' phút' : 'giờ đạp'], ['c', r.goal0 && r.goal0.k === 'kcal' ? '/' + r.goal0.v + ' calo' : 'calo'], ['g', 'độ dốc']].map(([i, t]) => `<div class="${t[0] === '/' ? 'gl' : ''}"><b id="s${i}">0</b><small>${t}</small></div>`).join('')}</div><button class="end" id="end">Kết thúc</button><div class="near" id="near" hidden></div></div>
  <div class="rb"><div id="ban"></div><div class="op" id="op"></div><div class="xt"><div class="r3"><button id="mul">Nhanh ×1</button><button id="ut">Quay đầu</button><button id="ov">Toàn cảnh</button></div><div class="gr"><button id="gm" aria-label="Giảm số">−</button><div><b id="gn"></b><small id="gc"></small></div><button id="gp" aria-label="Tăng số">+</button></div>${seg('ef', EFF.map(e => e.n), r.eff)}</div><div class="ct"><button class="ro br" id="br">Phanh</button><button class="ro" id="xm">Thêm</button><button class="ro pe" id="pe">Đạp</button></div></div>`, () => finish(r, onQuit), 'riding');
  ride = r; window.__r = r; r.quan = []; interact(false); clearTimeout(tt); const my = token; let over = false, lastHud = 0, lastTrack = 0, bear = null, last = performance.now(), zo = 17.2, lift = 0, pad = 0; // lift, pad: bảng dưới cao lên thì đưa người đạp lên theo cho khỏi bị che
  const press = (q, a, b) => { const e = $(q); e.onpointerdown = ev => { ev.preventDefault(); a(); }; if (b) e.onpointerup = e.onpointercancel = e.onpointerleave = b; };
  const ped = v => { r.on = v; $('#pe').classList.toggle('on', v); $('#pe').textContent = v ? 'Đang đạp' : 'Đạp'; };
  /* Bình thường chỉ hiện tên đường, tốc độ, hướng rẽ; bấm Thêm mới hiện đủ số liệu và nút */
  const more = v => { document.body.classList.toggle('mo', v); $('#xm').textContent = over ? 'Về xe' : v ? 'Gọn lại' : 'Thêm'; };
  on('#xm', () => over ? view(false) : r.hold ? toast('Hãy chọn đường về hoặc đạp tiếp') : more(!document.body.classList.contains('mo')));
  press('#pe', () => { if (r.hold) toast('Hãy chọn đường về hoặc đạp tiếp'); else ped(!r.on); }); press('#br', () => r.brake = true, () => r.brake = false); segOn('ef', i => { r.eff = i; });
  const gear = d => { if (r.auto) { r.auto = false; toast('Đã chuyển sang tự bấm số. Chạm vào số để bật lại tự sang số.', 3000); } r.gear = clamp(r.gear + d, 0, 7); hud(); };
  on('#gm', () => gear(-1)); on('#gp', () => gear(1)); $('.gr div').onclick = () => { r.auto = !r.auto; toast(r.auto ? 'Tự sang số: bật' : 'Tự sang số: tắt'); hud(); };
  on('#mul', () => { r.mult = LV[(LV.indexOf(r.mult) + 1) % LV.length]; r.jun = null; r.look(); $('#mul').textContent = 'Nhanh ×' + r.mult; $('#sv').nextSibling.textContent = 'km/h' + (r.mult > 1 ? ' ×' + r.mult : ''); });
  const uturn = () => { if (r.hold) return; r.uturn(); more(false); const e = $('#hd'); if (e) e.remove(); toast('Đã quay đầu xe'); }; on('#ut', uturn);
  const view = v => { over = v; interact(over); more(false); $('#rider').style.display = over ? 'none' : ''; if (over) { const l = r.route ? r.route.ll : r.pts.map(p => [p.o, p.a]), x = l.map(c => c[0]), y = l.map(c => c[1]); map.setPadding({ top: 0, bottom: 0, left: 0, right: 0 }); map.fitBounds([[Math.min(...x), Math.min(...y)], [Math.max(...x), Math.max(...y)]], { padding: { top: 120, bottom: 150, left: 50, right: 50 }, maxZoom: 15.5, pitch: 0, bearing: 0, duration: 500 }); } else setSrc('dot', []); };
  on('#ov', () => view(true));
  on('#end', () => finish(r, onQuit)); setSrc('track', []); setSrc('opts', []); setSrc('dot', []);
  function opts() {
    const j = r.jun, box = $('#op'); if (!box) return; if (!j || j.k !== 'n') { box.innerHTML = ''; setSrc('opts', []); return; }
    box.innerHTML = j.l.map((o, i) => {
      const n = oname(o), w = word(o.rel), g = i === j.best ? 'theo lộ trình' : BIG[o.e.c] ? 'đông xe' : o.e.unp ? 'đường đất' : '';
      return `<button class="${i === j.sel ? 'on' : i === j.best ? 'be' : ''}" aria-label="${esc(w + ', ' + n + (g && ', ' + g))}">${arrow(o.rel)}<div><b class="c">${esc(Math.abs(o.rel) < .4 ? w : n)}</b><b class="d">${esc(n)}</b><small>${g}</small></div></button>`;
    }).join('');
    box.querySelectorAll('button').forEach((b, i) => b.onpointerdown = () => { r.choose(i); opts(); });
    setSrc('opts', j.l.map((o, i) => { const c = [[net.x[j.node], net.y[j.node]]]; let L = 0; for (const e of o.path) c.push([net.x[e.to], net.y[e.to]]); let e = o.e; L = e.len; while (L < 45) { const l = net.exits(e, true); if (l.length !== 1) break; e = l[0]; L += e.len; c.push([net.x[e.to], net.y[e.to]]); } const f = line(c.map(q => toLL(...q))); f.properties.sel = i === j.sel; return f; }).sort((a, b) => a.properties.sel - b.properties.sel));
  }
  r.ev = (k, o) => {
    if (my !== token) return; if (k === 'junction') { opts(); if (o.l.some(q => q.rank >= 2) && r.mult <= 5) buzz(25); }
    if (k === 'jundone') { opts(); if (o && Math.abs(o.rel) > .4 && oname(o)) { toast(word(o.rel) + ' vào ' + oname(o), 1500); if (o.n && r.mult <= 5) say(word(o.rel) + ' vào ' + o.n); } }
    if (k === 'dead' && (r.on || !$('#ban').firstChild)) { ped(false); more(false); if ($('#ban').firstChild) toast('Hết đường. Bấm Quay đầu để đi tiếp.', 3000); else { $('#ban').innerHTML = '<div class="ban" id="hd"><b>Hết đường</b><button class="btn" id="b0">Quay đầu</button></div>'; on('#b0', () => { uturn(); ped(true); }); } } if (k === 'load') toast('Đang tải bản đồ phía trước, cần có mạng', 1500);
    if (k === 'off') { buzz(400); more(false); say('Bạn đã đi sai lộ trình'); $('#ban').innerHTML = '<div class="ban"><b>Bạn đã rời lộ trình</b><div class="two"><button class="btn" id="b1">Quay đầu</button><button class="btn" id="b2">Tìm đường từ đây</button></div></div>'; on('#b1', () => { r.uturn(); $('#ban').innerHTML = ''; }); on('#b2', reroute); }
    if (k === 'backon') { $('#ban').innerHTML = ''; toast('Đã trở lại lộ trình'); } if (k === 'turn') { buzz(200); toast('Đã tới điểm đến, bắt đầu lượt về', 3500); say('Đã tới điểm đến. Bắt đầu lượt về'); } if (k === 'end') { buzz(300); say(r.back ? 'Đã về tới chỗ xuất phát' : 'Đã hoàn thành lộ trình'); finish(r, onQuit); }
  };
  async function reroute() {
    const b = $('#b2'); b.disabled = true; b.textContent = 'Đang tìm…'; ped(false); const q = r.pos(), R = r.route, w = R.r, T = w.turn;
    try { const goal = T && !r.turned ? R.ll[R.idx(T) + 1] : R.ll[R.ll.length - 1], a = await brouter(toLL(q.x, q.y), goal, 'trekking'); if (my !== token) return; let n = a; if (T && !r.turned) { const k = R.idx(T) + 1, cut = make(new Line(R.ll.slice(k)), w.ele.slice(k), w.spans.filter(z => z.b > T).map(z => ({ ...z, a: Math.max(0, z.a - T), b: z.b - T }))); n = join(a, cut); }
r.follow(new Line(n.line.ll), n); drawRoute({ ...(r.dp || r.plan), ways: [n], sel: 0 }, false); $('#ban').innerHTML = ''; toast('Đã có đường mới, bấm Đạp để đi tiếp'); }
    catch (e) { if (my === token) { b.disabled = false; b.textContent = 'Thử tìm lại'; toast(e.message, 3000); } }
  }
  /* Đạt mức calo hoặc thời gian đã đặt: hỏi về đường cũ hay đường mới */
  function askBack() {
    r.asked = true; r.hold = true; r.brake = false; ped(false); more(false); buzz(400); const g = r.goal0, w = g.k === 'kcal' ? `${g.v} calo` : `${g.v} phút`; say('Đã đạt ' + w + '. Bạn muốn về đường nào?');
    const lls = r.oldWay().map(q => toLL(...q)), old = make(new Line(lls), lls.map(c => elev(...toWu(...c)) ?? r.ele ?? 0), []), ways = { cu: old, moi: null }, home0 = lls[lls.length - 1];
    const info = x => { const e = estimate(x.prof, { kg: r.kg, watt: EFF[r.eff].w }); return `${km(x.line.len)}, ${dur(e.t)}, ${Math.round(e.kcal)} calo`; };
    $('#op').hidden = true; $('#ban').innerHTML = `<div class="ban ok"><b>Đã đạt ${w}</b><p class="sub">Chọn đường về chỗ xuất phát:</p><div class="stack" style="margin-top:8px"><button class="btn bk" id="cu"><b>Về đường cũ</b><small>${info(old)}</small></button><button class="btn bk" id="moi" disabled><b>Về đường mới</b><small>Đang tìm…</small></button><button class="btn" id="tiep">Đạp tiếp, chưa về</button></div></div>`;
    const close = () => { r.hold = false; $('#ban').innerHTML = ''; $('#op').hidden = false; };
    const go = k => { const x = ways[k], q = r.pos(); r.back = k; r.wxOf = null; r.dp = { from: { n: 'Quay về từ đây', ll: toLL(q.x, q.y) }, to: { n: 'Chỗ xuất phát', ll: home0 }, ret: null }; close(); r.follow(new Line(x.line.ll), x); drawRoute({ ...r.dp, ways: [x], sel: 0 }, false); opts(); ped(true); toast(k === 'cu' ? 'Về theo đường cũ' : 'Về theo đường mới'); };
    on('#cu', () => go('cu')); on('#tiep', () => { close(); toast('Đạp tiếp. Muốn dừng thì bấm Kết thúc.'); });
    const find = async () => {
      const b = $('#moi'), sm = b.querySelector('small'); b.disabled = true; sm.textContent = 'Đang tìm…'; const live = () => my === token && r.hold && document.contains(b); let best = null, bo = 2, err = null;
      for (const [pf, al] of [['trekking', 0], ['trekking', 1], ['safety', 0]]) {
        try { const x = await brouter(lls[0], home0, pf, al); let n = 0, c = 0; for (let s = 0; s <= x.line.len; s += 60) { const q = x.line.at(s); n++; if (old.line.near(q.x, q.y).d < 25) c++; } const o = c / n + (x.line.len > old.line.len * 2.5 ? .5 : 0); if (o < bo) { bo = o; best = x; } } catch (e) { err = e; }
        if (!live()) return; if (best && bo < .4) break;
      }
      b.disabled = false; if (!best) { sm.textContent = 'Chưa tìm được, cần có mạng. Chạm để thử lại.'; b.onclick = find; return; }
      ways.moi = best; sm.textContent = info(best) + (bo >= .7 ? ', phần lớn trùng đường cũ' : ''); b.onclick = () => go('moi');
    }; find();
  }
  function hud() {
    if (my === token && !r.asked && !r.back && !r.done && r.reached()) askBack();
    if (my !== token) return; const j = r.jun; $('#nm').textContent = rname(r.e);
    const heavy = r.on && !r.auto && ((r.gear > 0 && r.v < 1) || (r.cad && r.cad < 45 && r.gear > 0)); $('#nx').classList.toggle('w', !!(r.walk || heavy || (j && j.k !== 'n')));
    $('#nx').textContent = r.walk ? 'Dốc quá sức, đang dắt xe' : heavy ? 'Nặng chân, bấm Thêm để giảm số' : !j ? (r.route ? 'Còn ' + km(Math.max(0, r.route.len - r.s)) + ' nữa là xong' : 'Đường còn dài phía trước') : j.k === 'load' ? 'Đang tải bản đồ phía trước' : j.k === 'dead' ? 'Đường cụt sau ' + Math.round(Math.max(0, j.dist)) + ' m' : (j.ring ? 'Vòng xoay' : j.l.length > 2 ? 'Ngã tư' : 'Ngã rẽ') + ' sau ' + Math.round(Math.max(0, j.dist)) + ' m, chọn hướng';
    const top = $('.rh').offsetHeight; document.body.style.setProperty('--rh', top + 'px'); lift = clamp(2 * $('.rb').offsetHeight + 24 - innerHeight * .9, 0, Math.max(0, innerHeight * 1.1 - 2 * (top + 96))); $('#sv').textContent = Math.round(r.v * 3.6); $('#sd').textContent = vn(r.dist / 1000, 2); $('#st').textContent = clock(r.t); $('#sc').textContent = Math.round(r.kcal); $('#gn').textContent = 'Số ' + (r.gear + 1);
    const g = Math.round(r.g * 100); $('#sg').textContent = (g > 0 ? '+' : g < 0 ? '−' : '') + Math.abs(g) + ' %';
    $('#gc').textContent = heavy ? 'Nặng chân, giảm số' : r.on && r.cad > 100 && r.gear < 7 ? 'Hụt chân, tăng số' : r.walk ? 'Đang dắt xe' : (r.auto ? 'Tự sang số' : 'Tự bấm số') + (r.cad ? ', ' + Math.round(r.cad) + ' vòng/phút' : '');
    const p = r.pos(); let b = null, bd = 130 / mpu(p.y); for (const q of net.pois) { const dx = q.x - p.x; if (dx > bd || dx < -bd) continue; const d = Math.hypot(dx, q.y - p.y); if (d < bd) { bd = d; b = q; } } const ne = $('#near'); ne.hidden = !b; if (b) { const m = Math.round(bd * mpu(p.y)), q = { cafe: '☕ ', food: '🍜 ', bike: '🔧 ', water: '💧 ' }[b.k] + (b.n || KN[b.k].replace(/^\S+ /, '')); ne.textContent = q + ', cách ' + m + ' m'; if (b.n && m < 60 && r.quan.length < 40 && !r.quan.includes(q)) r.quan.push(q); }
    if (r.wxOf) r.wx = r.wxOf(r) || r.wx;
  }
  let lt = '';
  function frame(now) {
    if (my !== token) return; const dt = clamp((now - last) / 1000, 0, .1); last = now; if (!r.hold) r.tick(dt); if (my !== token) return; const p = r.view(clamp(12 + r.v * 2, 16, 34));
    const tx = Math.floor(p.x / 1024) + ',' + Math.floor(p.y / 1024); if (tx !== lt || (r.jun && r.jun.k === 'load')) { lt = tx; const f = 2500 + r.v * r.mult * 14; net.loadAround(p.x + Math.cos(p.h) * f * .5, p.y + Math.sin(p.h) * f * .5, f); net.loadAround(p.x, p.y); }
    const tb = p.h * 180 / Math.PI + 90; if (bear === null) bear = tb; bear += wrap((tb - bear) * Math.PI / 180) * 180 / Math.PI * Math.min(1, dt * (2.5 + r.mult * .5)); zo += ((r.mult >= 10 ? 15.9 : r.mult >= 5 ? 16.5 : 17.2) - zo) * Math.min(1, dt * 2);
    const ll = toLL(p.x, p.y); pad += (lift - pad) * Math.min(1, dt * 6); if (!over) { map.jumpTo({ center: ll, bearing: bear, pitch: 62, zoom: zo, padding: { top: innerHeight * .1, bottom: pad, left: 0, right: 0 } }); const s = map.project(ll), e = $('#rider'); e.style.left = s.x + 'px'; e.style.top = s.y + 'px'; cyclist(e, r); } else if (now - lastHud > 180) setSrc('dot', [{ type: 'Feature', properties: {}, geometry: { type: 'Point', coordinates: ll } }]);
    if (now - lastHud > 180) { lastHud = now; hud(); } if (now - lastTrack > 700 && r.pts.length > 1) { lastTrack = now; setSrc('track', [line([...r.pts.map(q => [q.o, q.a]), ll])]); } requestAnimationFrame(frame);
  }
  opts(); hud(); requestAnimationFrame(frame); toast(r.route ? 'Bấm Đạp để bắt đầu theo lộ trình' : 'Bấm Đạp để bắt đầu', 2500);
}
function cyclist(e, r) {
  const a = r.crank, w = r.walk, y1 = 66 + (w ? 0 : Math.sin(a) * 7), y2 = 66 - (w ? 0 : Math.sin(a) * 7), sw = Math.sin(a) * 1.2;
  e.innerHTML = `<ellipse cx="32" cy="86" rx="13" ry="4" fill="#12251f" opacity=".25"/><rect x="29" y="54" width="6" height="32" rx="3" fill="#1d2422"/><path d="M20 38h24" stroke="#1d2422" stroke-width="3.5" stroke-linecap="round"/><path d="M27 48L${24} ${y1 - 8}L25 ${y1 + 6}" fill="none" stroke="#27343a" stroke-width="6.5" stroke-linecap="round" stroke-linejoin="round"/><path d="M37 48L40 ${y2 - 8}L39 ${y2 + 6}" fill="none" stroke="#27343a" stroke-width="6.5" stroke-linecap="round" stroke-linejoin="round"/><g transform="translate(${sw} 0)"><path d="M23 27Q32 21 41 27L39 50Q32 54 25 50Z" fill="#d9480f"/><path d="M24 28L20 38M40 28L44 38" stroke="#e0ac85" stroke-width="4.5" stroke-linecap="round"/><path d="M29 30h6v16h-6z" fill="#fff" opacity=".8"/><circle cx="32" cy="16" r="7" fill="#e0ac85"/><path d="M23.500 16a8.500 9.500 0 0 1 17 0Q32 19 23.500 16Z" fill="#0b7a4b"/></g>`;
}
/* ---------- Kết thúc ---------- */
function finish(r, onQuit) {
  if (r.dist < 30) { onQuit(); return; } r.record(true); const t = r.json(); t.quan = r.quan; const lls = t.pts.map(p => [p.o, p.a]), top = [...new Set(t.roads.filter(x => x.n).sort((a, b) => b.m - a.m).map(x => x.n))]; t.name = r.plan ? `${r.plan.from.n} đến ${r.plan.to.n}` : top.length ? 'Khám phá ' + top.slice(0, 2).join(', ') : 'Khám phá ' + cfg.city[0];
  let ok = false; const quit = () => { if (!ok) { const b = $('[data-back]'); if (!b.dataset.ok) { b.dataset.ok = 1; toast('Chuyến này chưa lưu. Bấm lần nữa để bỏ.', 3000); return; } } onQuit(); };
  show(`<button class="sq" data-back style="position:absolute;left:12px;top:calc(12px + var(--st))" aria-label="Quay lại">‹</button><div class="card" style="top:46%;overflow-y:auto"><h1>${r.done ? (r.back ? 'Đã về tới chỗ xuất phát' : 'Đã đi hết lộ trình') : 'Xong chuyến đạp thử'}</h1><p class="sub">${esc(t.name)}</p>${nums(rideNums(t))}<div class="stack"><button class="btn go" id="save">Lưu chuyến và bản đồ về điện thoại</button><button class="btn" id="hm">Về màn hình chính</button></div>${detail(t)}</div>`, quit);
  interact(true); drawTrip(lls); slope(t, lls); on('#hm', () => { if (ok) home(); else { const b = $('#hm'); if (b.dataset.ok) home(); else { b.dataset.ok = 1; b.textContent = 'Chưa lưu. Chạm lần nữa để bỏ chuyến này'; } } });
  on('#save', async e => { const b = e.target; if (ok) return; b.disabled = true; try { const p = await pinFor(lls.map(q => toWu(...q)), s => b.textContent = s); t.tiles = p.saved; await trips.put(t); ok = true; b.textContent = p.full ? `Đã lưu (${vn(p.bytes / 1e6)} MB bản đồ)` : 'Đã lưu chuyến, bản đồ chưa tải đủ'; const h = $('#hm'); if (h) { h.textContent = 'Về màn hình chính'; } } catch (x) { b.disabled = false; b.textContent = 'Chưa lưu được, chạm để thử lại'; } });
}
addEventListener('apppause', () => { if (ride) { ride.on = false; ride.brake = false; const b = $('#pe'); if (b) { b.classList.remove('on'); b.textContent = 'Đạp'; } } });
mapReady.then(() => setTimeout(() => { const a = document.querySelector('.maplibregl-ctrl-attrib'); if (a) { a.classList.remove('maplibregl-compact-show'); a.removeAttribute('open'); } }, 6000));
if (CHI_LUU) savedList(); else home(false); window.__t = { net, result, F: v => F = v, calc, planForm, begin: startFree, trips, cfg };
