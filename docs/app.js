import { decodeFace } from "./facekit.js?v=7";
import * as D from "./design.js?v=7";
import { Watch } from "./watch.js?v=7";

const $ = s => document.querySelector(s);
function el(tag, props = {}, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) k in e && k !== "list" ? e[k] = v : e.setAttribute(k, v);
  e.append(...kids.flat().filter(k => k != null && k !== false));
  return e;
}
const btn = (text, onclick, cls = "") => el("button", { className: `btn ${cls}`, onclick }, text);
const row = (label, ...kids) => el("label", { className: "row" }, el("span", {}, label), ...kids);

let toastTimer;
function toast(s) { $("#toast").textContent = s; $("#toast").hidden = false; clearTimeout(toastTimer); toastTimer = setTimeout(() => { $("#toast").hidden = true; }, 4500); }
const guard = f => async (...a) => { try { await f(...a); } catch (e) { toast(e.message || String(e)); } };

// ---- Archivio (IndexedDB, con ripiego in memoria) --------------------------
const memory = new Map();
const db = new Promise(ok => {
  try {
    const r = indexedDB.open("quadro", 1);
    r.onupgradeneeded = () => r.result.createObjectStore("faces", { keyPath: "id" });
    r.onsuccess = () => ok(r.result); r.onerror = () => ok(null);
  } catch { ok(null); }
});
async function store(mode, f) {
  const d = await db; if (!d) return null;
  return new Promise((ok, no) => { const q = f(d.transaction("faces", mode).objectStore("faces")); q.onsuccess = () => ok(q.result); q.onerror = () => no(q.error); });
}
async function save() {
  const item = { id: p.id, project: structuredClone(p), photo: res.photoBlob || null, bin: res.bin || null, at: Date.now() };
  memory.set(p.id, item);
  try { await store("readwrite", s => s.put(item)); } catch {}
}
let saveTimer; const saveSoon = () => { clearTimeout(saveTimer); saveTimer = setTimeout(save, 400); };
// Copia esatta dell'ultimo quadrante arrivato sull'orologio: il protocollo non permette di rileggerlo.
const LAST = "@last";
let last = null;
async function rememberSent(file) {
  last = { id: LAST, file, project: structuredClone(p), photo: res.photoBlob || null, bin: res.bin || null, dial: watch.config?.dial ?? 0xFFFFFFFE, at: Date.now() };
  try { await store("readwrite", s => s.put(last)); } catch {}
}
async function all() {
  let list; try { list = await store("readonly", s => s.getAll()); } catch {}
  return (list || [...memory.values()]).filter(i => i.id !== LAST).sort((a, b) => b.at - a.at);
}

// ---- Stato -------------------------------------------------------------
let p, res = {}, selected = null, tab = "layers", sending = null, sent = null, speed = "normal";
const watch = new Watch(() => { if (tab === "watch") panel(); });
const layerNow = () => p.layers.find(l => l.id === selected);

async function loadImage(blob) {
  const url = URL.createObjectURL(blob);
  try { const i = new Image(); i.src = url; await i.decode(); return i; }
  catch { throw new Error("Non riesco a leggere questa foto."); }
  finally { setTimeout(() => URL.revokeObjectURL(url), 1000); }
}
async function resources(item) {
  const r = { photoBlob: item.photo, bin: item.bin };
  if (item.photo) r.photo = await loadImage(item.photo).catch(() => null);
  if (item.bin) r.base = decodeFace(item.bin);
  return r;
}
async function open(item) { res = await resources(item); p = structuredClone(item.project); selected = null; sent = null; refresh(); }

function refresh() { draw(); panel(); }
function changed(rebuild = false) { sent = null; draw(); saveSoon(); if (rebuild) panel(); }

