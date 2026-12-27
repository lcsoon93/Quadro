// Carattere squadrato "Tecnico" e icone a tinta unita, disegnati a tratti.
// Ogni glifo: larghezza relativa, raggio degli angoli e linee "x,y x,y"; una linea che finisce con z è chiusa.
const R = .2, S = .03, G = {
  0: [1, R, "0,0 1,0 1,1 0,1z"], 1: [.55, S, "0,.22 .5,0 1,0 1,1"], 2: [1, R, "0,0 1,0 1,.5 0,.5 0,1 1,1"], 3: [1, R, "0,0 1,0 1,1 0,1", ".25,.5 1,.5"],
  4: [1, S, "0,0 0,.62 1,.62", ".8,.3 .8,1"], 5: [1, R, "1,0 .02,0 0,0 0,.02 0,.46 1,.46 1,1 0,1"], 6: [1, R, "1,0 0,0 0,1 1,1 1,.46 0,.46"], 7: [1, S, "0,0 1,0 .42,1"],
  8: [1, .18, ".07,0 .93,0 .93,.48 .07,.48z", "0,.48 1,.48 1,1 0,1z"], 9: [1, R, "0,1 1,1 1,0 0,0 0,.54 1,.54"],
  A: [1, R, "0,1 0,0 1,0 1,1", "0,.6 1,.6"], B: [1, R, "0,.5 0,0 .02,0 .9,0 .9,.48 0,.48", "0,.48 1,.48 1,1 .02,1 0,1 0,.48"], C: [1, R, "1,0 0,0 0,1 1,1"], D: [1, .3, "0,.5 0,0 .02,0 1,0 1,1 .02,1 0,1 0,.5"],
  E: [.9, S, "1,0 0,0 0,1 1,1", "0,.5 .85,.5"], F: [.9, S, "1,0 0,0 0,1", "0,.52 .85,.52"], G: [1, R, "1,0 0,0 0,1 1,1 1,.54 .5,.54"], H: [1, S, "0,0 0,1", "1,0 1,1", "0,.5 1,.5"],
  I: [0, S, "0,0 0,1"], J: [.9, R, "1,0 1,1 0,1 0,.7"], K: [1, S, "0,0 0,1", "1,0 .1,.52 1,1"], L: [.9, S, "0,0 0,1 1,1"], M: [1.2, S, "0,1 0,0 .5,.6 1,0 1,1"], N: [1, S, "0,1 0,0 1,1 1,0"],
  O: [1, R, "0,0 1,0 1,1 0,1z"], P: [1, R, "0,1 0,0 1,0 1,.6 0,.6"], Q: [1, R, "0,0 1,0 1,1 0,1z", ".6,.7 1,1.05"], R: [1, R, "0,1 0,0 1,0 1,.58 0,.58", ".45,.58 1,1"],
  S: [1, R, "1,0 0,0 0,.5 1,.5 1,1 0,1"], T: [1, S, "0,0 1,0", ".5,0 .5,1"], U: [1, R, "0,0 0,1 1,1 1,0"], V: [1, S, "0,0 .5,1 1,0"], W: [1.3, S, "0,0 .22,1 .5,.35 .78,1 1,0"],
  X: [1, S, "0,0 1,1", "1,0 0,1"], Y: [1, S, "0,0 .5,.5 1,0", ".5,.5 .5,1"], Z: [1, S, "0,0 1,0 0,1 1,1"],
  "-": [.6, S, "0,.5 1,.5"], "/": [.6, S, "1,0 0,1"], ".": [0, S, "."], ":": [0, S, ":"], "%": [1.1, S, "1,0 0,1", "0,.05 .12,.05", ".88,.95 1,.95"], " ": [.3, S],
};
const RATIO = .66, stroke = (cap, weight) => cap * ({ 300: .09, 500: .12, 700: .155, 900: .19 }[weight] || .155);
const up = t => String(t).toUpperCase();
export const techCan = t => [...up(t)].every(c => c in G);
function layout(text, cap, weight) {
  const s = stroke(cap, weight), gap = cap * .17;
  let x = 0;
  const items = [...up(text)].map(c => { const w = G[c][0] ? Math.max(s, G[c][0] * cap * RATIO) : s, k = { c, x, w }; x += w + gap; return k; });
  return { items, s, width: Math.max(0, x - gap) };
}
export const techWidth = (t, cap, weight) => layout(t, cap, weight).width + cap * .14;
export function techDraw(g, text, cx, top, cap, weight, color) {
  const { items, s, width } = layout(text, cap, weight);
  g.save(); g.fillStyle = g.strokeStyle = color; g.lineWidth = s; g.lineCap = "butt"; g.lineJoin = "miter"; g.miterLimit = 3;
  for (const { c, x, w } of items) {
    const [, r, ...lines] = G[c], ox = cx - width / 2 + x + s / 2, iw = w - s, ih = cap - s, oy = top + s / 2;
    for (const line of lines) {
      if (line === "." || line === ":") { const d = s * 1.05; for (const y of line === ":" ? [.27, .73] : [1]) g.fillRect(ox - d / 2, oy + ih * y - d / 2, d, d); continue; }
      const closed = line.endsWith("z"), pts = line.replace("z", "").split(" ").map(p => p.split(",").map(Number)).map(([a, b]) => [ox + a * iw, oy + b * ih]);
      const n = pts.length, rad = r * cap;
      g.beginPath();
      if (closed) { g.moveTo((pts[0][0] + pts[1][0]) / 2, pts[0][1]); for (let i = 1; i <= n; i++) g.arcTo(...pts[i % n], ...pts[(i + 1) % n], rad); g.closePath(); }
      else {
        // Le estremità sporgono di mezzo tratto, così gli angoli aperti restano pieni.
        const ext = (a, b) => { const d = Math.hypot(a[0] - b[0], a[1] - b[1]) || 1; const flat = a[0] === b[0] || a[1] === b[1]; return flat ? [a[0] + (a[0] - b[0]) / d * s / 2, a[1] + (a[1] - b[1]) / d * s / 2] : a; };
        g.moveTo(...ext(pts[0], pts[1]));
        for (let i = 1; i < n - 1; i++) {
          const l = Math.min(Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]), Math.hypot(pts[i][0] - pts[i + 1][0], pts[i][1] - pts[i + 1][1]));
          if (r > S) g.arcTo(...pts[i], ...pts[i + 1], Math.min(rad, l * .5)); else g.lineTo(...pts[i]);
        }
        g.lineTo(...ext(pts[n - 1], pts[n - 2]));
      }
      g.stroke();
    }
  }
  g.restore();
}

