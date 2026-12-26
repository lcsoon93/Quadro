public enum FaceError: Error, Equatable, CustomStringConvertible {
    case truncated
    case badChecksum
    case unsupportedVersion(Int)
    case corrupt(String)
    case invalid(String)
    case tooLarge(size: Int, max: Int)

    public var description: String {
        switch self {
        case .truncated: return "Il file è incompleto."
        case .badChecksum: return "Il checksum del file non corrisponde: il file è danneggiato."
        case .unsupportedVersion(let v): return "Versione del formato non supportata (\(v))."
        case .corrupt(let s): return "File non valido: \(s)"
        case .invalid(let s): return s
        case .tooLarge(let s, let m): return "Il quadrante pesa \(s / 1024) KB, il massimo è \(m / 1024) KB. Riduci le cifre o togli qualche elemento."
        }
    }
}

enum PixelCodec {
    static func rgb565(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Int { Int(r >> 3) << 11 | Int(g >> 2) << 5 | Int(b >> 3) }

    static func pack565(_ img: PixelImage, bigEndian: Bool) -> [UInt8] {
        var out = [UInt8](); out.reserveCapacity(img.width * img.height * 2)
        for i in 0..<(img.width * img.height) {
            let v = rgb565(img.rgba[i * 4], img.rgba[i * 4 + 1], img.rgba[i * 4 + 2])
            if bigEndian { out.append(UInt8(v >> 8)); out.append(UInt8(v & 255)) } else { out.appendLE16(v) }
        }
        return out
    }

    static func unpack565(_ d: [UInt8], width: Int, height: Int, bigEndian: Bool) throws -> PixelImage {
        guard d.count >= width * height * 2 else { throw FaceError.truncated }
        var img = PixelImage(width: width, height: height)
        for i in 0..<(width * height) {
            let v = bigEndian ? d.be16(i * 2) : d.le16(i * 2)
            let r = v >> 11, g = v >> 5 & 63, b = v & 31
            img.set(i, UInt8(r * 255 / 31), UInt8(g * 255 / 63), UInt8(b * 255 / 31), 255)
        }
        return img
    }

    static func pack6666(_ img: PixelImage) -> [UInt8] {
        var out = [UInt8](); out.reserveCapacity(img.width * img.height * 3)
        func q(_ v: UInt8) -> Int { (Int(v) * 63 + 127) / 255 }
        for i in 0..<(img.width * img.height) {
            let v = q(img.rgba[i * 4 + 3]) << 18 | q(img.rgba[i * 4]) << 12 | q(img.rgba[i * 4 + 1]) << 6 | q(img.rgba[i * 4 + 2])
            out.append(UInt8(v & 255)); out.append(UInt8(v >> 8 & 255)); out.append(UInt8(v >> 16))
        }
        return out
    }

    static func unpack6666(_ d: [UInt8], width: Int, height: Int) throws -> PixelImage {
        guard d.count >= width * height * 3 else { throw FaceError.truncated }
        var img = PixelImage(width: width, height: height)
        func e(_ v: Int) -> UInt8 { UInt8(((v & 63) * 255 + 31) / 63) }
        for i in 0..<(width * height) {
            let v = Int(d[i * 3]) | Int(d[i * 3 + 1]) << 8 | Int(d[i * 3 + 2]) << 16
            img.set(i, e(v >> 12), e(v >> 6), e(v), e(v >> 18))
        }
        return img
    }
}

/// Compressione per righe del formato 2:
/// `LE32 totale`, una tabella `LE32` con l'inizio di ogni riga, poi record `[n][ripetizioni][n pixel]`.
enum RowRLE {
    static func compress(_ px: [UInt8], width: Int, height: Int) -> [UInt8] {
        var table = [UInt8](), rows = [UInt8]()
        for y in 0..<height {
            table.appendLE32(height * 4 + rows.count)
            let base = y * width
            func same(_ a: Int, _ b: Int) -> Bool {
                px[(base + a) * 2] == px[(base + b) * 2] && px[(base + a) * 2 + 1] == px[(base + b) * 2 + 1]
            }
            func run(from x: Int) -> Int {
                var e = x + 1
                while e < width && e - x < 255 && same(e, x) { e += 1 }
                return e - x
            }
            func emit(_ from: Int, count: Int, repeats: Int) {
                rows.append(UInt8(count)); rows.append(UInt8(repeats))
                rows += px[((base + from) * 2)..<((base + from + count) * 2)]
            }
            var x = 0, literal = 0
            while x < width {
                let r = run(from: x)
                if r >= 4 {
                    if x > literal { emit(literal, count: x - literal, repeats: 1) }
                    emit(x, count: 1, repeats: r)
                    x += r; literal = x
                } else {
                    x += 1
                    if x - literal == 255 { emit(literal, count: 255, repeats: 1); literal = x }
                }
            }
            if width > literal { emit(literal, count: width - literal, repeats: 1) }
        }
        var out = [UInt8]()
        out.appendLE32(table.count + rows.count)
        return out + table + rows
    }