function draw() {
  const c = $("#face");
  D.render(c, p, res, D.sample(new Date()));
  c.className = p.width === p.height ? "round" : "";
  const l = layerNow();
  if (l && l.visible) {
    const k = D.box(p, l, res.base), g = c.getContext("2d");
    g.save(); g.strokeStyle = "#ff7a3c"; g.lineWidth = 2; g.setLineDash([7, 5]); g.strokeRect(l.x + k.x + 1, l.y + k.y + 1, k.w - 2, k.h - 2); g.restore();
  }
}
setInterval(() => { if (!sending && !drag) draw(); }, 1000);

// ---- Trascinamento -----------------------------------------------------
let drag = null;
const face = $("#face");
const point = e => { const r = face.getBoundingClientRect(); return [(e.clientX - r.left) * p.width / r.width, (e.clientY - r.top) * p.height / r.height]; };
face.addEventListener("pointerdown", e => {
  if (sending) return;
  const [x, y] = point(e), pad = 8;
  const hit = [...p.layers].reverse().find(l => { if (!l.visible) return false; const k = D.box(p, l, res.base); return x >= l.x + k.x - pad && x <= l.x + k.x + k.w + pad && y >= l.y + k.y - pad && y <= l.y + k.y + k.h + pad; });
  selected = hit?.id ?? null;
  if (hit) { drag = { dx: x - hit.x, dy: y - hit.y, moved: false }; face.setPointerCapture(e.pointerId); if (tab !== "layers") tab = "layers"; }
  refresh();
});
face.addEventListener("pointermove", e => {
  const l = layerNow(); if (!drag || !l) return;
  const [x, y] = point(e), k = D.box(p, l, res.base);
  l.x = x - drag.dx; l.y = y - drag.dy;
  const cx = l.x + k.x + k.w / 2, cy = l.y + k.y + k.h / 2;
  if (Math.abs(cx - p.width / 2) < 5) l.x += p.width / 2 - cx;
  if (Math.abs(cy - p.height / 2) < 5) l.y += p.height / 2 - cy;
  D.clampLayer(p, l, res.base); drag.moved = true; sent = null; draw();
});
for (const n of ["pointerup", "pointercancel"]) face.addEventListener(n, () => { if (drag?.moved) { saveSoon(); panel(); } drag = null; });

// ---- Pannelli ----------------------------------------------------------
function panel() {
  document.querySelectorAll("nav button").forEach(b => b.setAttribute("aria-selected", b.dataset.tab === tab));
  $("#panel").replaceChildren(...{ layers: layersPanel, background: backgroundPanel, watch: watchPanel }[tab]());
}
document.querySelectorAll("nav button").forEach(b => { b.onclick = () => { tab = b.dataset.tab; panel(); }; });

const color = (label, get, set) => row(label, el("input", { type: "color", value: get(), oninput: e => { set(e.target.value); changed(); } }));
const select = (label, options, value, set) => row(label, el("select", { onchange: e => { set(e.target.value); changed(true); } }, Object.entries(options).map(([v, t]) => el("option", { value: v, selected: v === String(value) }, t))));
const check = (label, value, set) => row(label, el("input", { type: "checkbox", checked: value, onchange: e => { set(e.target.checked); changed(true); } }));

function layersPanel() {
  const l = layerNow(), out = [];
  if (l) out.push(inspector(l));
  out.push(el("section", {}, el("h2", {}, "Elementi"),
    p.layers.length ? el("div", { className: "chips" }, p.layers.map(k => el("button", { className: k.visible ? "" : "off", "aria-pressed": String(k.id === selected), onclick: () => { selected = k.id === selected ? null : k.id; refresh(); } }, D.layerName(k)))) : el("p", { className: "muted" }, "Nessun elemento."),
    el("p", { className: "muted", style: "margin:12px 0 0" }, "Tocca un elemento per modificarlo, trascinalo sul quadrante per spostarlo.")));
  const free = Object.keys(D.KINDS).filter(k => D.canAdd(p, k));
  out.push(el("section", {}, el("h2", {}, "Aggiungi"),
    el("div", { className: "chips" }, free.map(k => el("button", { onclick: () => add(k) }, `+ ${D.KINDS[k].name}${D.KINDS[k].trial ? " *" : ""}`))),
    free.some(k => D.KINDS[k].trial) && el("p", { className: "muted", style: "margin:12px 0 0" }, "* Sperimentale: da provare sul tuo orologio.")));
  out.push(el("section", {}, row("Nome", el("input", { type: "text", value: p.name, maxLength: 40, oninput: e => { p.name = e.target.value; saveSoon(); } })),
    select("Giorni", { it: "Italiano", en: "Inglese" }, p.days, v => { p.days = v; })));
  return out;
}

