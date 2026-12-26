/// Comandi Bluetooth usati dall'app. Volutamente pochi: solo lettura della configurazione
/// e invio di un quadrante. Nessun comando di firmware o di cancellazione dati.
public enum WatchProtocol {
    public static let commandService = "55FF", commandWrite = "33F1", commandNotify = "33F2"
    public static let dataService = "56FF", dataWrite = "34F1", dataNotify = "34F2"

    public static let readDialConfig: [UInt8] = [0x26, 0x01]
    public static let prepareUpload: [UInt8] = [0x26, 0x02]
    public static let finishUpload: [UInt8] = [0x26, 0x03, 0x00]
    public static let readVersion: [UInt8] = [0xA1]
}

/// Risposta a `26 01`: che cosa accetta l'orologio.
public struct DialConfig: Equatable, Codable, Sendable {
    public var dialNumber: Int
    public var width: Int, height: Int
    public var screenType: Int
    public var maxSize: Int
    /// Livello di compatibilità, usato come versione del formato del file.
    public var formatVersion: Int

    public init(dialNumber: Int, width: Int, height: Int, screenType: Int, maxSize: Int, formatVersion: Int) {
        self.dialNumber = dialNumber; self.width = width; self.height = height
        self.screenType = screenType; self.maxSize = maxSize; self.formatVersion = formatVersion
    }

    public init?(packet p: [UInt8]) {
        guard p.count >= 15, p[0] == 0x26, p[1] == 0x01 else { return nil }
        // Alcuni modelli rispondono con 15 byte, senza livello di compatibilità: formato 1.
        let level = p.count > 15 ? Int(p[15]) : 1
        self.init(dialNumber: p.be32(2), width: p.be16(6), height: p.be16(8), screenType: Int(p[10]),
                  maxSize: p.be32(11), formatVersion: level == 0 || level == 0xFF ? 1 : level)
        guard (100...1024).contains(width), (100...1024).contains(height), maxSize > 0 else { return nil }
    }

    public enum CurrentFace: Equatable, Sendable { case catalog(Int), custom, unknown }

    /// Quale quadrante scaricato risulta sull'orologio. Se ne può leggere solo il numero, non il contenuto.
    public var currentFace: CurrentFace {
        switch dialNumber {
        case 0xFFFF_FFFE: return .custom
        case 0, 0xFFFF_FFFF: return .unknown
        default: return .catalog(dialNumber)
        }
    }

    public var isFormatSupported: Bool { (1...4).contains(formatVersion) }
}

/// Macchina a stati dell'invio, senza dipendenze da CoreBluetooth così è verificabile con i test.
public struct UploadSession: Sendable {
    public enum Action: Equatable, Sendable {
        /// Scrivi un comando su 33F1.
        case command([UInt8])
        /// Scrivi questi pacchetti su 34F1, in ordine.
        case packets([[UInt8]])
        /// Quando i pacchetti sono usciti tutti, attendi 500 ms e invia `finishUpload`.
        case finishAfterDrain
        case completed
        case failed(String)
    }

    static let blockSize = 4096
    let data: [UInt8]
    let chunk: Int
    private(set) var index = 0
    private var block = 0
    private var resends = 0
    private enum Phase { case idle, preparing, sending, finishing, ended }
    private var phase = Phase.idle

    /// - Parameter maxPacket: byte massimi per scrittura (MTU meno 3).
    public init(data: [UInt8], maxPacket: Int) {
        self.data = data; chunk = max(17, min(maxPacket, 244) - 3)
    }

    var total: Int { (data.count + chunk - 1) / chunk }
    public var progress: Double { total == 0 ? 0 : Double(index) / Double(total) }

    public mutating func start() -> [Action] {
        guard total > 0, total <= 0x10000 else { phase = .ended; return [.failed("Il file non può essere inviato.")] }
        phase = .preparing
        return [.command(WatchProtocol.prepareUpload)]
    }

    public mutating func receive(_ p: [UInt8]) -> [Action] {
        guard p.count >= 2, p[0] == 0x26 else { return [] }
        if p[1] == 0x02, phase == .preparing { phase = .sending; return sendNextBlock() }
        guard p[1] == 0x03, p.count >= 3, phase == .sending || phase == .finishing else { return [] }
        switch p[2] {
        case 0x04:
            return phase == .sending ? sendNextBlock() : []
        case 0x00:
            guard phase == .finishing else { return [] }
            phase = .ended; return [.completed]
        case 0x01:
            phase = .ended; return [.failed("L'orologio ha rifiutato il file (checksum errato). Riprova.")]
        case 0x02:
            phase = .ended; return [.failed("L'orologio dice che il quadrante è troppo grande.")]
        case 0x03:
            guard p.count >= 5 else { return [] }
            resends += 1
            guard resends <= 20 else { phase = .ended; return [.failed("Troppi errori di trasmissione. Avvicina l'orologio e riprova.")] }
            index = min(total - 1, max(0, p.be16(3) - 1))
            block = index * chunk / Self.blockSize
            phase = .sending
            return sendNextBlock()
        default:
            return []
        }
    }

    /// Invia fino al prossimo confine di 4 KB (poi si attende `26 03 04`) oppure fino alla fine.
    private mutating func sendNextBlock() -> [Action] {
        var packets: [[UInt8]] = []
        while index < total {
            let from = index * chunk, to = min(from + chunk, data.count)
            packets.append([0x27, UInt8(index >> 8), UInt8(index & 255)] + data[from..<to])
            index += 1
            let current = to / Self.blockSize
            if current != block && index < total { block = current; return [.packets(packets)] }
        }
        phase = .finishing
        return [.packets(packets), .finishAfterDrain]
    }
}
