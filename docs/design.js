// Progetti, disegno degli elementi e creazione del file.
import { encodeFace, isHand, NAMES } from "./facekit.js?v=8";
import { techWidth, techDraw, techCan, drawIcon, ICONS } from "./tech.js?v=8";
export { ICONS };

export const DAYS = { it: ["DOM", "LUN", "MAR", "MER", "GIO", "VEN", "SAB"], en: ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"] };
const STRIP = ["-", ".", "/", ..."0123456789", ":"];
export const KINDS = {
  time: { name: "Ora", types: [7, 57, 58, 59, 60] }, seconds: { name: "Secondi", types: [61, 62], trial: true },
  weekday: { name: "Giorno", types: [15] }, date: { name: "Data", types: [14, 63, 64, 65, 66] },
  hands: { name: "Lancette", types: [1, 2, 3], trial: true }, text: { name: "Testo", types: [] },
  steps: { name: "Passi", types: [25], digits: 5, icons: ["👣", "👟", "🏃", "v:steps"] }, heart: { name: "Battito", types: [19], digits: 3, icons: ["❤️", "💓", "💙", "v:heart"] },
  battery: { name: "Batteria", types: [33], digits: 3, icons: ["🔋", "⚡️", "v:battery"] }, calories: { name: "Calorie", types: [30], digits: 4, icons: ["🔥", "🍎", "v:flame"], trial: true },
};
export const FONTS = {
  rounded: ["Arrotondato", "ui-rounded, 'SF Pro Rounded', system-ui, sans-serif"], standard: ["Standard", "system-ui, sans-serif"],
  condensed: ["Stretto", "'Avenir Next Condensed', 'Arial Narrow', sans-serif"], serif: ["Con grazie", "ui-serif, 'New York', Georgia, serif"],
  tech: ["Tecnico", "system-ui, sans-serif"],
  mono: ["Monospazio", "ui-monospace, Menlo, monospace"],
};
export const layerName = l => l.kind === "imported" ? NAMES[l.type] || `Elemento ${l.type}` : l.kind === "text" ? `“${l.text}”` : KINDS[l.kind].name;
const typesOf = l => l.kind === "imported" ? [l.type] : KINDS[l.kind].types;
export const canAdd = (p, kind) => !KINDS[kind].types.some(t => p.layers.some(l => typesOf(l).includes(t)));

const uid = () => Math.random().toString(36).slice(2, 10) + Date.now().toString(36);
export const layer = (kind, o) => ({ id: uid(), kind, x: 0, y: 0, size: 40, color: "#ffffff", accent: "#ffffff", font: "rounded", weight: 700, visible: true, ...o });

export function canvas(w, h) { const c = document.createElement("canvas"); c.width = w; c.height = h; return c; }
const context = c => c.getContext("2d", { willReadFrequently: true });

// ---- Testo -------------------------------------------------------------
const measure = context(canvas(1, 1));
const fontCache = new Map();
function fontFor(l) {
  const key = `${l.font}|${l.weight}|${l.size}`;
  if (!fontCache.has(key)) {
    const css = px => `${l.weight} ${px}px ${FONTS[l.font][1]}`;
    measure.font = css(200);
    const cap = measure.measureText("0").actualBoundingBoxAscent / 200;   // le cifre occupano l'82% della cella
    fontCache.set(key, { css: css(l.size * .82 / cap), cap: l.size * .82 });
  }
  return fontCache.get(key);
}
const useTech = (l, texts) => l.font === "tech" && texts.every(techCan);
function cell(l, texts) {
  if (useTech(l, texts)) { const w = Math.ceil(Math.max(...texts.map(t => techWidth(t, l.size * .82, l.weight)))) + 2; return Math.max(4, w + w % 2); }
  measure.font = fontFor(l).css; const w = Math.ceil(Math.max(...texts.map(t => measure.measureText(t).width))) + 2; return Math.max(4, w + w % 2); }
function glyphs(l, texts, w, color) {
  const f = fontFor(l), tech = useTech(l, texts);
  return texts.map(t => {
    const c = canvas(w, l.size), g = context(c);
    if (tech) { techDraw(g, t, w / 2, l.size * .09, l.size * .82, l.weight, color); return c; }
    g.font = f.css; g.textAlign = "center"; g.fillStyle = color;
    g.fillText(t, w / 2, (l.size + f.cap) / 2);
    return c;
  });
}

/** Emoji intera dentro una cella alta `size`: con le misure del testo verrebbe tagliata sopra e sotto. */
const isEmoji = t => /\p{Extended_Pictographic}/u.test(t);
function emoji(text, size, l) {
  const css = px => `${l.weight} ${px}px ${FONTS[l.font][1]}`;
  measure.font = css(100);
  const m = measure.measureText(text), px = size * .94 * 100 / (m.actualBoundingBoxAscent + m.actualBoundingBoxDescent), k = px / 100;
  const w = Math.ceil(Math.max(m.width, m.actualBoundingBoxLeft + m.actualBoundingBoxRight) * k) + 2, c = canvas(w + w % 2, size), g = context(c);
  g.font = css(px); g.fillStyle = l.color; g.textAlign = "center";
  g.fillText(text, c.width / 2, (size + (m.actualBoundingBoxAscent - m.actualBoundingBoxDescent) * k) / 2);
  return c;
}

// ---- Elementi → blocchi (le immagini sono canvas con trasparenza) ---------
const cache = new Map();
function relativeBlocks(p, l, base) {
  const { x, y, visible, id, ...look } = l, key = p.id + JSON.stringify([look, p.days]);
  if (cache.has(key)) return cache.get(key);
  if (cache.size > 60) cache.clear();
  const b = makeBlocks(p, l, base);
  cache.set(key, b);
  return b;
}
function makeBlocks(p, l, base) {
  if (l.kind === "imported") {
    const b = base?.blocks.find(b => b.type === l.type);
    if (!b) return [];
    return [{ ...b, x: 0, y: 0, frames: b.frames.map(f => {
      const c = canvas(f.w, f.h), g = context(c), d = g.createImageData(f.w, f.h);
      d.data.set(f.rgba);
      const q = d.data, t = l.tint && rgb(l.tint);
      for (let i = 0; i < q.length; i += 4) {
        if (!b.opaqueBlack && q[i] < 8 && q[i + 1] < 4 && q[i + 2] < 8) { q[i + 3] = 0; continue; }
        if (t) { const k = Math.max(q[i], q[i + 1], q[i + 2]) / 255; for (let j = 0; j < 3; j++) q[i + j] = t[j] * k; }
      }
      g.putImageData(d, 0, 0);
      return c;
    }) }];
  }
  if (l.kind === "hands") {
    const n = l.size, hand = (type, len, tail, w, color) => {
      const h = len + tail, c = canvas(w, h), g = context(c);
      g.strokeStyle = color; g.lineWidth = w - 1; g.lineCap = "round";
      g.beginPath(); g.moveTo(w / 2, w / 2); g.lineTo(w / 2, h - w / 2); g.stroke();
      return { type, x: 0, y: 0, frames: [c], hand: [h, len, w] };
    };
    return [hand(1, Math.round(n * .62), Math.round(n * .1), 12, l.color), hand(2, n, Math.round(n * .1), 8, l.color), hand(3, n, Math.round(n * .2), 4, l.accent)];
  }
  if (l.kind === "text") { const t = l.text || " "; if (isEmoji(t)) return [{ type: 0, x: 0, y: 0, frames: [emoji(t, l.size, l)] }]; return [{ type: 0, x: 0, y: 0, frames: glyphs(l, [t], cell(l, [t]), l.color) }]; }
  if (l.kind === "weekday") { const d = DAYS[p.days], f = glyphs(l, d, cell(l, d), l.color); return [{ type: 15, x: 0, y: 0, frames: [...f, ...f] }]; }
  const w = cell(l, STRIP.slice(3, 13)), strip = c => glyphs(l, STRIP, w, c), one = strip(l.color), at = (type, x, y, frames) => ({ type, x, y, frames });
  if (l.kind === "time") {
    const two = l.accent === l.color ? one : strip(l.accent), s = l.stacked ? 0 : cell(l, [":"]), mx = l.stacked ? 0 : w * 2 + s, my = l.stacked ? l.size : 0;
    const out = [at(57, 0, 0, one), at(58, w, 0, one), at(59, mx, my, two), at(60, mx + w, my, two)];
    if (!l.stacked) out.push(at(7, w * 2, 0, glyphs(l, [":"], s, l.color)));
    return out;
  }
  if (l.kind === "seconds") return [at(61, 0, 0, one), at(62, w, 0, one)];
  if (l.kind === "date") {
    const s = cell(l, ["/"]), second = w * 2 + s, d = l.monthFirst ? second : 0, m = l.monthFirst ? 0 : second;
    return [at(65, d, 0, one), at(66, d + w, 0, one), at(14, w * 2, 0, glyphs(l, ["/"], s, l.color)), at(63, m, 0, one), at(64, m + w, 0, one)];
  }
  const number = at(KINDS[l.kind].types[0], 0, 0, one);
  if (!l.icon) return [number];
  // L'icona è centrata sul numero e si muove insieme a lui; nel file finisce nello sfondo.
  let c;
  if (l.icon.startsWith("v:")) { const n = Math.round(l.size * .84); c = canvas(n + n % 2, n); drawIcon(context(c), l.icon, c.width, n, l.accent); }
  else c = emoji(l.icon, Math.round(l.size * 1.1), l);
  const nw = w * KINDS[l.kind].digits, W = Math.max(nw, c.width), gap = Math.round(l.size * .1);
  number.x = Math.round((W - nw) / 2); number.y = l.iconBelow ? 0 : c.height + gap;
  return [at(0, Math.round((W - c.width) / 2), l.iconBelow ? l.size + gap : 0, [c]), number];
}

const COUNT = { 4: 2, 5: 2, 6: 2, 11: 2, 13: 2, 19: 3, 21: 3, 25: 5, 27: 4, 30: 4, 33: 3, 47: 5 };
/** Numeri che l'S10 mostra senza zeri iniziali e centrati nel loro spazio (visto su un orologio reale). */
const CENTERED = new Set([19, 25, 30, 33]);
/** Punto fermo del numero quando si aggiunge o toglie l'icona. */
export function setIcon(p, l, base, change) {
  const pos = () => { const b = relativeBlocks(p, l, base).find(b => b.type); return [l.x + b.x, l.y + b.y]; };
  const [x, y] = pos(); change();
  const [nx, ny] = pos(); l.x += x - nx; l.y += y - ny; clampLayer(p, l, base);
}
/** Riquadro dell'elemento rispetto a x/y; per le lancette x/y è il centro. */
export function box(p, l, base) {
  const b = relativeBlocks(p, l, base);
  if (b.some(k => isHand(k.type))) return { x: -22, y: -22, w: 44, h: 44, hand: true };
  return { x: 0, y: 0, w: Math.max(4, ...b.map(k => k.x + k.frames[0].width * (COUNT[k.type] || 1))), h: Math.max(4, ...b.map(k => k.y + k.frames[0].height)) };
}
export function clampLayer(p, l, base) {
  const k = box(p, l, base), lim = (v, max) => Math.round(Math.max(0, Math.min(Math.max(0, max), v)));
  l.x = lim(l.x, k.hand ? p.width - 1 : p.width - k.w); l.y = lim(l.y, k.hand ? p.height - 1 : p.height - k.h);
}
export function centerLayer(p, l, base) { const k = box(p, l, base); l.x = k.hand ? Math.round(p.width / 2) : Math.round((p.width - k.w) / 2); }

// ---- Anteprima ---------------------------------------------------------
export function sample(date) {
  return { h: date.getHours(), m: date.getMinutes(), s: date.getSeconds(), d: date.getDate(), mo: date.getMonth() + 1, y: date.getFullYear(), wd: date.getDay(), steps: 6421, heart: 72, batt: 85, cal: 312 };
}
const FIXED = { h: 10, m: 8, s: 36, d: 26, mo: 12, y: 2026, wd: 6, steps: 6421, heart: 72, batt: 85, cal: 312 };
function indices(b, s) {
  const last = b.frames.length - 1, zero = b.frames.length === 14 ? 3 : 0, cap = i => Math.max(0, Math.min(last, i));
  const num = (v, n) => [...String(v).padStart(n, "0")].map(c => cap(+c + zero)), dig = (v, k) => [cap(Math.floor(v / k) % 10 + zero)];
  switch (b.type) {
    case 4: return num(s.h, 2); case 5: return num(s.m, 2); case 6: return num(s.s, 2); case 11: return num(s.mo, 2); case 12: return [cap(s.mo - 1)];
    case 13: return num(s.d, 2); case 15: return [cap(s.wd + (last >= 13 ? 7 : 0))]; case 16: return [cap((s.h < 12 ? 0 : 1) + (last >= 3 ? 2 : 0))];
    case 8: return [cap(Math.floor(last * s.batt / 100))];
    case 19: return num(s.heart, 0); case 25: return num(s.steps, 0); case 30: return num(s.cal, 0); case 33: return num(s.batt, 0);
    case 21: return num(21, 3); case 27: return num(s.y, 4); case 47: return num(470, 5);
    case 57: return dig(s.h, 10); case 58: return dig(s.h, 1); case 59: return dig(s.m, 10); case 60: return dig(s.m, 1); case 61: return dig(s.s, 10); case 62: return dig(s.s, 1);
    case 63: return dig(s.mo, 10); case 64: return dig(s.mo, 1); case 65: return dig(s.d, 10); case 66: return dig(s.d, 1);
  }
  if (b.type >= 35 && b.type <= 37) return dig(s.heart, 10 ** (37 - b.type));
  if (b.type >= 38 && b.type <= 42) return dig(s.steps, 10 ** (42 - b.type));
  if (b.type >= 43 && b.type <= 46) return dig(s.cal, 10 ** (46 - b.type));
  return [0];
}
function drawLayer(g, p, l, base, s, staticOnly = false) {
  for (const b of relativeBlocks(p, l, base)) {
    if (staticOnly && b.type) continue;
    if (isHand(b.type)) {
      const deg = b.type === 1 ? (s.h % 12 + s.m / 60) * 30 : b.type === 2 ? s.m * 6 : s.s * 6;
      g.save(); g.translate(l.x, l.y); g.rotate(deg * Math.PI / 180); g.drawImage(b.frames[0], -b.hand[2] / 2, -b.hand[1]); g.restore();
      continue;
    }
    const shown = indices(b, s);
    let x = l.x + b.x;
    if (CENTERED.has(b.type)) x += Math.round((COUNT[b.type] - shown.length) * b.frames[0].width / 2);
    for (const i of shown) { g.drawImage(b.frames[i], x, l.y + b.y); x += b.frames[i].width; }
  }
}
/**
 * Lo schermo ha 32/64 livelli per colore: senza correzione una sfumatura mostra fasce larghe.
 * L'errore di ogni riga passa alla successiva; le righe restano uniformi, quindi il file non cresce.
 */
function drawGradient(g, W, H, from, to, top0 = 0) {
  const err = [0, .33, -.33], a = rgb(from), b = rgb(to);
  for (let y = 0; y < H; y++) {
    const c = [0, 1, 2].map(k => {
      const top = k === 1 ? 63 : 31, want = (a[k] + (b[k] - a[k]) * y / Math.max(1, H - 1)) * top / 255 + err[k];
      const level = Math.max(0, Math.min(top, Math.round(want)));
      err[k] = Math.max(-.5, Math.min(.5, want - level));
      return Math.round(level * 255 / top);
    });
    g.fillStyle = `rgb(${c})`; g.fillRect(0, top0 + y, W, 1);
  }
}
const shade = (hex, k) => "#" + rgb(hex).map(v => Math.max(0, Math.min(255, Math.round(v * k))).toString(16).padStart(2, "0")).join("");
/** Fondo ispirato a una ghiera sportiva in titanio: tacche, triangoli, doppi segni e piastra smussata. */
function drawTitanium(g, W, H, accent, metal) {
  drawGradient(g, W, H, "#0b1019", "#020304");
  g.save(); g.scale(W / 360, H / 360);
  for (let i = 0; i < 60; i++) {
    if (Math.min(i % 15, 15 - i % 15) < 2) continue;              // spazio per i quattro segni rossi
    const five = i % 5 === 0;
    g.save(); g.translate(180, 180); g.rotate(i * Math.PI / 30);
    g.fillStyle = five ? "#e8eaee" : shade(metal, .9); g.fillRect(five ? -2 : -1, -174, five ? 4 : 2, five ? 14 : 8); g.restore();
  }
  g.fillStyle = g.strokeStyle = accent;
  g.beginPath(); g.moveTo(180, 8); g.lineTo(191, 27); g.lineTo(169, 27); g.closePath(); g.fill();
  g.lineWidth = 3; g.lineJoin = "miter"; g.beginPath(); g.moveTo(180, 350); g.lineTo(189, 335); g.lineTo(171, 335); g.closePath(); g.stroke();
  for (const x of [6, 336]) { g.fillRect(x, 172, 18, 4); g.fillRect(x, 184, 18, 4); }
  const plate = (o = 0) => { g.beginPath(); [[58, 106], [302, 106], [326, 130], [326, 194], [302, 218], [58, 218], [34, 194], [34, 130]].forEach(([x, y]) => g.lineTo(x + Math.sign(180 - x) * o, y + Math.sign(162 - y) * o)); g.closePath(); };
  g.save(); plate(); g.clip(); drawGradient(g, 360, 113, shade(metal, .78), shade(metal, .3), 106); g.restore();
  g.lineWidth = 2; g.strokeStyle = shade(metal, 1.45); plate(1); g.stroke();
  g.fillStyle = accent; for (const y of [105, 215]) g.fillRect(150, y, 60, 4);
  g.restore();
}
/** Fondo da abito: anello sottile in metallo satinato, filetto interno e dodici punti discreti. */
function drawElegant(g, W, H, metal, dial, accent = metal) {
  drawGradient(g, W, H, shade(dial, 1.15), shade(dial, .3));
  g.save(); g.scale(W / 360, H / 360); g.translate(180, 180);
  g.lineWidth = 6;
  for (let i = 0; i < 240; i++) {                                 // riflessi del metallo lungo l'anello
    const t = i / 240 * 2 * Math.PI;
    g.strokeStyle = shade(metal, .72 + .34 * Math.cos(2 * t + .9) ** 2 + .12 * Math.cos(3 * t));
    g.beginPath(); g.arc(0, 0, 172, t, t + .032); g.stroke();
  }
  g.lineWidth = 1.5; g.strokeStyle = shade(metal, .5); g.beginPath(); g.arc(0, 0, 163, 0, 7); g.stroke();
  for (let i = 0; i < 12; i++) { const t = i * Math.PI / 6; g.fillStyle = i ? shade(metal, i % 3 ? .75 : 1.05) : accent; g.beginPath(); g.arc(152 * Math.sin(t), -152 * Math.cos(t), i % 3 ? 1.8 : 3, 0, 7); g.fill(); }
  g.fillStyle = accent === metal ? shade(metal, .7) : accent; g.fillRect(-30, 62, 60, 1.5);
  g.restore();
}
function drawBackground(g, p, res) {
  const b = p.background, W = p.width, H = p.height;
  g.fillStyle = "#000"; g.fillRect(0, 0, W, H);
  if (b.kind === "solid") { g.fillStyle = b.a; g.fillRect(0, 0, W, H); }
  if (b.kind === "gradient") drawGradient(g, W, H, b.a, b.b);
  if (b.kind === "elegant") drawElegant(g, W, H, b.a, b.b, b.c || b.a);
  if (b.kind === "titanium") drawTitanium(g, W, H, b.a, b.b);
  if (b.kind === "photo" && res.photo) {
    const i = res.photo, k = Math.max(W / i.width, H / i.height), w = i.width * k, h = i.height * k;
    g.drawImage(i, (W - w) / 2, (H - h) / 2, w, h);
    if (b.dim) { g.fillStyle = `rgba(0,0,0,${b.dim / 100})`; g.fillRect(0, 0, W, H); }
  }
  if (b.kind === "original") {
    const o = res.base?.blocks.find(k => k.type === 17), f = o?.frames[0];
    if (f) { const c = canvas(f.w, f.h), d = context(c).createImageData(f.w, f.h); d.data.set(f.rgba); context(c).putImageData(d, 0, 0); g.drawImage(c, o.x, o.y); }
  }
}
const drawOrder = p => p.layers.filter(l => l.visible).sort((a, b) => (a.kind === "text" ? 0 : a.kind === "hands" || (a.kind === "imported" && isHand(a.type)) ? 2 : 1) - (b.kind === "text" ? 0 : b.kind === "hands" || (b.kind === "imported" && isHand(b.type)) ? 2 : 1));
export function render(c, p, res, s = FIXED) {
  if (c.width !== p.width || c.height !== p.height) { c.width = p.width; c.height = p.height; }
  const g = context(c);
  drawBackground(g, p, res);
  for (const l of drawOrder(p)) drawLayer(g, p, l, res.base, s);
}

// ---- File --------------------------------------------------------------
const rgb = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16));
const pixels = c => ({ w: c.width, h: c.height, rgba: context(c).getImageData(0, 0, c.width, c.height).data });
/** Il formato non ha trasparenza parziale: i bordi si fondono con lo sfondo e il nero puro diventa «vuoto». */
function flatten(c, under) {
  const f = pixels(c), out = new Uint8ClampedArray(f.rgba.length);
  for (let i = 0; i < f.w * f.h; i++) {
    const a = f.rgba[i * 4 + 3]; out[i * 4 + 3] = 255;
    if (a < 8) continue;
    const u = under(i % f.w, Math.floor(i / f.w));
    for (let k = 0; k < 3; k++) out[i * 4 + k] = (f.rgba[i * 4 + k] * a + u[k] * (255 - a)) / 255;
    if (out[i * 4] < 8 && out[i * 4 + 1] < 4 && out[i * 4 + 2] < 8) { out[i * 4] = 8; out[i * 4 + 1] = 4; out[i * 4 + 2] = 8; }
  }
  return { w: f.w, h: f.h, rgba: out };
}
/** `compact`: le immagini uguali vengono scritte una volta sola (file più piccolo, invio più rapido). */
export function buildFile(p, res, version, max, compact = false) {
  const bgc = canvas(p.width, p.height), g = context(bgc), full = canvas(p.width, p.height);
  drawBackground(g, p, res);
  const layers = drawOrder(p);
  for (const l of layers) {
    const k = box(p, l, res.base);
    if (!k.hand && (l.x < 0 || l.y < 0 || l.x + k.w > p.width || l.y + k.h > p.height)) throw new Error(`${layerName(l)} esce dallo schermo: spostalo o rimpiccioliscilo.`);
    drawLayer(g, p, l, res.base, FIXED, true);
  }
  render(full, p, res);
  const bg = pixels(bgc);
  const average = (x0, y0, w, h) => {
    const t = [0, 0, 0]; let n = 0;
    for (let y = Math.max(0, y0); y < Math.min(p.height, y0 + h); y++) for (let x = Math.max(0, x0); x < Math.min(p.width, x0 + w); x++, n++) for (let k = 0; k < 3; k++) t[k] += bg.rgba[(y * p.width + x) * 4 + k];
    return t.map(v => v / Math.max(1, n));
  };
  let size = 0;
  // 1. qualità piena  2. immagini uguali condivise  3-4. anche anteprima ridotta a 1/2 e 1/3
  for (let step = compact ? 2 : 1; step <= 4; step++) {
    const share = step > 1, div = Math.max(1, step - 1), blocks = [];
    for (const l of layers) { const k = box(p, l, res.base), avg = average(l.x + k.x, l.y + k.y, k.w, k.h); for (const b of relativeBlocks(p, l, res.base)) {
      if (!b.type) continue;                         // testi e icone sono già nello sfondo
      const x = l.x + b.x, y = l.y + b.y, flat = share || isHand(b.type);
      const under = flat ? () => avg : (i, j) => { const o = (Math.min(p.height - 1, y + j) * p.width + Math.min(p.width - 1, x + i)) * 4; return [bg.rgba[o], bg.rgba[o + 1], bg.rgba[o + 2]]; };
      const done = new Map(), frames = b.frames.map(f => { if (!done.has(f)) done.set(f, b.opaqueBlack ? pixels(f) : flatten(f, under)); return done.get(f); });
      blocks.push({ ...b, x, y, frames });
    } }
    let thumb = full;
    if (div > 1) { thumb = canvas(2 * Math.floor(p.width / div / 2), Math.floor(p.height / div)); context(thumb).drawImage(full, 0, 0, thumb.width, thumb.height); }
    blocks.push({ type: 17, x: 0, y: 0, frames: [bg] }, { type: 10, x: 0, y: 0, frames: [pixels(thumb)] });
    const file = encodeFace({ width: p.width, height: p.height, version, blocks }, share);
    if (file.length <= max) return file;
    size = file.length;
  }
  throw new Error(`Il quadrante pesa ${Math.round(size / 1024)} KB, il massimo è ${Math.round(max / 1024)} KB. Rimpicciolisci l'ora o togli un elemento.`);
}