function add(kind) {
  const side = Math.min(p.width, p.height), o = { y: Math.round(p.height / 2), size: Math.round(side * (kind === "hands" ? .36 : kind === "time" ? .2 : .1)) };
  if (kind === "hands") o.accent = "#ff6b4a";
  if (kind === "text") o.text = "Testo";
  if (D.KINDS[kind].icons) o.icon = D.KINDS[kind].icons[0];
  const l = D.layer(kind, o);
  p.layers.push(l); D.centerLayer(p, l, res.base); D.clampLayer(p, l, res.base); selected = l.id; changed(true);
}

function inspector(l) {
  const side = Math.min(p.width, p.height), fit = () => D.clampLayer(p, l, res.base);
  const range = l.kind === "hands" ? [40, Math.min(200, side / 2)] : l.kind === "time" ? [24, side * .4] : [14, side * .25];
  const sizeText = el("span", {}, `Grandezza ${l.size}`);
  const nudge = (t, name, x, y) => el("button", { "aria-label": name, onclick: () => { l.x += x; l.y += y; fit(); changed(); } }, t);
  const hand = l.kind === "hands", imp = l.kind === "imported", icons = D.KINDS[l.kind]?.icons;
  return el("section", {}, el("h2", {}, D.layerName(l)),
    l.kind === "text" && row("Testo", el("input", { type: "text", value: l.text, maxLength: 24, oninput: e => { l.text = e.target.value; fit(); changed(); } })),
    !imp && el("label", { className: "row" }, sizeText, el("input", { type: "range", min: range[0], max: Math.floor(range[1]), value: l.size, oninput: e => { l.size = +e.target.value; sizeText.textContent = `Grandezza ${l.size}`; fit(); changed(); } })),
    !imp && color(l.kind === "time" ? "Colore ore" : "Colore", () => l.color, v => { l.color = v; }),
    (l.kind === "time" || hand) && color(hand ? "Lancetta secondi" : "Colore minuti", () => l.accent, v => { l.accent = v; }),
    !imp && !hand && select("Carattere", Object.fromEntries(Object.entries(D.FONTS).map(([k, v]) => [k, v[0]])), l.font, v => { l.font = v; fit(); }),
    !imp && !hand && select("Spessore", { 300: "Sottile", 500: "Normale", 700: "Grassetto", 900: "Nero" }, l.weight, v => { l.weight = +v; fit(); }),
    l.kind === "time" && check("Minuti sotto le ore", !!l.stacked, v => { l.stacked = v; fit(); }),
    icons && select("Icona", { "": "Nessuna", ...Object.fromEntries(icons.map(i => [i, D.ICONS[i] || i])) }, l.icon || "", v => D.setIcon(p, l, res.base, () => { l.icon = v; })),
    icons && l.icon?.startsWith("v:") && color("Colore icona", () => l.accent, v => { l.accent = v; }),
    icons && l.icon && check("Icona sotto il numero", !!l.iconBelow, v => D.setIcon(p, l, res.base, () => { l.iconBelow = v; })),
    l.kind === "date" && check("Prima il mese", !!l.monthFirst, v => { l.monthFirst = v; }),
    imp && check("Ricolora", !!l.tint, v => { l.tint = v ? "#ffa03c" : ""; }),
    imp && l.tint && color("Colore", () => l.tint, v => { l.tint = v; }),
    el("div", { className: "row" }, el("span", {}, "Sposta"), el("div", { className: "nudge" }, nudge("←", "Sinistra", -1, 0), nudge("→", "Destra", 1, 0), nudge("↑", "Su", 0, -1), nudge("↓", "Giù", 0, 1))),
    check("Visibile", l.visible, v => { l.visible = v; }),
    btn("Centra in orizzontale", () => { D.centerLayer(p, l, res.base); changed(); }, "second"),
    btn("Rimuovi", () => { p.layers = p.layers.filter(k => k !== l); selected = null; changed(true); }, "danger"));
}