export const ICONS = { "v:heart": "Cuore pieno", "v:battery": "Batteria piena", "v:steps": "Orme piene", "v:flame": "Fiamma piena" };
/** Disegnate su una griglia 24×24. */
const SHAPES = {
  "v:heart": ["M12 21.5C5 16 1.5 12.300 1.500 7.800 1.500 4.600 4 2.500 6.800 2.500c2.200 0 4 1.200 5.200 3.200 1.200-2 3-3.200 5.200-3.200 2.800 0 5.300 2.100 5.300 5.300C22.500 12.300 19 16 12 21.500z"],
  "v:battery": ["M9 1h6v3h3.500v19h-13V4H9z M13.500 7L8.500 14.500h3.300L10.500 20l5-7.500h-3.300z"],
  "v:steps": ["M7 1.500c2.600 0 4 2.300 4 5 0 2.200-.8 3.600-1 5.500H4.500C4.200 10 3 8.700 3 6.500c0-2.700 1.400-5 4-5z M4.700 13.500h5.200c.2 2.300-.7 4-2.600 4s-2.800-1.700-2.600-4z",
    "M17 5.500c2.600 0 4 2.300 4 5 0 2.200-1.200 3.500-1.500 5.500H14c-.2-1.900-1-3.300-1-5.500 0-2.700 1.400-5 4-5z M14.100 17.500h5.200c.2 2.300-.7 4-2.600 4s-2.800-1.700-2.600-4z"],
  "v:flame": ["M12.500 1c.8 4.500 7 7 7 13.500 0 4.800-3.500 8.500-7.500 8.500s-7.500-3.500-7.500-8.200c0-3.200 1.700-5.300 3.200-6.800.2 2 .9 3.200 2 3.800C9.300 8 10.300 4 12.500 1z"],
};
export function drawIcon(g, name, w, h, color) {
  const k = Math.min(w, h) / 24;
  g.save(); g.translate((w - 24 * k) / 2, (h - 24 * k) / 2); g.scale(k, k); g.fillStyle = color;
  for (const s of SHAPES[name] || []) g.fill(new Path2D(s), "evenodd");
  g.restore();
}
