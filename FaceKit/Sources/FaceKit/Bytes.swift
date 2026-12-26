extension Array where Element == UInt8 {
    mutating func appendLE16(_ v: Int) { append(UInt8(v & 255)); append(UInt8(v >> 8 & 255)) }
    mutating func appendLE32(_ v: Int) { appendLE16(v & 0xFFFF); appendLE16(v >> 16 & 0xFFFF) }
    func le16(_ o: Int) -> Int { Int(self[o]) | Int(self[o + 1]) << 8 }
    func le32(_ o: Int) -> Int { le16(o) | le16(o + 2) << 16 }
    func be16(_ o: Int) -> Int { Int(self[o]) << 8 | Int(self[o + 1]) }
    func be32(_ o: Int) -> Int { be16(o) << 16 | be16(o + 2) }
}

public enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }
    public static func checksum<S: Sequence>(_ bytes: S) -> UInt32 where S.Element == UInt8 {
        ~bytes.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 255)] ^ ($0 >> 8) }
    }
}
