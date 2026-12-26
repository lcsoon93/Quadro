/// Tipi di blocco usati nei file dei quadranti UTE/GloryFit.
public enum BlockType {
    public static let hourHand = 1, minuteHand = 2, secondHand = 3
    public static let timeSeparator = 7, preview = 10, dateSeparator = 14, weekday = 15, amPm = 16, background = 17
    public static let heartRate = 19, steps = 25, calories = 30, battery = 33
    public static let hourTens = 57, hourOnes = 58, minuteTens = 59, minuteOnes = 60, secondTens = 61, secondOnes = 62
    public static let monthTens = 63, monthOnes = 64, dayTens = 65, dayOnes = 66

    public static func isHand(_ t: Int) -> Bool { (1...3).contains(t) }

    /// Nel formato 2 lancette e cifre singole non vengono compresse.
    static func isStoredRaw(_ t: Int) -> Bool {
        isHand(t) || (35...46).contains(t) || (52...70).contains(t)
    }

    private static let names: [Int: String] = [
        1: "Lancetta ore", 2: "Lancetta minuti", 3: "Lancetta secondi", 4: "Ore", 5: "Minuti", 6: "Secondi",
        7: "Due punti", 8: "Icona batteria", 9: "Icona connessione", 10: "Anteprima", 11: "Mese", 12: "Nome mese",
        13: "Giorno", 14: "Separatore data", 15: "Giorno settimana", 16: "AM/PM", 17: "Sfondo", 18: "Icona battito",
        19: "Battito", 20: "Icona meteo", 21: "Temperatura", 22: "°C/°F", 23: "Testo bpm", 24: "Icona passi",
        25: "Passi", 26: "Testo passi", 27: "Anno", 28: "Separatore anno", 29: "Icona calorie", 30: "Calorie",
        31: "Testo calorie", 32: "Barra passi", 33: "Batteria %", 34: "Percento", 47: "Distanza", 48: "km/mi",
        49: "Punti", 51: "Animazione", 57: "Ore, decine", 58: "Ore, unità", 59: "Minuti, decine",
        60: "Minuti, unità", 61: "Secondi, decine", 62: "Secondi, unità", 63: "Mese, decine", 64: "Mese, unità",
        65: "Giorno, decine", 66: "Giorno, unità", 71: "Barra calorie", 72: "Barra distanza",
    ]
    public static func name(_ t: Int) -> String { names[t] ?? "Elemento \(t)" }
}

public struct FaceBlock: Equatable, Sendable {
    public var type: Int
    /// Angolo in alto a sinistra; per le lancette è il perno di rotazione.
    public var x: Int, y: Int
    public var frames: [PixelImage]
    public var animationSpeed = 0
    public var blackIsTransparent = true
    /// Solo lancette: lunghezza totale, distanza dalla punta al perno, larghezza.
    public var handLength = 0, handPivot = 0, handWidth = 0

    public init(type: Int, x: Int, y: Int, frames: [PixelImage]) {
        self.type = type; self.x = x; self.y = y; self.frames = frames
    }
}

/// Un quadrante completo, leggibile e scrivibile nel formato `.bin` dell'orologio.
public struct WatchFace: Equatable, Sendable {
    public var width: Int, height: Int
    /// 1 = grezzo, 2 = RLE per righe, 3 e 4 = LZ4.
    public var version: Int
    public var identifier: [UInt8] = [0xFE, 0xFF, 0xFF, 0xFF]
    public var blocks: [FaceBlock]

    static let headerSize = 24, entrySize = 24, frameMetaSize = 20

    public init(width: Int, height: Int, version: Int, blocks: [FaceBlock]) {
        self.width = width; self.height = height; self.version = version; self.blocks = blocks
    }

    public func block(_ type: Int) -> FaceBlock? { blocks.first { $0.type == type } }

    // MARK: Scrittura

