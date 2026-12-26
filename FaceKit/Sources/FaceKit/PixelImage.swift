/// Colore RGB a 8 bit.
public struct RGB: Codable, Hashable, Sendable {
    public var r: UInt8, g: UInt8, b: UInt8
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }
    public static let white = RGB(255, 255, 255)
    public static let black = RGB(0, 0, 0)
}

/// Immagine RGBA (alpha non premoltiplicato), indipendente da UIKit.
public struct PixelImage: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public var rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) {
        precondition(width >= 0 && height >= 0 && rgba.count == width * height * 4)
        self.width = width; self.height = height; self.rgba = rgba
    }

    /// Immagine completamente trasparente.
    public init(width: Int, height: Int) {
        self.init(width: width, height: height, rgba: [UInt8](repeating: 0, count: width * height * 4))
    }

    public init(width: Int, height: Int, fill c: RGB) {
        self.init(width: width, height: height)
        for i in 0..<(width * height) { set(i, c.r, c.g, c.b, 255) }
    }

    @inline(__always)
    public mutating func set(_ i: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) {
        rgba[i * 4] = r; rgba[i * 4 + 1] = g; rgba[i * 4 + 2] = b; rgba[i * 4 + 3] = a
    }

    public var isOpaque: Bool {
        var i = 3
        while i < rgba.count { if rgba[i] != 255 { return false }; i += 4 }
        return true
    }

    /// Disegna `src` sopra questa immagine; le parti fuori dai bordi vengono tagliate.
    public mutating func draw(_ src: PixelImage, x: Int, y: Int) {
        let x0 = max(0, -x), x1 = min(src.width, width - x)
        let y0 = max(0, -y), y1 = min(src.height, height - y)
        guard x0 < x1, y0 < y1 else { return }
        for sy in y0..<y1 {
            for sx in x0..<x1 {
                let s = (sy * src.width + sx) * 4
                blend((y + sy) * width + x + sx,
                      src.rgba[s], src.rgba[s + 1], src.rgba[s + 2], src.rgba[s + 3])
            }
        }
    }

    @inline(__always)
    mutating func blend(_ i: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) {
        if a == 0 { return }
        let d = i * 4
        if a == 255 || rgba[d + 3] == 0 { set(i, r, g, b, a); return }
        let sa = Int(a), da = Int(rgba[d + 3])
        let outA = sa * 255 + da * (255 - sa)          // scala 255²
        func mix(_ s: UInt8, _ t: UInt8) -> UInt8 {
            UInt8((Int(s) * sa * 255 + Int(t) * da * (255 - sa) + outA / 2) / outA)
        }
        set(i, mix(r, rgba[d]), mix(g, rgba[d + 1]), mix(b, rgba[d + 2]), UInt8((outA + 127) / 255))
    }

    /// Riduzione/ingrandimento con media d'area (buona qualità per rimpicciolire).
    public func resized(width w: Int, height h: Int) -> PixelImage {
        if w == width && h == height { return self }
        var out = PixelImage(width: w, height: h)
        guard width > 0, height > 0 else { return out }
        for y in 0..<h {
            let y0 = y * height / h, y1 = max(y0 + 1, (y + 1) * height / h)
            for x in 0..<w {
                let x0 = x * width / w, x1 = max(x0 + 1, (x + 1) * width / w)
                var r = 0, g = 0, b = 0, a = 0
                for sy in y0..<y1 { for sx in x0..<x1 {
                    let s = (sy * width + sx) * 4, sa = Int(rgba[s + 3])
                    r += Int(rgba[s]) * sa; g += Int(rgba[s + 1]) * sa; b += Int(rgba[s + 2]) * sa; a += sa
                } }
                if a > 0 {
                    out.set(y * w + x, UInt8(r / a), UInt8(g / a), UInt8(b / a), UInt8(a / ((y1 - y0) * (x1 - x0))))
                }
            }
        }
        return out
    }

    /// Ricolora mantenendo luminosità e trasparenza.
    public func tinted(_ c: RGB) -> PixelImage {
        var out = self
        for i in 0..<(width * height) {
            let l = Int(max(rgba[i * 4], rgba[i * 4 + 1], rgba[i * 4 + 2]))
            out.set(i, UInt8(Int(c.r) * l / 255), UInt8(Int(c.g) * l / 255), UInt8(Int(c.b) * l / 255), rgba[i * 4 + 3])
        }
        return out
    }

    public var averageColor: RGB {
        let n = max(1, width * height)
        var r = 0, g = 0, b = 0
        for i in 0..<(width * height) { r += Int(rgba[i * 4]); g += Int(rgba[i * 4 + 1]); b += Int(rgba[i * 4 + 2]) }
        return RGB(UInt8(r / n), UInt8(g / n), UInt8(b / n))
    }

    /// Prepara un elemento per i formati senza alpha: trasparente = nero puro, bordi sfumati
    /// con lo sfondo sottostante, e nessun pixel visibile che diventi nero puro per errore.
    public func flattened(under: (_ x: Int, _ y: Int) -> RGB) -> PixelImage {
        var out = PixelImage(width: width, height: height, fill: .black)
        for y in 0..<height { for x in 0..<width {
            let i = y * width + x, a = Int(rgba[i * 4 + 3])
            if a < 8 { continue }
            let u = under(x, y)
            func m(_ s: UInt8, _ d: UInt8) -> UInt8 { UInt8((Int(s) * a + Int(d) * (255 - a)) / 255) }
            let r = m(rgba[i * 4], u.r), g = m(rgba[i * 4 + 1], u.g), b = m(rgba[i * 4 + 2], u.b)
            out.setVisible(i, r, g, b, 255)
        } }
        return out
    }

    /// Come `set`, ma evita il nero puro che l'orologio interpreta come trasparente.
    mutating func setVisible(_ i: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) {
        if r < 8 && g < 4 && b < 8 { set(i, 8, 4, 8, a) } else { set(i, r, g, b, a) }
    }

    func avoidingPureBlack() -> PixelImage {
        var out = self
        for i in 0..<(width * height) where rgba[i * 4 + 3] > 0 {
            out.setVisible(i, rgba[i * 4], rgba[i * 4 + 1], rgba[i * 4 + 2], rgba[i * 4 + 3])
        }
        return out
    }
}
