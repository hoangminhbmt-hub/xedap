import maplibregl from 'maplibre-gl';
import { tile } from './store.js';
maplibregl.addProtocol('luu', async ({ url }) => ({ data: (await tile(url.slice(6))).slice(0) }));
maplibregl.addProtocol('chu', async ({ url }) => { try { const r = await fetch('glyphs/' + url.slice(6)); if (r.ok) return { data: await r.arrayBuffer() }; } catch (e) { } return { data: new ArrayBuffer(0) }; });
const Z = window.__chu || 1; // cỡ chữ theo điện thoại, đặt trong index.html
const F = ['Noto Sans Regular'], FB = ['Noto Sans Bold'], z = (...a) => ['interpolate', ['exponential', 1.6], ['zoom'], ...a];
const cls = (...c) => ['match', ['get', 'class'], c, true, false], S = { source: 'o' };
const road = (id, sl, f, color, w, extra = {}) => ({ id, type: 'line', ...S, 'source-layer': 'transportation', filter: ['all', ['!=', ['get', 'brunnel'], 'tunnel'], f], layout: { 'line-cap': 'round', 'line-join': 'round' }, paint: { 'line-color': color, 'line-width': w, ...extra } });
const empty = { type: 'FeatureCollection', features: [] };
const style = {
  version: 8, glyphs: 'chu://{fontstack}/{range}.pbf',
  sources: { o: { type: 'vector', tiles: ['luu://v/{z}/{x}/{y}'], maxzoom: 14, attribution: '© OpenStreetMap, OpenMapTiles, OpenFreeMap' }, ...Object.fromEntries(['go', 'back', 'big', 'track', 'opts', 'marks', 'dot'].map(k => [k, { type: 'geojson', data: empty }])) },
  layers: [
    { id: 'bg', type: 'background', paint: { 'background-color': '#eef1ea' } },
    { id: 'land', type: 'fill', ...S, 'source-layer': 'landcover', paint: { 'fill-color': ['match', ['get', 'class'], 'wood', '#bcd7ae', 'grass', '#d3e5c0', 'farmland', '#e3e9cf', 'sand', '#f0e6c4', 'wetland', '#cfe0cf', '#dfe8d2'], 'fill-opacity': .8 } },
    { id: 'use', type: 'fill', ...S, 'source-layer': 'landuse', paint: { 'fill-color': ['match', ['get', 'class'], 'residential', '#e6e5e0', 'school', '#efe6d2', 'hospital', '#f3dedd', 'cemetery', '#d5dfcd', 'industrial', '#e3e0e6', '#e9eae3'], 'fill-opacity': .7 } },
    { id: 'park', type: 'fill', ...S, 'source-layer': 'park', paint: { 'fill-color': '#c3dfb0', 'fill-opacity': .5 } },
    { id: 'river', type: 'line', ...S, 'source-layer': 'waterway', paint: { 'line-color': '#8fc0dc', 'line-width': z(8, .5, 14, 2, 18, 9) } },
    { id: 'water', type: 'fill', ...S, 'source-layer': 'water', paint: { 'fill-color': '#9ccae4' } },
    { id: 'bound', type: 'line', ...S, 'source-layer': 'boundary', filter: ['<=', ['get', 'admin_level'], 4], paint: { 'line-color': '#9a94a8', 'line-width': 1, 'line-dasharray': [4, 3] } },
    { ...road('r-path', '', cls('path', 'track'), '#a98d63', z(13, .6, 16, 2, 19, 7), { 'line-dasharray': [2, 1.4] }), minzoom: 13 },
    { ...road('c-small', '', cls('service', 'minor'), '#c3c6bf', z(13, .8, 15, 4, 17, 13, 19, 34)), minzoom: 12.5 },
    road('c-mid', '', cls('secondary', 'tertiary'), '#b0a98f', z(9, .8, 13, 3.6, 15, 8, 17, 20, 19, 48)),
    road('c-big', '', cls('primary', 'trunk', 'motorway'), '#b9803f', z(6, 1, 12, 4, 15, 11, 17, 28, 19, 62)),
    { ...road('r-small', '', cls('service', 'minor'), '#ffffff', z(13, .5, 15, 3, 17, 10.5, 19, 30)), minzoom: 12.5 },
    road('r-mid', '', cls('secondary', 'tertiary'), '#fff6d2', z(9, .4, 13, 2.6, 15, 6.6, 17, 17, 19, 43)),
    road('r-big', '', cls('primary', 'trunk', 'motorway'), '#ffd08a', z(6, .6, 12, 3, 15, 9, 17, 24, 19, 56)),
    { id: 'go', type: 'line', source: 'go', layout: { 'line-cap': 'round', 'line-join': 'round' }, paint: { 'line-color': '#257de0', 'line-width': z(8, 3, 14, 5, 17, 12), 'line-opacity': .8 } },
    { id: 'back', type: 'line', source: 'back', layout: { 'line-cap': 'round', 'line-join': 'round' }, paint: { 'line-color': '#7a4fd0', 'line-width': z(8, 3, 14, 5, 17, 12), 'line-opacity': .75, 'line-offset': z(8, 2, 17, 6) } },
    { id: 'big', type: 'line', source: 'big', paint: { 'line-color': '#c92a2a', 'line-width': z(8, 1.4, 17, 4), 'line-dasharray': [2, 1.5] } },
    { id: 'track', type: 'line', source: 'track', layout: { 'line-cap': 'round', 'line-join': 'round' }, paint: { 'line-color': '#e8590c', 'line-width': z(8, 3, 14, 4, 17, 8), 'line-opacity': .85 } },
    { id: 'opts', type: 'line', source: 'opts', layout: { 'line-cap': 'round', 'line-join': 'round' }, paint: { 'line-color': ['case', ['get', 'sel'], '#0b7a4b', '#5f6f69'], 'line-width': ['case', ['get', 'sel'], 13, 7], 'line-opacity': .8 } },
    { id: 'house', type: 'fill-extrusion', ...S, 'source-layer': 'building', minzoom: 14.5, paint: { 'fill-extrusion-color': '#d9d3c7', 'fill-extrusion-height': ['coalesce', ['get', 'render_height'], 5], 'fill-extrusion-base': ['coalesce', ['get', 'render_min_height'], 0], 'fill-extrusion-opacity': .8 } },
    { id: 't-road', type: 'symbol', ...S, 'source-layer': 'transportation_name', minzoom: 13, layout: { 'symbol-placement': 'line', 'text-field': ['coalesce', ['get', 'name'], ['get', 'ref']], 'text-font': F, 'text-size': z(13, 11 * Z, 17, 16 * Z), 'symbol-spacing': 260, 'text-max-angle': 35 }, paint: { 'text-color': '#2d3a35', 'text-halo-color': '#fff', 'text-halo-width': 1.8 } },
    { id: 't-water', type: 'symbol', ...S, 'source-layer': 'water_name', layout: { 'text-field': ['get', 'name'], 'text-font': F, 'text-size': 13 * Z }, paint: { 'text-color': '#1f5f86', 'text-halo-color': '#e4f2fa', 'text-halo-width': 1.2 } },
    { id: 'poi', type: 'symbol', ...S, 'source-layer': 'poi', minzoom: 14.2, filter: ['any', cls('cafe', 'restaurant', 'fast_food', 'drinking_water'), ['match', ['get', 'subclass'], ['bicycle', 'convenience', 'supermarket', 'marketplace'], true, false]], layout: { 'icon-image': ['case', ['==', ['get', 'subclass'], 'bicycle'], 'bike', cls('cafe'), 'cafe', cls('restaurant', 'fast_food'), 'food', 'water'], 'icon-size': .5, 'text-field': ['step', ['zoom'], '', 16, ['coalesce', ['get', 'name'], '']], 'text-font': F, 'text-size': 11.5 * Z, 'text-offset': [0, 1.3], 'text-anchor': 'top', 'text-optional': true, 'text-max-width': 8 }, paint: { 'text-color': '#4a3527', 'text-halo-color': '#fff', 'text-halo-width': 1.4 } },
    { id: 't-place', type: 'symbol', ...S, 'source-layer': 'place', maxzoom: 15.5, filter: cls('city', 'town', 'village', 'suburb', 'quarter', 'hamlet', 'state'), layout: { 'text-field': ['get', 'name'], 'text-font': FB, 'text-size': ['match', ['get', 'class'], 'city', 17 * Z, 'state', 15 * Z, 'town', 15 * Z, 12 * Z], 'text-max-width': 8 }, paint: { 'text-color': '#24312c', 'text-halo-color': '#fff', 'text-halo-width': 1.8 } },
    { id: 'marks', type: 'symbol', source: 'marks', layout: { 'icon-image': ['get', 'i'], 'icon-size': .62, 'icon-anchor': 'bottom', 'icon-allow-overlap': true, 'text-field': ['get', 'n'], 'text-font': FB, 'text-size': 13 * Z, 'text-offset': [0, .3], 'text-anchor': 'top', 'text-allow-overlap': true }, paint: { 'text-color': '#12251f', 'text-halo-color': '#fff', 'text-halo-width': 2 } },
    { id: 'dot', type: 'circle', source: 'dot', paint: { 'circle-radius': 8, 'circle-color': '#257de0', 'circle-stroke-color': '#fff', 'circle-stroke-width': 3 } }
  ]
};
function icon(draw, w = 64, h = 64) { const c = document.createElement('canvas'); c.width = w; c.height = h; const g = c.getContext('2d'); g.textAlign = 'center'; g.textBaseline = 'middle'; draw(g); return g.getImageData(0, 0, w, h); }
const badge = (col, em) => icon(g => { g.fillStyle = col; g.strokeStyle = '#fff'; g.lineWidth = 4; g.beginPath(); g.arc(32, 32, 28, 0, 7); g.fill(); g.stroke(); g.font = '30px sans-serif'; g.fillText(em, 32, 34); });
const pin = (col, tx) => icon(g => { g.fillStyle = col; g.strokeStyle = '#fff'; g.lineWidth = 4; g.beginPath(); g.moveTo(32, 90); g.bezierCurveTo(26, 68, 4, 56, 4, 32); g.arc(32, 32, 28, Math.PI, 0); g.bezierCurveTo(60, 56, 38, 68, 32, 90); g.fill(); g.stroke(); g.fillStyle = '#fff'; g.font = '700 26px sans-serif'; g.fillText(tx, 32, 34); }, 64, 94);
export function createMap(ll) {
  const m = new maplibregl.Map({ container: 'map', style, center: ll, zoom: 14.6, pitch: 50, maxPitch: 75, attributionControl: false, fadeDuration: 150, canvasContextAttributes: { antialias: false }, pixelRatio: Math.min(devicePixelRatio || 1, 2) });
  m.on('error', e => console.warn('bản đồ:', e.error && e.error.message));
  m.addControl(new maplibregl.AttributionControl({ compact: true }), 'top-left');
  for (const [k, c, e] of [['cafe', '#7a4a22', '☕'], ['food', '#c2571a', '🍜'], ['bike', '#0b7a4b', '🔧'], ['water', '#1c6fa8', '💧']]) m.addImage(k, badge(c, e));
  m.addImage('A', pin('#0b7a4b', 'Đi')); m.addImage('B', pin('#c92a2a', 'Tới')); m.addImage('C', pin('#7a4fd0', 'Về'));
  return m;
}
export const line = lls => ({ type: 'Feature', properties: {}, geometry: { type: 'LineString', coordinates: lls } });
export const fc = f => ({ type: 'FeatureCollection', features: f });
