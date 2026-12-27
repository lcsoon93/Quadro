// Formato dei quadranti (versioni 1 e 2) e protocollo di invio. Nessuna dipendenza dal browser: vedi tests/.
// Un'immagine è { w, h, rgba: Uint8ClampedArray }.
export const NAMES = { 1: "Lancetta ore", 2: "Lancetta minuti", 3: "Lancetta secondi", 4: "Ore", 5: "Minuti", 6: "Secondi", 7: "Due punti",
  8: "Icona batteria", 9: "Icona connessione", 10: "Anteprima", 11: "Mese", 12: "Nome mese", 13: "Giorno", 14: "Separatore data",
  15: "Giorno settimana", 16: "AM/PM", 17: "Sfondo", 18: "Icona battito", 19: "Battito", 24: "Icona passi", 25: "Passi", 26: "Testo passi",
  29: "Icona calorie", 30: "Calorie", 33: "Batteria", 34: "Percento", 47: "Distanza", 57: "Ore, decine", 58: "Ore, unità",
  59: "Minuti, decine", 60: "Minuti, unità", 61: "Secondi, decine", 62: "Secondi, unità", 63: "Mese, decine", 64: "Mese, unità",
  65: "Giorno, decine", 66: "Giorno, unità" };
export const isHand = t => t >= 1 && t <= 3;
const storedRaw = t => isHand(t) || (t >= 35 && t <= 46) || (t >= 52 && t <= 70);
const HEADER = 24, ENTRY = 24;

const CRC = Uint32Array.from({ length: 256 }, (_, n) => { for (let k = 0; k < 8; k++) n = n & 1 ? 0xEDB88320 ^ (n >>> 1) : n >>> 1; return n >>> 0; });
export function crc32(b, from = 0) {
  let c = 0xFFFFFFFF;
  for (let i = from; i < b.length; i++) c = CRC[(c ^ b[i]) & 255] ^ (c >>> 8);
  return ~c >>> 0;
}

function pack565(img) {
  const n = img.w * img.h, out = new Uint8Array(n * 2), p = img.rgba;
  for (let i = 0; i < n; i++) {
    const v = (p[i * 4] >> 3) << 11 | (p[i * 4 + 1] >> 2) << 5 | p[i * 4 + 2] >> 3;
    out[i * 2] = v >> 8; out[i * 2 + 1] = v & 255;
  }
  return out;
}

function unpack565(d, w, h) {
  const rgba = new Uint8ClampedArray(w * h * 4);
  for (let i = 0; i < w * h; i++) {
    const v = d[i * 2] << 8 | d[i * 2 + 1];
    rgba.set([(v >> 11) * 255 / 31, (v >> 5 & 63) * 255 / 63, (v & 31) * 255 / 31, 255], i * 4);
  }
  return { w, h, rgba };
}

export function compressRows(px, w, h) {
  const table = [], rows = [];
  for (let y = 0; y < h; y++) {
    table.push(h * 4 + rows.length);
    const at = x => px[(y * w + x) * 2] << 8 | px[(y * w + x) * 2 + 1];
    const emit = (from, count, repeats) => {
      rows.push(count, repeats);
      for (let x = from; x < from + count; x++) { const v = at(x); rows.push(v >> 8, v & 255); }
    };
    let x = 0, lit = 0;
    while (x < w) {
      let e = x + 1; const v = at(x);
      while (e < w && e - x < 255 && at(e) === v) e++;
      if (e - x >= 4) { if (x > lit) emit(lit, x - lit, 1); emit(x, 1, e - x); x = lit = e; }
      else { x++; if (x - lit === 255) { emit(lit, 255, 1); lit = x; } }
    }
    if (w > lit) emit(lit, w - lit, 1);
  }
  const out = new Uint8Array(4 + table.length * 4 + rows.length), v = new DataView(out.buffer);
  v.setUint32(0, table.length * 4 + rows.length, true);
  table.forEach((t, i) => v.setUint32(4 + i * 4, t, true));
  out.set(rows, 4 + table.length * 4);
  return out;
}

