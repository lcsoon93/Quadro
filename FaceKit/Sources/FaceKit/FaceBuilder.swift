/// Valori di esempio usati per l'anteprima.
public struct FaceState: Hashable, Sendable {
    public var hour = 10, minute = 8, second = 36, day = 26, month = 12
    /// 0 = domenica.
    public var weekday = 6
    public var steps = 6421, heartRate = 72, battery = 85, calories = 312
    public init() {}
}

/// Disegna testo: l'app usa i font di sistema, i test un renderer finto.
public protocol GlyphRenderer {
    /// Larghezza necessaria per il testo a questa altezza di cella.
    func width(of text: String, height: Int, font: FontStyle, weight: FontWeight) -> Int
    /// Testo centrato in una cella `width × height` con sfondo trasparente.
    func render(_ text: String, width: Int, height: Int, font: FontStyle, weight: FontWeight, color: RGB) -> PixelImage
}

/// Compone i blocchi come farebbe l'orologio.
public enum Compositor {
    static let digitCounts = [4: 2, 5: 2, 6: 2, 11: 2, 13: 2, 19: 3, 21: 3, 25: 5, 27: 4, 30: 4, 33: 3, 47: 5]

    /// Indici delle immagini da affiancare per un blocco.
    static func frameIndices(_ b: FaceBlock, _ s: FaceState) -> [Int] {
        let last = b.frames.count - 1
        // Le strisce da 14 immagini contengono "-./0123456789:".
        let zero = b.frames.count == 14 ? 3 : 0
        func digits(_ v: Int, _ n: Int) -> [Int] {
            var out = [Int](), v = v
            for _ in 0..<n { out.insert(min(last, v % 10 + zero), at: 0); v /= 10 }
            return out
        }
        func digit(_ v: Int, _ divisor: Int) -> [Int] { digits(v / divisor % 10, 1) }
        switch b.type {
        case 4: return digits(s.hour, 2)
        case 5: return digits(s.minute, 2)
        case 6: return digits(s.second, 2)
        case 11: return digits(s.month, 2)
        case 12: return [min(last, s.month - 1)]
        case 13: return digits(s.day, 2)
        case 15: return [min(last, s.weekday + (b.frames.count >= 14 ? 7 : 0))]
        case 16: return [min(last, (s.hour < 12 ? 0 : 1) + (b.frames.count >= 4 ? 2 : 0))]
        case 19: return digits(s.heartRate, 3)
        case 25: return digits(s.steps, 5)
        case 30: return digits(s.calories, 4)
        case 33: return digits(s.battery, 3)
        case 8: return [last * s.battery / 100]
        case 21, 27, 47: return digits(b.type == 27 ? 2026 : b.type == 21 ? 21 : 470, digitCounts[b.type]!)
        case 35: return digit(s.heartRate, 100)
        case 36: return digit(s.heartRate, 10)
        case 37: return digit(s.heartRate, 1)
        case 38: return digit(s.steps, 10000)
        case 39: return digit(s.steps, 1000)
        case 40: return digit(s.steps, 100)
        case 41: return digit(s.steps, 10)
        case 42: return digit(s.steps, 1)
        case 43: return digit(s.calories, 1000)
        case 44: return digit(s.calories, 100)
        case 45: return digit(s.calories, 10)
        case 46: return digit(s.calories, 1)
        case 57: return digit(s.hour, 10)
        case 58: return digit(s.hour, 1)
        case 59: return digit(s.minute, 10)
        case 60: return digit(s.minute, 1)
        case 61: return digit(s.second, 10)
        case 62: return digit(s.second, 1)
        case 63: return digit(s.month, 10)
        case 64: return digit(s.month, 1)
        case 65: return digit(s.day, 10)
        case 66: return digit(s.day, 1)
        default: return [0]
        }
    }

