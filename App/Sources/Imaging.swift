import FaceKit
import SwiftUI
import UIKit

extension PixelImage {
    var uiImage: UIImage {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let cg = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return UIImage() }
        return UIImage(cgImage: cg)
    }

    /// Disegna con Core Graphics in coordinate UIKit (origine in alto) e converte in pixel.
    static func drawn(width: Int, height: Int, _ body: (CGSize) -> Void) -> PixelImage {
        var px = [UInt8](repeating: 0, count: width * height * 4)
        px.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(ctx)
            body(CGSize(width: width, height: height))
            UIGraphicsPopContext()
        }
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 0 && px[i + 3] < 255 {
            let a = Int(px[i + 3])
            for k in 0..<3 { px[i + k] = UInt8(min(255, Int(px[i + k]) * 255 / a)) }
        }
        return PixelImage(width: width, height: height, rgba: px)
    }

    /// Riempie `width × height` ritagliando i bordi in eccesso.
    static func filling(_ image: UIImage, width: Int, height: Int) -> PixelImage {
        drawn(width: width, height: height) { size in
            let k = max(size.width / max(1, image.size.width), size.height / max(1, image.size.height))
            let w = image.size.width * k, h = image.size.height * k
            image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
    }
}

/// Testo con i font di sistema.
struct SystemGlyphRenderer: GlyphRenderer {
    private func font(_ style: FontStyle, _ weight: FontWeight, cellHeight: Int) -> UIFont {
        let w: UIFont.Weight
        switch weight {
        case .light: w = .light
        case .regular: w = .regular
        case .bold: w = .bold
        case .black: w = .black
        }
        func make(_ size: CGFloat) -> UIFont {
            let base = UIFont.systemFont(ofSize: size, weight: w)
            let design: UIFontDescriptor.SystemDesign
            switch style {
            case .standard: return base
            case .condensed: return UIFont.systemFont(ofSize: size, weight: w, width: .condensed)
            case .rounded: design = .rounded
            case .monospaced: design = .monospaced
            case .serif: design = .serif
            }
            return base.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: size) } ?? base
        }
        // Le cifre occupano l'82% dell'altezza della cella.
        let probe = make(100)
        return make(CGFloat(cellHeight) * 0.82 * 100 / probe.capHeight)
    }

    func width(of text: String, height: Int, font style: FontStyle, weight: FontWeight) -> Int {
        let s = (text as NSString).size(withAttributes: [.font: font(style, weight, cellHeight: height)])
        return Int(s.width.rounded(.up)) + 2
    }

    func render(_ text: String, width: Int, height: Int, font style: FontStyle, weight: FontWeight, color: RGB) -> PixelImage {
        let f = font(style, weight, cellHeight: height)
        let attributes: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color.uiColor]
        return PixelImage.drawn(width: width, height: height) { size in
            let w = (text as NSString).size(withAttributes: attributes).width
            let baseline = (size.height + f.capHeight) / 2
            (text as NSString).draw(at: CGPoint(x: (size.width - w) / 2, y: baseline - f.ascender), withAttributes: attributes)
        }
    }
}

extension RGB {
    var uiColor: UIColor { UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1) }
    var color: Color { Color(uiColor: uiColor) }

    init(_ color: Color) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ v: CGFloat) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        self.init(c(r), c(g), c(b))
    }
}

extension Binding where Value == RGB {
    var asColor: Binding<Color> {
        Binding<Color>(get: { wrappedValue.color }, set: { wrappedValue = RGB($0) })
    }
}
