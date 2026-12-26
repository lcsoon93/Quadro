import XCTest
@testable import FaceKit

/// Disegna rettangoli pieni con un bordo semitrasparente: basta per provare formato e impaginazione.
struct BoxRenderer: GlyphRenderer {
    func width(of text: String, height: Int, font: FontStyle, weight: FontWeight) -> Int { text.count * height / 2 + 1 }
    func render(_ text: String, width: Int, height: Int, font: FontStyle, weight: FontWeight, color: RGB) -> PixelImage {
        var img = PixelImage(width: width, height: height)
        let seed = text.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 5 + 2
        for y in 2..<(height - 2) { for x in 1..<(width - 1) where (x + y) % seed != 0 {
            img.set(y * width + x, color.r, color.g, color.b, x == 1 ? 120 : 255)
        } }
        return img
    }
}

struct LCG { // generatore ripetibile
    var s: UInt32 = 7
    mutating func next() -> UInt8 { s = s &* 1664525 &+ 1013904223; return UInt8(s >> 24) }
}

final class CodecTests: XCTestCase {
    func testCRC() { XCTAssertEqual(CRC32.checksum(Array("123456789".utf8)), 0xCBF4_3926) }

    func testLZ4KnownVector() throws {
        // Vettore scritto a mano dalla specifica LZ4: 1 letterale "a", copia di 9 da offset 1, poi 5 letterali.
        let block: [UInt8] = [0x15, 0x61, 0x01, 0x00, 0x50, 0x61, 0x61, 0x61, 0x61, 0x62]
        XCTAssertEqual(try LZ4Block.decompress(block[...], size: 15), Array("aaaaaaaaaaaaaab".utf8))
    }

    func testLZ4RoundTrip() throws {
        var g = LCG()
        for n in [0, 1, 4, 5, 12, 13, 14, 300, 5000, 200_000] {
            let noise = (0..<n).map { _ in g.next() }
            let runs = (0..<n).map { UInt8($0 / 700 % 5) }
            let mixed = (0..<n).map { $0 % 900 < 600 ? UInt8($0 % 7) : g.next() }
            for d in [noise, runs, mixed] {
                XCTAssertEqual(try LZ4Block.decompress(LZ4Block.compress(d)[...], size: n), d)
            }
        }
        XCTAssertLessThan(LZ4Block.compress([UInt8](repeating: 3, count: 100_000)).count, 1000)
    }

    func testRowRLEFormat() {
        // 2 righe da 4 pixel: una uniforme, una tutta diversa.
        let px: [UInt8] = [9, 9, 9, 9, 9, 9, 9, 9, 1, 1, 2, 2, 3, 3, 4, 4]
        XCTAssertEqual(RowRLE.compress(px, width: 4, height: 2),
                       [22, 0, 0, 0, 8, 0, 0, 0, 12, 0, 0, 0, 1, 4, 9, 9, 4, 1, 1, 1, 2, 2, 3, 3, 4, 4])
    }

    func testRowRLERoundTrip() throws {
        var g = LCG()
        for w in [1, 2, 3, 254, 255, 256, 466, 600] {
            for mode in 0..<3 {
                let px = (0..<(w * 3)).flatMap { i -> [UInt8] in
                    mode == 0 ? [5, 6] : mode == 1 ? [g.next(), g.next()] : (i % 40 < 25 ? [1, 2] : [g.next(), 0])
                }
                let packed = RowRLE.compress(px, width: w, height: 3)
                XCTAssertTrue(RowRLE.looksCompressed(packed, at: 0, height: 3))
                let (out, used) = try RowRLE.decompress(packed, at: 0, width: w, height: 3)
                XCTAssertEqual(out, px); XCTAssertEqual(used, packed.count)
            }
        }
    }
}

final class WatchFaceTests: XCTestCase {
    func builder(_ t: Template = .digital, w: Int = 466, h: Int = 466) -> FaceBuilder {
        FaceBuilder(project: t.project(id: "t", width: w, height: h, renderer: BoxRenderer()), renderer: BoxRenderer())
    }