    static func angle(_ type: Int, _ s: FaceState) -> Double {
        switch type {
        case 1: return (Double(s.hour % 12) + Double(s.minute) / 60) * 30
        case 2: return Double(s.minute) * 6
        default: return Double(s.second) * 6
        }
    }

    public static func size(of blocks: [FaceBlock]) -> (width: Int, height: Int) {
        var w = 1, h = 1
        for b in blocks {
            guard let f = b.frames.first else { continue }
            if BlockType.isHand(b.type) {
                let reach = max(b.handPivot, f.height - b.handPivot, f.width) * 2 + 2
                w = max(w, reach); h = max(h, reach)
            } else {
                w = max(w, b.x + f.width * (digitCounts[b.type] ?? 1)); h = max(h, b.y + f.height)
            }
        }
        return (w, h)
    }

    public static func draw(_ blocks: [FaceBlock], on canvas: inout PixelImage, state: FaceState) {
        let visible = blocks.filter { $0.type != BlockType.preview && !$0.frames.isEmpty }
        func order(_ b: FaceBlock) -> Int { b.type == BlockType.background ? -1 : BlockType.isHand(b.type) ? 1000 + b.type : b.type }
        for b in visible.sorted(by: { order($0) < order($1) }) {
            if BlockType.isHand(b.type) { drawHand(b, on: &canvas, angle: angle(b.type, state)); continue }
            var x = b.x
            for i in frameIndices(b, state) {
                canvas.draw(displayed(b, b.frames[i]), x: x, y: b.y)
                x += b.frames[i].width
            }
        }
    }

    /// Rende trasparente il nero puro, come fa l'orologio.
    static func displayed(_ b: FaceBlock, _ f: PixelImage) -> PixelImage {
        guard b.blackIsTransparent, b.type != BlockType.background, b.type != FaceBuilder.textBlock else { return f }
        var out = f
        for i in 0..<(f.width * f.height) where f.rgba[i * 4] < 8 && f.rgba[i * 4 + 1] < 4 && f.rgba[i * 4 + 2] < 8 {
            out.set(i, 0, 0, 0, 0)
        }
        return out
    }

    private static func drawHand(_ b: FaceBlock, on canvas: inout PixelImage, angle: Double) {
        let img = displayed(b, b.frames[0])
        let (s, c) = Trig.sinCos(degrees: angle)
        let half = Double(b.handWidth) / 2, pivot = Double(b.handPivot)
        let reach = max(b.handPivot, img.height - b.handPivot, 0) + img.width
        func sample(_ x: Double, _ y: Double) -> (Double, Double, Double, Double) {
            let fx = x.rounded(.down), fy = y.rounded(.down)
            var r = 0.0, g = 0.0, bl = 0.0, a = 0.0
            for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                let px = Int(fx) + dx, py = Int(fy) + dy
                guard px >= 0, py >= 0, px < img.width, py < img.height else { continue }
                let k = (py * img.width + px) * 4
                let w = (dx == 1 ? x - fx : 1 - x + fx) * (dy == 1 ? y - fy : 1 - y + fy) * Double(img.rgba[k + 3]) / 255
                r += Double(img.rgba[k]) * w; g += Double(img.rgba[k + 1]) * w; bl += Double(img.rgba[k + 2]) * w; a += w
            }
            return (r, g, bl, a)
        }
        let y0 = max(0, b.y - reach), y1 = min(canvas.height, b.y + reach + 1)
        let x0 = max(0, b.x - reach), x1 = min(canvas.width, b.x + reach + 1)
        guard y0 < y1, x0 < x1 else { return }
        for y in y0..<y1 { for x in x0..<x1 {
            let dx = Double(x - b.x) + 0.5, dy = Double(y - b.y) + 0.5
            let (r, g, bl, a) = sample(dx * c + dy * s + half - 0.5, -dx * s + dy * c + pivot - 0.5)
            if a > 0.01 {
                canvas.blend(y * canvas.width + x, UInt8(min(255, r / a)), UInt8(min(255, g / a)), UInt8(min(255, bl / a)), UInt8(min(255, a * 255)))
            }
        } }
    }

    public static func render(_ face: WatchFace, state: FaceState = FaceState()) -> PixelImage {
        var canvas = PixelImage(width: face.width, height: face.height, fill: .black)
        draw(face.blocks, on: &canvas, state: state)
        return canvas
    }
}