function backgroundPanel() {
  const b = p.background, original = res.base?.blocks.some(k => k.type === 17);
  const kinds = { solid: "Tinta", gradient: "Sfumatura", titanium: "Titanio", elegant: "Anello", photo: "Foto", ...(original ? { original: "Originale" } : {}) };
  return [el("section", {}, el("h2", {}, "Sfondo"),
    el("div", { className: "chips" }, Object.entries(kinds).map(([k, t]) => el("button", { "aria-pressed": String(b.kind === k), onclick: () => { b.kind = k; if (k === "titanium") { b.a = "#f03a2a"; b.b = "#77736c"; } if (k === "elegant") { b.a = "#dcc49a"; b.b = "#17303a"; b.c = "#dcc49a"; } changed(true); if (k === "photo" && !res.photo) $("#photoInput").click(); } }, t))),
    b.kind === "solid" && color("Colore", () => b.a, v => { b.a = v; }),
    b.kind === "gradient" && [color("In alto", () => b.a, v => { b.a = v; }), color("In basso", () => b.b, v => { b.b = v; })],
    b.kind === "titanium" && [color("Dettagli", () => b.a, v => { b.a = v; }), color("Metallo", () => b.b, v => { b.b = v; })],
    b.kind === "elegant" && [color("Anello", () => b.a, v => { b.a = v; }), color("Fondo", () => b.b, v => { b.b = v; }), color("Dettagli", () => b.c || b.a, v => { b.c = v; })],
    b.kind === "photo" && [row("Scurisci", el("input", { type: "range", min: 0, max: 80, value: b.dim || 0, oninput: e => { b.dim = +e.target.value; changed(); } })),
      btn(res.photo ? "Cambia foto" : "Scegli una foto", () => $("#photoInput").click(), "second")])];
}
$("#photoInput").onchange = guard(async e => {
  const f = e.target.files[0]; e.target.value = ""; if (!f) return;
  const img = await loadImage(f), c = D.canvas(p.width, p.height), k = Math.max(c.width / img.naturalWidth, c.height / img.naturalHeight), w = img.naturalWidth * k, h = img.naturalHeight * k;
  const g = c.getContext("2d"); g.imageSmoothingQuality = "high"; g.drawImage(img, (c.width - w) / 2, (c.height - h) / 2, w, h);
  res.photoBlob = await new Promise(r => c.toBlob(r, "image/jpeg", .95)); res.photo = c;
  p.background.kind = "photo"; changed(true);
});