    func testHeaderLayout() throws {
        let img = PixelImage(width: 4, height: 4, fill: .white)
        let d = try WatchFace(width: 466, height: 400, version: 2, blocks: [FaceBlock(type: 17, x: 0, y: 0, frames: [img])]).encoded()
        XCTAssertEqual(Array(d[0..<4]), [0xFE, 0xFF, 0xFF, 0xFF])
        XCTAssertEqual(d.le32(4), d.count - 24)
        XCTAssertEqual(d.le32(8), Int(CRC32.checksum(d[24...])))
        XCTAssertEqual(Array(d[12..<24]), [0xD2, 1, 0x90, 1, 0, 1, 0xFF, 2, 0xFF, 0xFF, 0xFF, 0xFF])
        XCTAssertEqual(d.le16(24), 17)
        XCTAssertEqual(d.le32(28), 50, "indirizzo contato dall'inizio del file")
        XCTAssertEqual(Array(d[48..<50]), [0, 0])
    }

    func testTemplatesRoundTripInEveryVersion() throws {
        for t in Template.allCases { for v in 1...4 {
            let b = builder(t, w: 240, h: 240)
            let data = try b.build(version: v, maxSize: 1 << 24)
            let face = try WatchFace(data: data)
            XCTAssertEqual(face.version, v)
            XCTAssertEqual(try WatchFace(data: face.encoded()), face, "\(t) v\(v)")
            // Ciò che si rilegge deve somigliare all'anteprima dell'editor.
            let a = b.render(), c = Compositor.render(face)
            let diff = zip(a.rgba, c.rgba).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) } / a.rgba.count
            XCTAssertLessThan(diff, 6, "\(t) v\(v)")
        } }
    }

    func testFitsInOneMegabyteWithPhoto() throws {
        var g = LCG()
        var noise = PixelImage(width: 466, height: 466)
        for i in 0..<(466 * 466) { noise.set(i, g.next(), g.next(), g.next(), 255) }
        for v in [2, 3] {
            var b = builder(.digital)
            b.project.background = .photo; b.photo = noise
            let d = try b.build(version: v, maxSize: 1 << 20)
            XCTAssertLessThanOrEqual(d.count, 1 << 20)
            XCTAssertNoThrow(try WatchFace(data: d))
        }
    }

    func testErrors() throws {
        var b = builder(w: 240, h: 240)
        XCTAssertThrowsError(try b.build(version: 2, maxSize: 1000))
        XCTAssertThrowsError(try b.build(version: 7, maxSize: 1 << 20))
        let good = try b.build(version: 2, maxSize: 1 << 20)
        var bad = good; bad[500] ^= 1
        XCTAssertThrowsError(try WatchFace(data: bad)) { XCTAssertEqual($0 as? FaceError, .badChecksum) }
        XCTAssertThrowsError(try WatchFace(data: Array(good.prefix(400))))
        XCTAssertThrowsError(try WatchFace(data: []))
        b.project.layers[0].x = 200
        XCTAssertThrowsError(try b.build(version: 2, maxSize: 1 << 20), "fuori dallo schermo")
    }

    /// File corrotti ma con checksum valido: devono dare errore, mai far chiudere l'app.
    func testFuzzedFilesNeverCrash() throws {
        var g = LCG()
        for v in 1...4 {
            let good = try builder(.analog, w: 100, h: 100).build(version: v, maxSize: 1 << 20)
            for _ in 0..<150 {
                var d = good
                for _ in 0..<4 {
                    let at = 24 + (Int(g.next()) << 8 | Int(g.next())) % (g.next() < 160 ? 150 : d.count - 24)
                    d[at] = g.next()
                }
                let c = Int(CRC32.checksum(d[24...]))
                for k in 0..<4 { d[8 + k] = UInt8(c >> (8 * k) & 255) }
                _ = try? WatchFace(data: d)
            }
        }
    }

    func testImportMoveAndTint() throws {
        let source = try WatchFace(data: builder(w: 240, h: 240).build(version: 2, maxSize: 1 << 20))
        var p = FaceProject(id: "i", name: "Importato", importing: source)
        XCTAssertFalse(p.canAdd(.time)); XCTAssertTrue(p.canAdd(.steps))
        let k = p.layers.firstIndex { $0.kind == .imported(57) }!
        p.layers[k].x += 5; p.layers[k].tint = RGB(255, 0, 0)
        let out = try WatchFace(data: FaceBuilder(project: p, renderer: BoxRenderer(), base: source).build(version: 2, maxSize: 1 << 20))
        XCTAssertEqual(out.block(57)!.x, source.block(57)!.x + 5)
        XCTAssertTrue(out.block(57)!.frames.allSatisfy { f in (0..<(f.width * f.height)).allSatisfy { f.rgba[$0 * 4 + 1] < 8 } })
        XCTAssertEqual(out.block(58), source.block(58))
    }

    func testProjectCodable() throws {
        let p = Template.sport.project(id: "x", width: 466, height: 466, renderer: BoxRenderer())
        XCTAssertEqual(try JSONDecoder().decode(FaceProject.self, from: JSONEncoder().encode(p)), p)
    }
}