    /// - Parameter shareImages: blocchi con immagini identiche puntano agli stessi dati (file più piccolo).
    public func encoded(shareImages: Bool = false) throws -> [UInt8] {
        guard (1...4).contains(version) else { throw FaceError.unsupportedVersion(version) }
        let sorted = blocks.sorted { $0.type < $1.type }
        try validate(sorted)

        let dataStart = Self.headerSize + sorted.count * Self.entrySize + 2
        var table = [UInt8](), data = [UInt8]()
        var stored: [(frames: [PixelImage], raw: Bool, address: Int)] = []
        for b in sorted {
            let raw = version == 1 || (version == 2 && BlockType.isStoredRaw(b.type))
            var address = dataStart + data.count
            if shareImages, let hit = stored.first(where: { $0.raw == raw && $0.frames == b.frames }) {
                address = hit.address
            } else {
                stored.append((b.frames, raw, address))
                for f in b.frames { data += encode(f, raw: raw, address: dataStart + data.count) }
            }
            let hand = BlockType.isHand(b.type)
            table.appendLE16(b.type); table.appendLE16(b.frames[0].width); table.appendLE32(address)
            table.appendLE16(b.frames[0].height); table.appendLE16(b.x); table.appendLE16(b.y)
            table.appendLE16(b.animationSpeed)
            table += [UInt8(b.frames.count), b.blackIsTransparent ? 0 : 1, 0, 0, 0,
                      UInt8(hand ? b.handLength : 0), UInt8(hand ? b.handPivot : 0), UInt8(hand ? b.handWidth : 0)]
        }
        let payload = table + [0, 0] + data
        var out = identifier
        out.appendLE32(payload.count)
        out.appendLE32(Int(CRC32.checksum(payload)))
        out.appendLE16(width); out.appendLE16(height)
        out += [0, 1, 0xFF, UInt8(version), version >= 3 ? UInt8(sorted.count) : 0xFF, 0xFF, 0xFF, 0xFF]
        return out + payload
    }

    private func validate(_ sorted: [FaceBlock]) throws {
        guard !sorted.isEmpty, sorted.count < 255 else { throw FaceError.invalid("Il quadrante è vuoto.") }
        guard identifier.count == 4, (1...4096).contains(width), (1...4096).contains(height) else {
            throw FaceError.invalid("Dimensioni dello schermo non valide.")
        }
        guard Set(sorted.map(\.type)).count == sorted.count else {
            throw FaceError.invalid("Lo stesso elemento è presente due volte.")
        }
        for b in sorted {
            let name = BlockType.name(b.type)
            guard let f = b.frames.first, b.frames.count <= 255, f.width > 0, f.height > 0 else {
                throw FaceError.invalid("\(name): immagini mancanti.")
            }
            guard b.frames.allSatisfy({ $0.width == f.width && $0.height == f.height }) else {
                throw FaceError.invalid("\(name): le immagini hanno dimensioni diverse.")
            }
            guard (0...0xFFFF).contains(b.x), (0...0xFFFF).contains(b.y) else {
                throw FaceError.invalid("\(name): posizione fuori dallo schermo.")
            }
            if version >= 3 && f.width % 2 != 0 { throw FaceError.invalid("\(name): la larghezza deve essere pari.") }
            if BlockType.isHand(b.type) {
                guard [b.handLength, b.handPivot, b.handWidth].allSatisfy({ (0...255).contains($0) }) else {
                    throw FaceError.invalid("\(name): lancetta troppo lunga (massimo 255 pixel).")
                }
            }
        }
    }

    private func encode(_ f: PixelImage, raw: Bool, address: Int) -> [UInt8] {
        if version <= 2 {
            let px = PixelCodec.pack565(f, bigEndian: true)
            return raw ? px : RowRLE.compress(px, width: f.width, height: f.height)
        }
        let opaque = f.isOpaque
        let packed = LZ4Block.compress(opaque ? PixelCodec.pack565(f, bigEndian: false) : PixelCodec.pack6666(f))
        var out = [UInt8]()
        out.appendLE32(address); out.appendLE16(f.width); out.appendLE16(f.height)
        out += opaque ? [0, 2, 0, 0] : [1, 3, 0, 0]
        out.appendLE32(packed.count)
        out += [2, 1] + (version == 4 ? [0, 0] : [0xCC, 0xCC])
        return out + packed
    }