function watchPanel() {
  const c = watch.config, out = [];
  if (!Watch.available) return [el("section", {}, el("h2", {}, "Per inviare serve Bluefy"), el("p", {}, "Questo browser non può usare il Bluetooth. Apri lo stesso indirizzo in Bluefy, che si scarica dall'App Store. I quadranti creati qui non passano da soli all'altro browser: esportali."), btn("Esporta file .bin", exportFile, "second"))];
  if (!watch.connected) {
    out.push(el("section", {}, el("h2", {}, "Collega l'orologio"), el("p", { className: "muted" }, "Chiudi GloryFit e tieni l'orologio vicino. Se non compare, disattiva il Bluetooth per GloryFit nelle Impostazioni."),
      btn(connecting ? "Collegamento…" : "Collega", connect)));
    if (connecting) out[0].querySelector(".btn").disabled = true;
  } else {
    const wrong = c.width !== p.width || c.height !== p.height, unknown = c.format !== 1 && c.format !== 2;
    out.push(el("section", {}, el("h2", {}, `Invia «${p.name}»`),
      unknown ? el("p", { className: "bad" }, `L'orologio usa il formato ${c.format}, che la pagina non conosce. L'invio è bloccato.`)
      : wrong ? el("p", { className: "bad" }, `Questo quadrante è ${p.width} × ${p.height}, l'orologio è ${c.width} × ${c.height}: non può essere inviato.`)
      : sending ? [el("p", { id: "sendText" }, `Invio: ${Math.floor(sending.value * 100)}%`), el("progress", { id: "sendBar", max: 1, value: sending.value }), el("p", { className: "muted" }, "Tieni la pagina aperta e l'orologio vicino.")]
      : [sent && el("p", { className: sent.ok ? "good" : "bad" }, sent.text),
         el("p", { className: "muted" }, "Sostituisce il quadrante scaricato presente ora sull'orologio. Per tornare indietro, rimandane uno ufficiale da GloryFit."),
         row("Velocità", el("select", { onchange: e => { speed = e.target.value; } }, Object.entries({ normal: "Normale", fast: "Veloce (prova)", slow: "Lenta" }).map(([v, t]) => el("option", { value: v, selected: v === speed }, t)))),
         btn(sent?.ok ? "Invia di nuovo" : "Invia all'orologio", send)]));
    if (!sending) out.push(currentFace(c));
    out.push(el("section", {}, el("h2", {}, watch.name), el("div", { className: "row" }, "Firmware", el("span", {}, watch.firmware || "–")), el("div", { className: "row" }, "Schermo", el("span", {}, `${c.width} × ${c.height}`)),
      el("div", { className: "row" }, "Formato", el("span", {}, `${c.format}, fino a ${Math.round(c.max / 1024)} KB`)), !sending && btn("Scollega", () => watch.disconnect(), "second")));
  }
  if (!sending) out.push(el("section", {}, btn("Esporta file .bin", exportFile, "second")));
  if (watch.log.length && !sending) out.push(el("section", {}, el("details", {}, el("summary", {}, "Registro tecnico"), el("pre", {}, watch.log.join("\n"))), el("div", { style: "height:12px" }), btn("Copia registro", guard(async () => { await navigator.clipboard.writeText(watch.log.join("\n")); toast("Registro copiato."); }), "second")));
  return out;
}

function currentFace(c) {
  const box = el("section", {}, el("h2", {}, "Quadrante sull'orologio"));
  if (last && last.dial === c.dial) {
    const when = new Date(last.at).toLocaleString("it", { day: "numeric", month: "long", hour: "2-digit", minute: "2-digit" });
    box.append(el("p", {}, `«${last.project.name}», inviato il ${when}`),
      btn("Esporta questo quadrante", guard(() => shareFile(last.file, last.project.name)), "second"),
      btn("Apri una copia nell'editor", guard(async () => {
        const n = structuredClone(last.project); n.id = D.layer("text", {}).id; n.name += " copia";
        await start(n, await resources(last));
      }), "second"));
  } else {
    const catalog = c.dial && c.dial < 0xFFFFFFFE;
    box.append(el("p", {}, catalog ? `Quadrante n. ${c.dial}` : c.dial === 0xFFFFFFFE ? "Personalizzato" : "Non indicato"),
      el("p", { className: "muted", style: "margin:0" }, "Non è l'ultimo inviato da questa pagina, quindi non si può esportare: l'orologio comunica solo il numero, non il contenuto."));
  }
  box.append(btn(watch.busy ? "Analisi in corso…" : "Analizza orologio (sola lettura)", guard(async () => { if (watch.busy) return; await watch.analyze(); toast("Analisi finita: tocca Copia registro."); }), "second"));
  return box;
}

let connecting = false;
const connect = guard(async () => { connecting = true; panel(); try { await watch.connect(); } finally { connecting = false; panel(); } });
const pause = () => new Promise(r => setTimeout(r, 30));

