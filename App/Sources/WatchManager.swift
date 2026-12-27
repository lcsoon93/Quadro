import Combine
import CoreBluetooth
import FaceKit
import UIKit

/// Collegamento con l'orologio. Tutto gira sulla coda principale.
final class WatchManager: NSObject, ObservableObject {
    enum Phase: Equatable { case off, idle, scanning, connecting, ready }
    enum Upload: Equatable { case none, sending(Double), done, failed(String) }
    struct Found: Identifiable, Equatable { let id: UUID; let name: String; let connected: Bool; let rssi: Int }

    @Published private(set) var phase = Phase.off
    @Published private(set) var found: [Found] = []
    @Published private(set) var name: String?
    @Published private(set) var firmware: String?
    @Published private(set) var config: DialConfig?
    @Published private(set) var upload = Upload.none
    @Published private(set) var problem: String?
    @Published private(set) var log: [String] = []

    private var central: CBCentralManager?
    private var known: [UUID: CBPeripheral] = [:]
    private var peripheral: CBPeripheral?
    private var command: CBCharacteristic?
    private var data: CBCharacteristic?
    private var session: UploadSession?
    private var pending: [[UInt8]] = []
    private var finishWhenDrained = false
    private var watchdog: DispatchWorkItem?

    private static let sizeKey = "lastScreen"
    private let commandService = CBUUID(string: WatchProtocol.commandService)
    private let dataService = CBUUID(string: WatchProtocol.dataService)

    /// Schermo dell'ultimo orologio collegato; 360×360 (S10) finché non è noto.
    var screenSize: (width: Int, height: Int) {
        if let c = config { return (c.width, c.height) }
        let s = UserDefaults.standard.array(forKey: Self.sizeKey) as? [Int] ?? []
        return s.count == 2 ? (s[0], s[1]) : (360, 360)
    }

    var isUploading: Bool { session != nil }

    // MARK: Ricerca e connessione

    func scan() {
        guard let central else {
            // Creato solo ora, così il permesso Bluetooth viene chiesto quando serve.
            central = CBCentralManager(delegate: self, queue: .main)
            return
        }
        guard central.state == .poweredOn, phase != .ready, phase != .connecting else { return }
        problem = nil; found = []; phase = .scanning
        // Un orologio già collegato a iOS o a GloryFit non si annuncia più: va chiesto al sistema.
        for p in central.retrieveConnectedPeripherals(withServices: [commandService]) { add(p, connected: true, rssi: 0) }
        central.scanForPeripherals(withServices: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.stopScan() }
    }

    func stopScan() {
        guard phase == .scanning else { return }
        central?.stopScan(); phase = .idle
    }

    private func add(_ p: CBPeripheral, connected: Bool, rssi: Int) {
        guard let n = p.name, !n.isEmpty else { return }
        known[p.identifier] = p
        let f = Found(id: p.identifier, name: n, connected: connected, rssi: rssi)
        if let i = found.firstIndex(where: { $0.id == f.id }) {
            if !found[i].connected { found[i] = f }
        } else { found.append(f) }
    }

    func connect(_ f: Found) {
        guard let central, let p = known[f.id] else { return }
        central.stopScan()
        log = []; problem = nil; config = nil; firmware = nil; command = nil; data = nil
        peripheral = p; p.delegate = self; name = f.name; phase = .connecting
        note("Connessione a \(f.name)")
        central.connect(p)
        arm(20, "L'orologio non risponde. Avvicinalo, chiudi l'app GloryFit e riprova.")
    }

    func disconnect() {
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        reset()
    }

    private func reset() {
        disarm()
        peripheral = nil; command = nil; data = nil; config = nil; name = nil; firmware = nil
        session = nil; pending = []; finishWhenDrained = false
        phase = central?.state == .poweredOn ? .idle : .off
    }

    // MARK: Invio

    func send(_ bytes: [UInt8]) {
        guard session == nil else { return }
        guard phase == .ready, let p = peripheral, let c = config, data != nil else {
            upload = .failed("L'orologio non è collegato."); return
        }
        guard bytes.count <= c.maxSize else {
            upload = .failed(FaceError.tooLarge(size: bytes.count, max: c.maxSize).description); return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        var s = UploadSession(data: bytes, maxPacket: p.maximumWriteValueLength(for: .withoutResponse))
        note("Invio di \(bytes.count) byte, pacchetti da \(min(244, p.maximumWriteValueLength(for: .withoutResponse)))")
        let actions = s.start()
        session = s; upload = .sending(0)
        perform(actions)
    }

    func cancelUpload() { if session != nil { endUpload(.failed("Invio annullato.")) } }
    func clearUpload() { if session == nil { upload = .none } }

    private func perform(_ actions: [UploadSession.Action]) {
        for a in actions {
            switch a {
            case .command(let c): write(c)
            case .packets(let p): pending += p
            case .finishAfterDrain: finishWhenDrained = true
            case .completed: endUpload(.done); return
            case .failed(let m): endUpload(.failed(m)); return
            }
        }
        if !actions.isEmpty { arm(20, "L'orologio ha smesso di rispondere durante l'invio. Riprova.") }
        pump()
    }

    private func pump() {
        guard let p = peripheral, let ch = data, session != nil else { return }
        while !pending.isEmpty, p.canSendWriteWithoutResponse {
            p.writeValue(Data(pending.removeFirst()), for: ch, type: .withoutResponse)
        }
        guard pending.isEmpty, finishWhenDrained else { return }
        finishWhenDrained = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.session != nil, self.pending.isEmpty else { return }
            self.write(WatchProtocol.finishUpload)
        }
    }