function decompressRows(d, v, o, w, h) {
  const total = v.getUint32(o, true), base = o + 4, end = base + total, out = new Uint8Array(w * h * 2);
  for (let y = 0; y < h; y++) {
    let p = base + v.getUint32(base + y * 4, true), q = y * w * 2;
    const stop = q + w * 2;
    while (q < stop) {
      if (p + 2 > end) throw new Error("Il file è danneggiato.");
      const n = d[p], rep = d[p + 1]; p += 2;
      if (!n || !rep || p + n * 2 > end) throw new Error("Il file è danneggiato.");
      for (let k = 0; k < n; k++) for (let r = 0; r < rep && q < stop; r++) { out[q++] = d[p + k * 2]; out[q++] = d[p + k * 2 + 1]; }
      p += n * 2;
    }
  }
  return [out, 4 + total];
}

/** blocks: [{ type, x, y, frames, speed?, opaqueBlack?, hand?: [lunghezza, perno, larghezza] }] */
export function encodeFace({ width, height, version, id = 0xFFFFFFFE, blocks }, share = false) {
  if (version !== 1 && version !== 2) throw new Error(`Formato ${version} non supportato.`);
  const list = [...blocks].sort((a, b) => a.type - b.type);
  if (!list.length || new Set(list.map(b => b.type)).size !== list.length) throw new Error("Elementi mancanti o doppi.");
  for (const b of list) {
    const f = b.frames[0], name = NAMES[b.type] || `Elemento ${b.type}`;
    if (!f || b.frames.length > 255 || f.w < 1 || f.h < 1 || b.frames.some(g => g.w !== f.w || g.h !== f.h)) throw new Error(`${name}: immagini non valide.`);
    if (![b.x, b.y].every(n => Number.isInteger(n) && n >= 0 && n < 65536)) throw new Error(`${name}: posizione non valida.`);
    if (isHand(b.type) && !(b.hand && b.hand.every(n => Number.isInteger(n) && n >= 0 && n < 256))) throw new Error(`${name}: lancetta troppo lunga.`);
  }
  const start = HEADER + list.length * ENTRY + 2, chunks = [], addresses = [], seen = [];
  let at = start;
  for (const b of list) {
    const raw = version === 1 || storedRaw(b.type);
    const data = b.frames.map(f => { const px = pack565(f); return raw ? px : compressRows(px, f.w, f.h); });
    const twin = share && seen.find(s => s.data.length === data.length && s.w === b.frames[0].w && s.data.every((c, i) => c.length === data[i].length && c.every((v, k) => v === data[i][k])));
    if (twin) { addresses.push(twin.at); continue; }
    seen.push({ data, at, w: b.frames[0].w }); addresses.push(at);
    for (const c of data) { chunks.push(c); at += c.length; }
  }
  const out = new Uint8Array(at), v = new DataView(out.buffer);
  v.setUint32(0, id, true); v.setUint32(4, at - HEADER, true);
  v.setUint16(12, width, true); v.setUint16(14, height, true);
  out.set([0, 1, 0xFF, version, 0xFF, 0xFF, 0xFF, 0xFF], 16);
  list.forEach((b, i) => {
    const o = HEADER + i * ENTRY;
    v.setUint16(o, b.type, true); v.setUint16(o + 2, b.frames[0].w, true); v.setUint32(o + 4, addresses[i], true);
    v.setUint16(o + 8, b.frames[0].h, true); v.setUint16(o + 10, b.x, true); v.setUint16(o + 12, b.y, true); v.setUint16(o + 14, b.speed || 0, true);
    out[o + 16] = b.frames.length; out[o + 17] = b.opaqueBlack ? 1 : 0;
    if (isHand(b.type)) out.set(b.hand, o + 21);
  });
  at = start;
  for (const c of chunks) { out.set(c, at); at += c.length; }
  v.setUint32(8, crc32(out, HEADER), true);
  return out;
}