/// Trasforma un progetto in un quadrante pronto per l'orologio.
public struct FaceBuilder {
    /// Tipo interno per i testi fissi: non viene mai scritto nel file.
    static let textBlock = 0
    static let digitStrip = ["-", ".", "/", "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ":"]

    public var project: FaceProject
    public var renderer: GlyphRenderer
    public var photo: PixelImage?
    public var base: WatchFace?

    public init(project: FaceProject, renderer: GlyphRenderer, photo: PixelImage? = nil, base: WatchFace? = nil) {
        self.project = project; self.renderer = renderer; self.photo = photo; self.base = base
    }

    public func background() -> PixelImage {
        let w = project.width, h = project.height
        switch project.background {
        case .solid(let c):
            return PixelImage(width: w, height: h, fill: c)
        case .gradient(let a, let b):
            var img = PixelImage(width: w, height: h)
            func mix(_ p: UInt8, _ q: UInt8, _ y: Int) -> UInt8 { UInt8((Int(p) * (h - 1 - y) + Int(q) * y) / max(1, h - 1)) }
            for y in 0..<h {
                let r = mix(a.r, b.r, y), g = mix(a.g, b.g, y), bl = mix(a.b, b.b, y)
                for x in 0..<w { img.set(y * w + x, r, g, bl, 255) }
            }
            return img
        case .photo:
            return photo.map { opaque($0.resized(width: w, height: h)) } ?? PixelImage(width: w, height: h, fill: .black)
        case .imported:
            var img = PixelImage(width: w, height: h, fill: .black)
            if let b = base?.block(BlockType.background), let f = b.frames.first { img.draw(f, x: b.x, y: b.y) }
            return img
        }
    }

    private func opaque(_ i: PixelImage) -> PixelImage {
        var out = PixelImage(width: i.width, height: i.height, fill: .black)
        out.draw(i, x: 0, y: 0)
        return out
    }

    private func even(_ v: Int) -> Int { v + v % 2 }

    /// Blocchi di un livello con bordi ancora trasparenti.
    public func blocks(for l: Layer) -> [FaceBlock] {
        func cell(_ texts: [String]) -> Int {
            even(max(4, texts.map { renderer.width(of: $0, height: l.size, font: l.font, weight: l.weight) }.max() ?? 4))
        }
        func frames(_ texts: [String], _ w: Int, _ c: RGB) -> [PixelImage] {
            texts.map { renderer.render($0, width: w, height: l.size, font: l.font, weight: l.weight, color: c) }
        }
        let digitWidth = cell(Array(Self.digitStrip[3...12]))
        func strip(_ c: RGB) -> [PixelImage] { frames(Self.digitStrip, digitWidth, c) }

        switch l.kind {
        case .time:
            let hours = strip(l.color), minutes = l.accent == l.color ? hours : strip(l.accent)
            let sep = l.stacked ? 0 : cell([":"])
            let mx = l.stacked ? l.x : l.x + digitWidth * 2 + sep, my = l.stacked ? l.y + l.size : l.y
            var out = [
                FaceBlock(type: BlockType.hourTens, x: l.x, y: l.y, frames: hours),
                FaceBlock(type: BlockType.hourOnes, x: l.x + digitWidth, y: l.y, frames: hours),
                FaceBlock(type: BlockType.minuteTens, x: mx, y: my, frames: minutes),
                FaceBlock(type: BlockType.minuteOnes, x: mx + digitWidth, y: my, frames: minutes),
            ]
            if !l.stacked { out.append(FaceBlock(type: BlockType.timeSeparator, x: l.x + digitWidth * 2, y: l.y, frames: frames([":"], sep, l.color))) }
            return out
        case .seconds:
            let f = strip(l.color)
            return [FaceBlock(type: BlockType.secondTens, x: l.x, y: l.y, frames: f),
                    FaceBlock(type: BlockType.secondOnes, x: l.x + digitWidth, y: l.y, frames: f)]
        case .weekday:
            // 7 immagini per l'interfaccia cinese e 7 per tutte le altre lingue: uguali, così è sempre corretto.
            let f = frames(project.weekdayLabels, cell(project.weekdayLabels), l.color)
            return [FaceBlock(type: BlockType.weekday, x: l.x, y: l.y, frames: f + f)]
        case .date:
            let f = strip(l.color), sep = cell(["/"]), second = l.x + digitWidth * 2 + sep
            let dayX = l.monthFirst ? second : l.x, monthX = l.monthFirst ? l.x : second
            return [FaceBlock(type: BlockType.dayTens, x: dayX, y: l.y, frames: f),
                    FaceBlock(type: BlockType.dayOnes, x: dayX + digitWidth, y: l.y, frames: f),
                    FaceBlock(type: BlockType.dateSeparator, x: l.x + digitWidth * 2, y: l.y, frames: frames(["/"], sep, l.color)),
                    FaceBlock(type: BlockType.monthTens, x: monthX, y: l.y, frames: f),
                    FaceBlock(type: BlockType.monthOnes, x: monthX + digitWidth, y: l.y, frames: f)]
        case .steps: return [FaceBlock(type: BlockType.steps, x: l.x, y: l.y, frames: strip(l.color))]
        case .heartRate: return [FaceBlock(type: BlockType.heartRate, x: l.x, y: l.y, frames: strip(l.color))]
        case .battery: return [FaceBlock(type: BlockType.battery, x: l.x, y: l.y, frames: strip(l.color))]
        case .calories: return [FaceBlock(type: BlockType.calories, x: l.x, y: l.y, frames: strip(l.color))]
        case .text:
            let t = l.text.isEmpty ? "Testo" : l.text
            return [FaceBlock(type: Self.textBlock, x: l.x, y: l.y, frames: frames([t], cell([t]), l.color))]
        case .hands:
            let len = min(l.size, 200)
            return [hand(BlockType.hourHand, l, length: len * 62 / 100, tail: len / 10, width: 14, color: l.color),
                    hand(BlockType.minuteHand, l, length: len, tail: len / 10, width: 10, color: l.color),
                    hand(BlockType.secondHand, l, length: len, tail: len / 5, width: 4, color: l.accent)]
        case .imported(let type):
            guard var b = base?.block(type) else { return [] }
            b.x = l.x; b.y = l.y
            if let t = l.tint { b.frames = b.frames.map { $0.tinted(t) } }
            return [b]
        }
    }

    private func hand(_ type: Int, _ l: Layer, length: Int, tail: Int, width w: Int, color c: RGB) -> FaceBlock {
        let h = length + tail
        var img = PixelImage(width: w, height: h)
        let r = Double(w) / 2
        for y in 0..<h { for x in 0..<w {
            // Capsula con estremità arrotondate e bordo sfumato.
            let px = Double(x) + 0.5 - r, py = Double(y) + 0.5
            let cy = min(max(py, r), Double(h) - r)
            let d = (px * px + (py - cy) * (py - cy)).squareRoot()
            let a = min(1, max(0, r - d + 0.5))
            if a > 0 { img.set(y * w + x, c.r, c.g, c.b, UInt8(a * 255)) }
        } }
        var b = FaceBlock(type: type, x: l.x, y: l.y, frames: [img])
        b.handLength = h; b.handPivot = length; b.handWidth = w
        return b
    }

    /// Ingombro di un livello in pixel.
    public func size(of layer: Layer) -> (width: Int, height: Int) { Compositor.size(of: blocks(for: layer.appearance)) }

    /// Anteprima di un solo livello, da posizionare sopra lo sfondo nell'editor.
    /// `anchorX/Y` è il punto dell'immagine che corrisponde a `layer.x/y`.
    public func preview(of layer: Layer, state: FaceState = FaceState()) -> (image: PixelImage, anchorX: Int, anchorY: Int) {
        var blocks = blocks(for: layer.appearance)
        let size = Compositor.size(of: blocks)
        let isHand = blocks.contains { BlockType.isHand($0.type) }
        let ax = isHand ? size.width / 2 : 0, ay = isHand ? size.height / 2 : 0
        for i in blocks.indices { blocks[i].x += ax; blocks[i].y += ay }
        var img = PixelImage(width: size.width, height: size.height)
        Compositor.draw(blocks, on: &img, state: state)
        return (img, ax, ay)
    }

    public func render(state: FaceState = FaceState()) -> PixelImage {
        var canvas = background()
        for l in project.layers where l.visible {
            Compositor.draw(blocks(for: l), on: &canvas, state: state)
        }
        return canvas
    }

    /// Crea il file, cercando la qualità migliore che rientra nel limite dell'orologio.
    public func build(version: Int, maxSize: Int) throws -> [UInt8] {
        guard (1...4).contains(version) else { throw FaceError.unsupportedVersion(version) }
        var bg = background()
        let thumbnail = render()
        let layers = try project.layers.filter(\.visible).map { l -> [FaceBlock] in
            let b = blocks(for: l)
            try checkBounds(b, l)
            if l.kind == .text { Compositor.draw(b, on: &bg, state: FaceState()); return [] }
            return b
        }
        let canvas = bg
        // 1. qualità piena  2. immagini condivise tra cifre uguali  3-4. anche anteprima ridotta a 1/2 e poi 1/3
        var size = 0
        for attempt in 1...4 {
            let shared = attempt > 1
            let average = canvas.averageColor
            var out = layers.flatMap { $0 }.map { b -> FaceBlock in
                var b = b
                if version >= 3 {
                    b.frames = b.frames.map { $0.avoidingPureBlack() }
                } else if !b.frames.allSatisfy(\.isOpaque) {
                    let hand = BlockType.isHand(b.type), bx = b.x, by = b.y
                    b.frames = b.frames.map { f in
                        f.flattened { x, y in
                            if shared || hand { return average }
                            let px = min(canvas.width - 1, bx + x), py = min(canvas.height - 1, by + y), i = (py * canvas.width + px) * 4
                            return RGB(canvas.rgba[i], canvas.rgba[i + 1], canvas.rgba[i + 2])
                        }
                    }
                }
                return b
            }
            out.append(FaceBlock(type: BlockType.background, x: 0, y: 0, frames: [canvas]))
            let shrink = max(1, attempt - 1)
            out.append(FaceBlock(type: BlockType.preview, x: 0, y: 0, frames: [
                shrink > 1 ? thumbnail.resized(width: even(canvas.width / shrink), height: canvas.height / shrink) : thumbnail,
            ]))
            var face = WatchFace(width: project.width, height: project.height, version: version, blocks: out)
            if let id = base?.identifier { face.identifier = id }
            let data = try face.encoded(shareImages: shared)
            if data.count <= maxSize { return data }
            size = data.count
        }
        throw FaceError.tooLarge(size: size, max: maxSize)
    }

    private func checkBounds(_ blocks: [FaceBlock], _ l: Layer) throws {
        for b in blocks {
            guard let f = b.frames.first else { continue }
            let hand = BlockType.isHand(b.type)
            let w = hand ? 1 : f.width * (Compositor.digitCounts[b.type] ?? 1), h = hand ? 1 : f.height
            guard b.x >= 0, b.y >= 0, b.x + w <= project.width, b.y + h <= project.height else {
                throw FaceError.invalid("«\(l.kind.title)» esce dallo schermo: spostalo o rimpiccioliscilo.")
            }
        }
    }
}