// ---- Modelli -----------------------------------------------------------
/** Pensati per 360×360; qui x è il centro dell'elemento. */
const TEMPLATES = {
  Notte: () => [{ kind: "elegant", a: "#8f8c88", b: "#15171b", c: "#e0302a" }, [
    layer("weekday", { x: 127, y: 72, size: 28, color: "#e0302a", font: "standard", weight: 500 }), layer("date", { x: 224, y: 72, size: 28, color: "#d5d5d8", font: "standard", weight: 300 }),
    layer("time", { x: 180, y: 126, size: 82, font: "standard", weight: 300 }),
    ...[["heart", 106, 230], ["battery", 254, 230], ["steps", 180, 258]].map(([kind, x, y]) => layer(kind, { x, y, size: 28, font: "standard", weight: 500, icon: `v:${kind}`, accent: "#e0302a" }))]],
  Sera: () => [{ kind: "elegant", a: "#dcc49a", b: "#17303a" }, [
    layer("weekday", { x: 127, y: 72, size: 28, color: "#dcc49a", font: "standard", weight: 500 }), layer("date", { x: 224, y: 72, size: 28, color: "#f4efe6", font: "standard", weight: 300 }),
    layer("time", { x: 180, y: 126, size: 82, color: "#f4efe6", accent: "#f4efe6", font: "standard", weight: 300 }),
    layer("heart", { x: 106, y: 230, size: 28, color: "#f4efe6", font: "standard", weight: 500, icon: "v:heart", accent: "#dcc49a" }),
    layer("battery", { x: 254, y: 230, size: 28, color: "#f4efe6", font: "standard", weight: 500, icon: "v:battery", accent: "#dcc49a" }),
    layer("steps", { x: 180, y: 258, size: 28, color: "#f4efe6", font: "standard", weight: 500, icon: "v:steps", accent: "#dcc49a" })]],
  Titanio: () => [{ kind: "titanium", a: "#f03a2a", b: "#77736c" }, [
    layer("weekday", { x: 126, y: 58, size: 30, color: "#f03a2a", font: "tech" }), layer("date", { x: 223, y: 58, size: 30, font: "tech" }),
    layer("time", { x: 180, y: 118, size: 88, font: "tech", weight: 900, accent: "#f03a2a" }),
    layer("heart", { x: 98, y: 231, size: 32, font: "tech", icon: "v:heart", accent: "#f03a2a" }), layer("battery", { x: 262, y: 231, size: 32, font: "tech", icon: "v:battery", accent: "#f03a2a" }),
    layer("steps", { x: 180, y: 262, size: 32, font: "tech", icon: "v:steps", accent: "#f03a2a" })]],
  Digitale: () => [{ kind: "gradient", a: "#0a182c", b: "#083c4a" }, [
    layer("time", { x: 180, y: 128, size: 78, accent: "#96dcff" }), layer("weekday", { x: 116, y: 222, size: 28, color: "#96dcff", weight: 500 }), layer("date", { x: 222, y: 222, size: 28, weight: 500 })]],
  Impilato: () => [{ kind: "solid", a: "#000000", b: "#000000" }, [
    layer("time", { x: 160, y: 78, size: 102, accent: "#ff6b4a", weight: 900, stacked: true }), layer("weekday", { x: 288, y: 168, size: 26, color: "#aab0ba" })]],
  Analogico: () => [{ kind: "gradient", a: "#22242a", b: "#0c0c10" }, [
    ...[["12", 180, 16], ["3", 332, 163], ["6", 180, 310], ["9", 28, 163]].map(([text, x, y]) => layer("text", { text, x, y, size: 34, color: "#aab0ba", font: "standard" })),
    layer("weekday", { x: 180, y: 244, size: 24, color: "#ff6b4a", font: "standard" }), layer("hands", { x: 180, y: 180, size: 130, accent: "#ff6b4a" })]],
  Sport: () => [{ kind: "solid", a: "#0e1014", b: "#000000" }, [
    layer("weekday", { x: 180, y: 32, size: 24, color: "#aab0ba" }), layer("time", { x: 180, y: 66, size: 80, color: "#c6ff4d", font: "condensed", weight: 900 }),
    layer("steps", { x: 180, y: 160, size: 44, font: "condensed" }), layer("text", { text: "PASSI", x: 180, y: 204, size: 20, color: "#aab0ba" }),
    layer("heart", { x: 118, y: 240, size: 38, color: "#ff6b4a", font: "condensed" }), layer("text", { text: "BPM", x: 118, y: 279, size: 20, color: "#aab0ba" }),
    layer("battery", { x: 242, y: 240, size: 38, color: "#c6ff4d", font: "condensed" }), layer("text", { text: "BATT", x: 242, y: 279, size: 20, color: "#aab0ba" })]],
};
export const templates = Object.keys(TEMPLATES);
export function fromTemplate(name, W = 360, H = 360) {
  const [background, layers] = TEMPLATES[name](), p = { id: uid(), name, width: W, height: H, days: "it", background, layers };
  const k = Math.min(W, H) / 360;
  for (const l of layers) {
    l.size = Math.max(12, Math.round(l.size * k)); l.x = Math.round(l.x * W / 360); l.y = Math.round(l.y * H / 360);
    if (l.kind !== "hands") l.x = Math.round(l.x - box(p, l).w / 2);
    clampLayer(p, l);
  }
  return p;
}
export function fromImport(name, face) {
  const has = face.blocks.some(b => b.type === 17);
  return { id: uid(), name, width: face.width, height: face.height, days: "it", background: { kind: has ? "original" : "solid", a: "#000000", b: "#000000" },
    layers: face.blocks.filter(b => b.type !== 17 && b.type !== 10).map(b => ({ ...layer("imported", { type: b.type, tint: "" }), x: b.x, y: b.y })) };
}