    private func endUpload(_ result: Upload) {
        disarm()
        session = nil; pending = []; finishWhenDrained = false; upload = result
        UIApplication.shared.isIdleTimerDisabled = false
        note("Fine invio: \(result)")
    }

    // MARK: Utilità

    private func write(_ bytes: [UInt8]) {
        guard let p = peripheral, let ch = command else { return }
        note("→ \(hex(bytes))")
        p.writeValue(Data(bytes), for: ch, type: ch.properties.contains(.write) ? .withResponse : .withoutResponse)
    }

    private func arm(_ seconds: Double, _ message: String) {
        disarm()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.session != nil { self.endUpload(.failed(message)); return }
            self.disconnect()
            self.problem = message
        }
        watchdog = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    private func disarm() { watchdog?.cancel(); watchdog = nil }
    private func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02X", $0) }.joined(separator: " ") }

    private func note(_ s: String) {
        log.append(s)
        if log.count > 400 { log.removeFirst(100) }
    }
}

extension WatchManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn:
            if phase == .off { phase = .idle; scan() }
        case .unauthorized:
            phase = .off; problem = "Permesso Bluetooth negato: attivalo in Impostazioni › Quadro."
        case .poweredOff:
            if session != nil { endUpload(.failed("Il Bluetooth è stato spento.")) }
            reset(); problem = "Il Bluetooth è spento."
        default: phase = .off
        }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        add(p, connected: false, rssi: rssi.intValue)
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        guard p == peripheral else { return }
        note("Collegato, cerco i servizi")
        p.discoverServices(nil)
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard p == peripheral else { return }
        reset(); problem = error?.localizedDescription ?? "Connessione non riuscita."
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p == peripheral else { return }
        note("Scollegato: \(error?.localizedDescription ?? "nessun errore")")
        if session != nil { endUpload(.failed("L'orologio si è scollegato durante l'invio.")) }
        reset(); problem = "L'orologio si è scollegato."
    }
}

extension WatchManager: CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        let services = p.services ?? []
        note("Servizi: " + services.map(\.uuid.uuidString).joined(separator: ", "))
        guard services.contains(where: { $0.uuid == commandService }), services.contains(where: { $0.uuid == dataService }) else {
            disconnect()
            problem = "Questo dispositivo non usa il protocollo GloryFit previsto (servizi 55FF e 56FF)."
            return
        }
        for s in services where s.uuid == commandService || s.uuid == dataService { p.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for ch in s.characteristics ?? [] {
            note("\(s.uuid.uuidString)/\(ch.uuid.uuidString) proprietà \(ch.properties.rawValue)")
            switch ch.uuid {
            case CBUUID(string: WatchProtocol.commandWrite): command = ch
            case CBUUID(string: WatchProtocol.dataWrite): data = ch
            case CBUUID(string: WatchProtocol.commandNotify), CBUUID(string: WatchProtocol.dataNotify): p.setNotifyValue(true, for: ch)
            default: break
            }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?) {
        if let error { note("Notifiche \(ch.uuid.uuidString): \(error.localizedDescription)") }
        let all = (p.services ?? []).flatMap { $0.characteristics ?? [] }
        let wanted = [CBUUID(string: WatchProtocol.commandNotify), CBUUID(string: WatchProtocol.dataNotify)]
        guard phase == .connecting, command != nil, data != nil,
              wanted.allSatisfy({ id in all.contains { $0.uuid == id && $0.isNotifying } }) else { return }
        arm(8, "L'orologio è collegato ma non comunica la configurazione dei quadranti. Copia il registro tecnico e segnalalo.")
        write(WatchProtocol.readVersion)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.phase == .connecting else { return }
            self.write(WatchProtocol.readDialConfig)
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let value = ch.value, !value.isEmpty else { return }
        let b = [UInt8](value)
        // Nel registro solo i messaggi utili qui: niente dati di salute.
        if b[0] == 0x26 || b[0] == 0xA1 { note("← \(hex(b))") }
        if b[0] == 0xA1, b.count > 4 { firmware = String(decoding: b.dropFirst().prefix { $0 >= 32 && $0 < 127 }, as: UTF8.self) }
        if session == nil, let c = DialConfig(packet: b) {
            disarm()
            config = c; phase = .ready
            UserDefaults.standard.set([c.width, c.height], forKey: Self.sizeKey)
        }
        if var s = session {
            let actions = s.receive(b)
            session = s
            if !actions.isEmpty { upload = .sending(s.progress) }
            perform(actions)
        }
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor ch: CBCharacteristic, error: Error?) {
        if let error { note("Errore di scrittura: \(error.localizedDescription)") }
    }

    func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) { pump() }
}