    // MARK: Lettura

    public init(data d: [UInt8]) throws {
        guard d.count > Self.headerSize + Self.entrySize else { throw FaceError.truncated }
        let length = d.le32(4)
        guard Self.headerSize + length <= d.count else { throw FaceError.truncated }
        guard length == d.count - Self.headerSize else { throw FaceError.corrupt("lunghezza inattesa") }
        guard Int(CRC32.checksum(d[Self.headerSize...])) == d.le32(8) else { throw FaceError.badChecksum }
        let v = d[19] == 0xFF ? 1 : Int(d[19])
        guard (1...4).contains(v) else { throw FaceError.unsupportedVersion(v) }
        self.init(width: d.le16(12), height: d.le16(14), version: v, blocks: [])
        guard (1...4096).contains(width), (1...4096).contains(height) else { throw FaceError.corrupt("dimensioni dello schermo") }
        identifier = Array(d[0..<4])

        var o = Self.headerSize, pixels = 0
        while o + 2 <= d.count, d.le16(o) != 0 {
            guard o + Self.entrySize <= d.count else { throw FaceError.truncated }
            let w = d.le16(o + 2), h = d.le16(o + 8), count = Int(d[o + 16])
            pixels += w * h * count
            // Un file ostile non deve poter esaurire la memoria del telefono.
            guard w > 0, h > 0, count > 0, w <= 4096, h <= 4096, pixels <= 40_000_000 else {
                throw FaceError.corrupt("dimensioni di un elemento")
            }
            var b = FaceBlock(type: d.le16(o), x: d.le16(o + 10), y: d.le16(o + 12), frames: [])
            var address = d.le32(o + 4)
            b.animationSpeed = d.le16(o + 14)
            b.blackIsTransparent = d[o + 17] == 0
            b.handLength = Int(d[o + 21]); b.handPivot = Int(d[o + 22]); b.handWidth = Int(d[o + 23])
            for _ in 0..<count {
                let (img, used) = try Self.decodeFrame(d, at: address, width: w, height: h, version: v)
                b.frames.append(img); address += used
            }
            blocks.append(b)
            o += Self.entrySize
        }
        guard !blocks.isEmpty else { throw FaceError.corrupt("nessun elemento") }
    }

    private static func decodeFrame(_ d: [UInt8], at o: Int, width: Int, height: Int, version: Int) throws -> (PixelImage, Int) {
        if version <= 2 {
            if version == 2, RowRLE.looksCompressed(d, at: o, height: height) {
                let (px, used) = try RowRLE.decompress(d, at: o, width: width, height: height)
                return (try PixelCodec.unpack565(px, width: width, height: height, bigEndian: true), used)
            }
            let size = width * height * 2
            guard o + size <= d.count else { throw FaceError.truncated }
            return (try PixelCodec.unpack565(Array(d[o..<(o + size)]), width: width, height: height, bigEndian: true), size)
        }
        guard o + frameMetaSize <= d.count else { throw FaceError.truncated }
        let w = d.le16(o + 4), h = d.le16(o + 6), method = d[o + 9], size = d.le32(o + 12)
        let start = o + frameMetaSize
        guard w == width, h == height, start + size <= d.count else { throw FaceError.corrupt("immagine LZ4") }
        guard method == 2 || method == 3 else { throw FaceError.corrupt("formato pixel \(method)") }
        let raw = try LZ4Block.decompress(d[start..<(start + size)], size: w * h * (method == 2 ? 2 : 3))
        let img = method == 2
            ? try PixelCodec.unpack565(raw, width: w, height: h, bigEndian: false)
            : try PixelCodec.unpack6666(raw, width: w, height: h)
        return (img, frameMetaSize + size)
    }
}