async function send() {
  if (sending) return;
  sent = null; sending = { value: 0 }; panel(); await pause();
  try {
    const file = D.buildFile(p, res, watch.config.format, watch.config.max, speed === "fast");
    const seconds = await watch.send(file, speed, v => { sending.value = v; const t = $("#sendText"); if (t) { t.textContent = `Invio: ${Math.floor(v * 100)}%`; $("#sendBar").value = v; } });
    await watch.refresh().catch(() => {});
    await rememberSent(file);
    sent = { ok: true, text: `Inviato in ${seconds} secondi (${Math.round(file.length / 1024)} KB). Controlla l'orologio.` };
  } catch (e) { sent = { ok: false, text: e.message }; }
  sending = null; panel();
}
const exportFile = guard(async () => {
  const data = D.buildFile(p, res, watch.config?.format === 1 ? 1 : 2, watch.config?.max || 1 << 20);
  await shareFile(data, p.name);
});
async function shareFile(data, title) {
  const name = (title.replace(/[^\p{L}\p{N} ._-]/gu, "").trim() || "Quadrante") + ".bin", f = new File([data], name, { type: "application/octet-stream" });
  if (navigator.canShare?.({ files: [f] })) { try { await navigator.share({ files: [f] }); } catch (e) { if (e.name !== "AbortError") throw e; } return; }
  const a = el("a", { href: URL.createObjectURL(f), download: name }); document.body.append(a); a.click(); a.remove();
}

// ---- Libreria ----------------------------------------------------------
async function start(project, r = {}) { res = r; p = project; selected = null; sent = null; tab = "layers"; await save(); refresh(); $("#library").close(); }
async function library() {
  const d = $("#library"), c = watch.config, W = c?.width || 360, H = c?.height || 360;
  const thumb = (project, r) => { const k = D.canvas(project.width, project.height); D.render(k, project, r); return k; };
  const items = await all(), saved = [];
  for (const i of items) { try { saved.push(el("button", { onclick: guard(async () => { await open(i); d.close(); }) }, thumb(i.project, await resources(i)), i.project.name)); } catch {} }
  d.replaceChildren(el("div", { className: "head" }, el("h1", {}, "Quadranti"), el("button", { className: "pill", onclick: () => d.close() }, "Chiudi")),
    el("h2", {}, "Nuovo da modello"), el("div", { className: "grid" }, D.templates.map(t => el("button", { onclick: guard(() => start(D.fromTemplate(t, W, H))) }, thumb(D.fromTemplate(t, W, H), {}), t))),
    el("h2", {}, "I tuoi quadranti"), el("div", { className: "grid" }, saved),
    btn("Importa file .bin", () => $("#binInput").click(), "second"),
    btn("Duplica quello aperto", guard(async () => { const n = structuredClone(p); n.id = D.layer("text", {}).id; n.name += " copia"; await start(n, res); }), "second"),
    btn("Elimina quello aperto", guard(async () => {
      if (!confirm(`Eliminare «${p.name}»?`)) return;
      clearTimeout(saveTimer); memory.delete(p.id); try { await store("readwrite", s => s.delete(p.id)); } catch {}
      const rest = await all(); if (rest.length) { await open(rest[0]); d.close(); } else await start(D.fromTemplate("Digitale", W, H));
    }), "danger"));
  if (!d.open) d.showModal();
}
$("#openLibrary").onclick = guard(async () => { if (!sending) { await save(); await library(); } });
$("#binInput").onchange = guard(async e => {
  const f = e.target.files[0]; e.target.value = ""; if (!f) return;
  if (f.size > 16 << 20) throw new Error("Il file è troppo grande per essere un quadrante.");
  const bin = new Uint8Array(await f.arrayBuffer()), base = decodeFace(bin);
  await start(D.fromImport(f.name.replace(/\.[^.]*$/, ""), base), { bin, base });
});

try { last = (await store("readonly", s => s.get(LAST))) || null; } catch {}
const first = (await all())[0];
try { if (first) await open(first); } catch {}
if (!p) { p = D.fromTemplate("Digitale"); res = {}; await save(); refresh(); }
window.quadro = { get project() { return p; }, build: (v = 2, compact = false) => D.buildFile(p, res, v, 1 << 20, compact), start, D };