final class ProtocolTests: XCTestCase {
    func testDialConfig() {
        // Risposta osservata su un T60, documentata pubblicamente.
        let c = DialConfig(packet: [0x26, 1, 0, 0xF4, 0x37, 0x89, 1, 0x40, 1, 0x7C, 1, 0, 0x10, 0, 0, 2, 1, 0, 0, 0])
        XCTAssertEqual(c, DialConfig(dialNumber: 0x00F4_3789, width: 320, height: 380, screenType: 1, maxSize: 1_048_576, formatVersion: 2))
        XCTAssertNil(DialConfig(packet: [0x26, 2]))
        XCTAssertEqual(c?.currentFace, .catalog(0x00F4_3789))
        let short = DialConfig(packet: [0x26, 1, 0xFF, 0xFF, 0xFF, 0xFE, 1, 0x40, 1, 0x7C, 1, 0, 0x10, 0, 0])
        XCTAssertEqual(short?.formatVersion, 1); XCTAssertEqual(short?.currentFace, .custom)
    }

    /// Orologio simulato: conferma ogni 4 KB e controlla di aver ricevuto tutto.
    func simulate(size: Int, packet: Int, loseAt: Int? = nil) -> (received: [UInt8], ok: Bool) {
        var g = LCG()
        let data = (0..<size).map { _ in g.next() }
        var s = UploadSession(data: data, maxPacket: packet)
        var queue = s.start(), rx = [Int: [UInt8]](), lost = loseAt
        while !queue.isEmpty {
            switch queue.removeFirst() {
            case .command(let c): XCTAssertEqual(c, [0x26, 2]); queue += s.receive([0x26, 2])
            case .packets(let ps):
                for p in ps {
                    XCTAssertLessThanOrEqual(p.count, packet); XCTAssertEqual(p[0], 0x27)
                    let i = p.be16(1)
                    if i == lost { continue }
                    rx[i] = Array(p[3...])
                }
                if queue.first != .finishAfterDrain { queue += s.receive([0x26, 3, 4]) }
            case .finishAfterDrain:
                if let l = lost { lost = nil; queue += s.receive([0x26, 3, 3, UInt8((l + 1) >> 8), UInt8((l + 1) & 255)]) }
                else { queue += s.receive([0x26, 3, 0]) }
            case .completed: return (rx.keys.sorted().flatMap { rx[$0]! }, rx.keys.sorted().flatMap { rx[$0]! } == data)
            case .failed(let e): XCTFail(e); return ([], false)
            }
        }
        XCTFail("sessione bloccata"); return ([], false)
    }

    func testUpload() {
        for size in [1, 100, 4096, 4097, 50_000, 931_406] { for packet in [20, 182, 244] {
            if size / (packet - 3) > 0xFFFF { continue }
            XCTAssertTrue(simulate(size: size, packet: packet).ok, "\(size)/\(packet)")
        } }
        XCTAssertTrue(simulate(size: 50_000, packet: 182, loseAt: 77).ok)
    }

    func testRejections() {
        var s = UploadSession(data: [UInt8](repeating: 1, count: 10), maxPacket: 182)
        _ = s.start(); XCTAssertEqual(s.receive([0x26, 3, 0]), [], "nessun falso completamento")
        _ = s.receive([0x26, 2])
        guard case .failed = s.receive([0x26, 3, 1]).first else { return XCTFail() }
        XCTAssertEqual(s.receive([0x26, 3, 0]), [])
    }
}