    /// Un fotogramma compresso comincia sempre con il totale e poi con l'offset della prima riga (= altezza × 4).
    static func looksCompressed(_ d: [UInt8], at o: Int, height: Int) -> Bool {
        guard height > 0, o + 8 <= d.count else { return false }
        let total = d.le32(o)
        return total > height * 4 && o + 4 + total <= d.count && d.le32(o + 4) == height * 4
    }

    /// Restituisce i pixel e quanti byte sono stati consumati.
    static func decompress(_ d: [UInt8], at o: Int, width: Int, height: Int) throws -> ([UInt8], Int) {
        guard o + 4 <= d.count else { throw FaceError.truncated }
        let total = d.le32(o), base = o + 4, end = base + total
        guard end <= d.count, total >= height * 4 else { throw FaceError.truncated }
        var out = [UInt8](repeating: 0, count: width * height * 2)
        for y in 0..<height {
            var p = base + d.le32(base + y * 4)
            var w = y * width * 2
            let rowEnd = w + width * 2
            while w < rowEnd {
                guard p + 2 <= end else { throw FaceError.corrupt("riga compressa troncata") }
                let n = Int(d[p]), rep = Int(d[p + 1]); p += 2
                guard n > 0, rep > 0, p + n * 2 <= end else { throw FaceError.corrupt("record compresso non valido") }
                for k in 0..<n { for _ in 0..<rep where w < rowEnd {
                    out[w] = d[p + k * 2]; out[w + 1] = d[p + k * 2 + 1]; w += 2
                } }
                p += n * 2
            }
        }
        return (out, 4 + total)
    }
}

/// LZ4 "raw block", usato dai formati 3 e 4.
public enum LZ4Block {
    public static func compress(_ s: [UInt8]) -> [UInt8] {
        var out = [UInt8](); out.reserveCapacity(s.count / 2 + 16)
        var table = [Int](repeating: -1, count: 1 << 14)
        var anchor = 0, i = 0
        let matchLimit = s.count - 5, searchLimit = s.count - 12
        func u32(_ p: Int) -> UInt32 {
            UInt32(s[p]) | UInt32(s[p + 1]) << 8 | UInt32(s[p + 2]) << 16 | UInt32(s[p + 3]) << 24
        }
        func length(_ v: Int) { var v = v; while v >= 255 { out.append(255); v -= 255 }; out.append(UInt8(v)) }
        func sequence(literalsTo end: Int, offset: Int, match: Int) {
            let lit = end - anchor, m = match - 4
            out.append(UInt8(min(lit, 15) << 4 | (offset > 0 ? min(m, 15) : 0)))
            if lit >= 15 { length(lit - 15) }
            out += s[anchor..<end]
            if offset > 0 { out.appendLE16(offset); if m >= 15 { length(m - 15) } }
        }
        while i <= searchLimit {
            let v = u32(i), h = Int((v &* 2654435761) >> 18)
            let c = table[h]; table[h] = i
            if c >= 0, i - c <= 65535, u32(c) == v {
                var len = 4
                while i + len < matchLimit && s[c + len] == s[i + len] { len += 1 }
                sequence(literalsTo: i, offset: i - c, match: len)
                i += len; anchor = i
            } else { i += 1 }
        }
        sequence(literalsTo: s.count, offset: 0, match: 4)
        return out
    }

    public static func decompress(_ s: ArraySlice<UInt8>, size: Int) throws -> [UInt8] {
        var out = [UInt8](); out.reserveCapacity(size)
        var p = s.startIndex
        let end = s.endIndex
        func next() throws -> Int { guard p < end else { throw FaceError.truncated }; defer { p += 1 }; return Int(s[p]) }
        func extended(_ v: Int) throws -> Int {
            var v = v
            if v == 15 { var b = 255; while b == 255 { b = try next(); v += b } }
            return v
        }
        while p < end {
            let token = try next()
            let lit = try extended(token >> 4)
            guard lit <= end - p, out.count + lit <= size else { throw FaceError.corrupt("LZ4: letterali") }
            out += s[p..<(p + lit)]; p += lit
            if p == end { break }
            let lo = try next(), offset = try lo | next() << 8
            let len = try extended(token & 15) + 4
            guard offset > 0, offset <= out.count, out.count + len <= size else { throw FaceError.corrupt("LZ4: offset") }
            var from = out.count - offset
            for _ in 0..<len { out.append(out[from]); from += 1 }
        }
        guard out.count == size else { throw FaceError.corrupt("LZ4: dimensione inattesa") }
        return out
    }
}