export function decodeFace(d) {
  const bad = m => { throw new Error(m); };
  if (d.length < HEADER + ENTRY) bad("Questo file non è un quadrante GloryFit.");
  const v = new DataView(d.buffer, d.byteOffset, d.byteLength);
  if (v.getUint32(4, true) !== d.length - HEADER) bad("Questo file non è un quadrante GloryFit, oppure è incompleto.");
  if (v.getUint32(8, true) !== crc32(d, HEADER)) bad("Il file è danneggiato: il controllo non corrisponde.");
  const version = d[19] === 0xFF ? 1 : d[19];
  if (version !== 1 && version !== 2) bad(`Questo file usa il formato ${version}, che il tuo orologio non accetta.`);
  const face = { id: v.getUint32(0, true), width: v.getUint16(12, true), height: v.getUint16(14, true), version, blocks: [] };
  let pixels = 0;
  try {
    for (let o = HEADER; v.getUint16(o, true); o += ENTRY) {
      const type = v.getUint16(o, true), w = v.getUint16(o + 2, true), h = v.getUint16(o + 8, true), n = d[o + 16];
      let at = v.getUint32(o + 4, true);
      pixels += w * h * n;
      if (!w || !h || !n || pixels > 20e6) bad("Il file è danneggiato.");
      const b = { type, x: v.getUint16(o + 10, true), y: v.getUint16(o + 12, true), speed: v.getUint16(o + 14, true), opaqueBlack: d[o + 17] !== 0, frames: [] };
      if (isHand(type)) b.hand = [...d.subarray(o + 21, o + 24)];
      for (let i = 0; i < n; i++) {
        const packed = version === 2 && at + 8 <= d.length && v.getUint32(at + 4, true) === h * 4 && v.getUint32(at, true) > h * 4 && at + 4 + v.getUint32(at, true) <= d.length;
        let px, used = w * h * 2;
        if (packed) [px, used] = decompressRows(d, v, at, w, h);
        else { if (at + used > d.length) bad("Il file è incompleto."); px = d.subarray(at, at + used); }
        b.frames.push(unpack565(px, w, h)); at += used;
      }
      face.blocks.push(b);
    }
  } catch (e) { throw e instanceof RangeError ? new Error("Il file è danneggiato.") : e; }
  if (!face.blocks.length || !face.width || !face.height) bad("Il file non contiene elementi.");
  return face;
}

export function parseConfig(b) {
  if (!b || b.length < 15 || b[0] !== 0x26 || b[1] !== 1) return null;
  const be = (o, n) => Array.from(b.slice(o, o + n)).reduce((a, x) => a * 256 + x, 0);
  const level = b.length > 15 ? b[15] : 1;
  return { dial: be(2, 4), width: be(6, 2), height: be(8, 2), max: be(11, 4), format: level === 0 || level === 255 ? 1 : level };
}

/**
 * Invia un quadrante. `io` fornisce: command(bytes), data(bytes), next(ms) → prossima risposta 26 xx,
 * peek() → toglie dalla coda una eventuale richiesta di ripetizione, wait(ms), progress(0…1).
 */
export async function uploadFace(file, io, packet = 180) {
  const size = packet - 3, total = Math.ceil(file.length / size);
  if (!total || total > 65536) throw new Error("Il file non può essere inviato.");
  await io.command([0x26, 0x02]);
  while ((await io.next(30000))[1] !== 0x02);
  let i = 0, block = 0, resends = 0;
  const rewind = r => {
    if (++resends > 20) throw new Error("Troppi errori di trasmissione. Avvicina l'orologio e riprova con la velocità Lenta.");
    i = Math.min(total - 1, Math.max(0, (r[3] << 8 | r[4]) - 1)); block = Math.floor(i * size / 4096);
  };
  // Restituisce la risposta 26 03 utile; interrompe se l'orologio segnala un errore.
  const reply = async () => {
    for (;;) {
      const r = await io.next(20000);
      if (r[1] !== 0x03) continue;
      if (r[2] === 1) throw new Error("L'orologio ha scartato il file perché è arrivato incompleto. Riprova con la velocità Lenta.");
      if (r[2] === 2) throw new Error("L'orologio dice che il quadrante è troppo grande.");
      return r;
    }
  };
  for (;;) {
    while (i < total) {
      const again = io.peek();
      if (again) { rewind(again); continue; }
      const part = file.subarray(i * size, Math.min(file.length, (i + 1) * size)), out = new Uint8Array(part.length + 3);
      out.set([0x27, i >> 8, i & 255]); out.set(part, 3);
      await io.data(out);
      const now = Math.floor((i * size + part.length) / 4096);
      i++; io.progress(i / total);
      if (now !== block && i < total) {
        block = now;
        let r; do { r = await reply(); } while (r[2] !== 4 && r[2] !== 3);
        if (r[2] === 3) rewind(r);
      }
    }
    await io.wait(500);
    const again = io.peek();
    if (again) { rewind(again); continue; }
    await io.command([0x26, 0x03, 0x00]);
    let r; do { r = await reply(); } while (r[2] !== 0 && r[2] !== 3);
    if (r[2] === 0) return;
    rewind(r);
  }
}
