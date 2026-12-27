// Collegamento Web Bluetooth con l'orologio.
import { parseConfig, uploadFace } from "./facekit.js?v=7";

const uuid = n => `0000${n.toString(16)}-0000-1000-8000-00805f9b34fb`;
const S = { command: uuid(0x55ff), data: uuid(0x56ff) };
// Servizi aggiuntivi della famiglia: se ne controlla solo la presenza. Quelli di aggiornamento firmware non vengono mai usati.
const EXTRA = { "60FF (secondario)": uuid(0x60ff), "D0FF (firmware)": "0000d0ff-3c17-d293-8e48-14fe2e4da212", "6287 (firmware)": "00006287-3c17-d293-8e48-14fe2e4da212", "02FD (trasporto Realtek)": "000002fd-3c17-d293-8e48-14fe2e4da212" };
const hex = b => Array.from(b, v => v.toString(16).padStart(2, "0").toUpperCase()).join(" ");
const wait = ms => new Promise(r => setTimeout(r, ms));

export class Watch {
  log = []; config = null; name = ""; firmware = ""; busy = false;
  #device; #cmd; #data; #queue = []; #wake = null; #version = null;
  constructor(onchange) { this.changed = onchange; }
  static get available() { return !!navigator.bluetooth; }
  get connected() { return !!(this.#device?.gatt.connected && this.config); }
  note(s) { this.log.push(s); if (this.log.length > 300) this.log.splice(0, 100); this.changed(); }

  async connect() {
    this.log = []; this.config = null; this.firmware = ""; this.#version = null; this.#queue = [];
    let device;
    try { device = await navigator.bluetooth.requestDevice({ acceptAllDevices: true, optionalServices: [...Object.values(S), ...Object.values(EXTRA)] }); }
    catch (e) { this.note(`Scelta: ${e.name}: ${e.message}`); throw new Error("Nessun orologio scelto."); }
    if (this.#device !== device) device.addEventListener("gattserverdisconnected", () => { this.config = null; this.note("Scollegato"); this.#wake?.(); });
    this.#device = device; this.name = device.name || "Orologio";
    this.note(`Dispositivo: ${this.name}`);
    try {
      const server = await Promise.race([device.gatt.connect(), wait(20000).then(() => { throw new Error("nessuna risposta in 20 secondi"); })]);
      const command = await server.getPrimaryService(S.command), data = await server.getPrimaryService(S.data);
      this.#cmd = await command.getCharacteristic(uuid(0x33f1));
      this.#data = await data.getCharacteristic(uuid(0x34f1));
      for (const c of [await command.getCharacteristic(uuid(0x33f2)), await data.getCharacteristic(uuid(0x34f2))]) {
        c.addEventListener("characteristicvaluechanged", e => this.#receive(e.target.value));
        await c.startNotifications();
      }
      await this.#command([0xA1]);
      for (let i = 0; i < 30 && !this.#version; i++) await wait(100);
      await this.#command([0x26, 0x01]);
      const until = Date.now() + 6000;
      let config = null;
      while (!config) config = parseConfig(await this.#next(Math.max(1, until - Date.now())));
      this.config = config;
      this.changed();
    } catch (e) {
      this.note(`Errore: ${e.message}`);
      if (device.gatt.connected) device.gatt.disconnect();
      throw new Error("Collegamento non riuscito. Tieni vicino l'orologio, chiudi GloryFit e riprova.");
    }
  }
  disconnect() { this.#device?.gatt.disconnect(); this.config = null; this.changed(); }

  #receive(v) {
    const b = new Uint8Array(v.buffer.slice(v.byteOffset, v.byteOffset + v.byteLength));
    if (b[0] === 0xA1) { this.#version = b; this.firmware = String.fromCharCode(...b.slice(1).filter(c => c >= 32 && c < 127)); this.note(`← ${hex(b)}`); }
    if (b[0] !== 0x26) return;                       // i dati di salute vengono ignorati
    if (!(b[1] === 3 && b[2] === 4)) this.note(`← ${hex(b)}`);
    this.#queue.push(b); this.#wake?.();
  }
  async #next(ms) {
    const until = Date.now() + ms;
    while (!this.#queue.length) {
      if (!this.#device?.gatt.connected) throw new Error("L'orologio si è scollegato.");
      const left = until - Date.now();
      if (left <= 0) throw new Error("L'orologio ha smesso di rispondere. Riprova.");
      await new Promise(r => { this.#wake = r; setTimeout(r, Math.min(left, 1000)); });
    }
    return this.#queue.shift();
  }
  async #command(bytes) {
    this.note(`→ ${hex(bytes)}`);
    const c = this.#cmd, b = new Uint8Array(bytes);
    if (c.properties?.write && c.writeValueWithResponse) return c.writeValueWithResponse(b);
    if (c.properties?.writeWithoutResponse && c.writeValueWithoutResponse) return c.writeValueWithoutResponse(b);
    return c.writeValue(b);
  }
  /** Solo letture: capacità dichiarate, servizi presenti e parametri del quadrante con foto (26 0A). */
  async analyze() {
    if (!this.connected || this.busy) throw new Error("Collega prima l'orologio.");
    this.busy = true;
    const limit = (p, ms) => Promise.race([p, wait(ms).then(() => { throw new Error("nessuna risposta"); })]);
    try {
      this.note("— Analisi (sola lettura) —");
      for (const [name, c] of [["33F1", this.#cmd], ["34F1", this.#data]]) {
        try { const v = await limit(c.readValue(), 4000); this.note(`Lettura ${name}: ${hex(new Uint8Array(v.buffer, v.byteOffset, v.byteLength))}`); }
        catch (e) { this.note(`Lettura ${name}: ${e.message}`); }
      }
      for (const [name, id] of Object.entries(EXTRA)) {
        try { await limit(this.#device.gatt.getPrimaryService(id), 4000); this.note(`Servizio ${name}: presente`); }
        catch { this.note(`Servizio ${name}: non rilevato`); }
      }
      this.#queue = [];
      await this.#command([0x26, 0x0A]);
      let got = 0; const until = Date.now() + 4000;
      while (Date.now() < until) { try { if ((await this.#next(until - Date.now()))[1] === 0x0A) got++; } catch { break; } }
      this.note(`Risposte a 26 0A: ${got}`);
    } finally { this.busy = false; this.changed(); }
  }
  /** Rilegge quale quadrante risulta attivo. */
  async refresh() {
    this.#queue = [];
    await this.#command([0x26, 0x01]);
    const until = Date.now() + 5000;
    let c = null;
    while (!c) c = parseConfig(await this.#next(Math.max(1, until - Date.now())));
    this.config = c;
  }
  async send(file, speed, progress) {
    const slow = speed === "slow", fast = speed === "fast", began = Date.now();
    let careful = !fast, count = 0;
    if (!this.connected) throw new Error("Collega prima l'orologio.");
    if (file.length > this.config.max) throw new Error("Il quadrante è troppo grande per l'orologio.");
    this.busy = true; this.#queue = [];
    let lock; try { lock = await navigator.wakeLock?.request("screen"); } catch {}
    this.note(`Invio di ${file.length} byte${slow ? ", lento" : fast ? ", veloce" : ""}`);
    try {
      await uploadFace(file, {
        command: b => this.#command(b),
        data: async b => {
          if (!this.#device.gatt.connected) throw new Error("L'orologio si è scollegato durante l'invio.");
          await (this.#data.writeValueWithoutResponse ? this.#data.writeValueWithoutResponse(b) : this.#data.writeValue(b));
          // Il browser non dice quando la coda è piena: in modalità veloce si fa una pausa ogni 6 pacchetti,
          // e si torna a una per pacchetto appena l'orologio segnala una perdita.
          if (careful || ++count % 6 === 0) await wait(slow ? 25 : 8);
        },
        next: async ms => { const r = await this.#next(ms); if (r[1] === 3 && r[2] === 3) careful = true; return r; },
        peek: () => { const i = this.#queue.findIndex(b => b[1] === 3 && b[2] === 3); if (i < 0) return null; careful = true; return this.#queue.splice(i, 1)[0]; },
        wait, progress,
      }, slow ? 100 : 180);
      const seconds = Math.round((Date.now() - began) / 1000);
      this.note(`Invio riuscito in ${seconds} secondi`);
      return seconds;
    } catch (e) { this.note(`Invio fallito: ${e.message}`); throw e; }
    finally { this.busy = false; try { await lock?.release(); } catch {} this.changed(); }
  }
}
