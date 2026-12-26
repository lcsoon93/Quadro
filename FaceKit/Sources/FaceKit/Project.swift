public enum LayerKind: Codable, Hashable, Sendable {
    case time, seconds, weekday, date, steps, heartRate, battery, calories, hands
    /// Testo fisso, disegnato direttamente nello sfondo.
    case text
    /// Elemento proveniente da un file `.bin` importato.
    case imported(Int)

    public static let creatable: [LayerKind] = [.time, .seconds, .weekday, .date, .hands, .steps, .heartRate, .battery, .calories, .text]

    public var title: String {
        switch self {
        case .time: return "Ora"
        case .seconds: return "Secondi"
        case .weekday: return "Giorno della settimana"
        case .date: return "Data"
        case .steps: return "Passi"
        case .heartRate: return "Battito"
        case .battery: return "Batteria"
        case .calories: return "Calorie"
        case .hands: return "Lancette"
        case .text: return "Testo"
        case .imported(let t): return BlockType.name(t)
        }
    }

    /// Tipi di blocco generati: due livelli non possono usare lo stesso tipo.
    var blockTypes: Set<Int> {
        switch self {
        case .time: return [7, 57, 58, 59, 60]
        case .seconds: return [61, 62]
        case .weekday: return [15]
        case .date: return [14, 63, 64, 65, 66]
        case .steps: return [25]
        case .heartRate: return [19]
        case .battery: return [33]
        case .calories: return [30]
        case .hands: return [1, 2, 3]
        case .text: return []
        case .imported(let t): return [t]
        }
    }

    /// Blocchi il cui comportamento non risulta ancora provato su un orologio di questa famiglia.
    public var isExperimental: Bool {
        switch self {
        case .time, .weekday, .date, .text, .imported: return false
        default: return true
        }
    }
}

public enum FontStyle: String, Codable, CaseIterable, Sendable { case standard, rounded, monospaced, serif, condensed }
public enum FontWeight: String, Codable, CaseIterable, Sendable { case light, regular, bold, black }

public struct Layer: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var kind: LayerKind
    /// Angolo in alto a sinistra; per le lancette, il centro di rotazione.
    public var x: Int, y: Int
    /// Altezza del testo in pixel (per le lancette: lunghezza di quella dei minuti).
    public var size: Int
    public var color: RGB
    /// Minuti (ora digitale) o lancetta dei secondi.
    public var accent: RGB
    public var font: FontStyle
    public var weight: FontWeight
    /// Ore sopra e minuti sotto.
    public var stacked: Bool
    /// Data come mese/giorno invece di giorno/mese.
    public var monthFirst: Bool
    public var visible: Bool
    /// Contenuto del testo fisso.
    public var text: String
    /// Ricolora un elemento importato.
    public var tint: RGB?

    public init(id: String, kind: LayerKind, x: Int, y: Int, size: Int = 40, color: RGB = .white, accent: RGB = .white,
                font: FontStyle = .rounded, weight: FontWeight = .bold, stacked: Bool = false,
                monthFirst: Bool = false, visible: Bool = true, text: String = "", tint: RGB? = nil) {
        self.id = id; self.kind = kind; self.x = x; self.y = y; self.size = size; self.color = color; self.accent = accent
        self.font = font; self.weight = weight; self.stacked = stacked; self.monthFirst = monthFirst
        self.visible = visible; self.text = text; self.tint = tint
    }

    /// Tutto ciò che influenza l'aspetto ma non la posizione: chiave per la cache delle anteprime.
    public var appearance: Layer { var l = self; l.x = 0; l.y = 0; l.visible = true; return l }
}

public enum BackgroundStyle: Codable, Hashable, Sendable {
    case solid(RGB)
    case gradient(RGB, RGB)
    /// Foto salvata accanto al progetto.
    case photo
    /// Sfondo del file importato.
    case imported
}

public struct FaceProject: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var width: Int, height: Int
    public var background: BackgroundStyle
    /// Ordine di disegno dell'anteprima, dal basso verso l'alto.
    public var layers: [Layer]
    public var weekdayLabels: [String]

    public static let italianDays = ["DOM", "LUN", "MAR", "MER", "GIO", "VEN", "SAB"]
    public static let englishDays = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]

    public init(id: String, name: String, width: Int, height: Int, background: BackgroundStyle, layers: [Layer],
                weekdayLabels: [String] = FaceProject.italianDays) {
        self.id = id; self.name = name; self.width = width; self.height = height
        self.background = background; self.layers = layers; self.weekdayLabels = weekdayLabels
    }

    public var isRound: Bool { width == height }

    public func canAdd(_ kind: LayerKind) -> Bool {
        let used = layers.reduce(into: Set<Int>()) { $0.formUnion($1.kind.blockTypes) }
        return used.isDisjoint(with: kind.blockTypes)
    }

    /// Progetto modificabile a partire da un file importato.
    public init(id: String, name: String, importing face: WatchFace) {
        let layers = face.blocks.filter { $0.type != BlockType.background && $0.type != BlockType.preview }
            .sorted { (BlockType.isHand($0.type) ? 1 : 0, $0.type) < (BlockType.isHand($1.type) ? 1 : 0, $1.type) }
            .map { Layer(id: "bin-\($0.type)", kind: .imported($0.type), x: $0.x, y: $0.y) }
        self.init(id: id, name: name, width: face.width, height: face.height,
                  background: face.block(BlockType.background) == nil ? .solid(.black) : .imported, layers: layers)
    }

    /// Adatta posizioni e grandezze a un altro schermo. Gli elementi importati cambiano solo posizione.
    public func scaled(toWidth w: Int, height h: Int) -> FaceProject {
        guard w != width || h != height else { return self }
        var p = self
        p.width = w; p.height = h
        for i in p.layers.indices {
            p.layers[i].x = p.layers[i].x * w / width
            p.layers[i].y = p.layers[i].y * h / height
            p.layers[i].size = max(12, p.layers[i].size * min(w * 1000 / width, h * 1000 / height) / 1000)
        }
        return p
    }
}

public enum Template: String, CaseIterable, Sendable {
    case digital, stacked, analog, sport

    public var title: String {
        switch self {
        case .digital: return "Digitale"
        case .stacked: return "Impilato"
        case .analog: return "Analogico"
        case .sport: return "Sport"
        }
    }

    /// Progettati su 466×466, poi adattati allo schermo e centrati in base ai font reali.
    public func project(id: String, width: Int, height: Int, renderer: GlyphRenderer) -> FaceProject {
        let coral = RGB(255, 107, 74), ice = RGB(150, 220, 255), lime = RGB(198, 255, 77), grey = RGB(170, 176, 186)
        let background: BackgroundStyle
        let layers: [Layer] // qui x è il centro orizzontale
        switch self {
        case .digital:
            background = .gradient(RGB(10, 24, 44), RGB(8, 60, 74))
            layers = [
                Layer(id: "time", kind: .time, x: 233, y: 168, size: 100, accent: ice),
                Layer(id: "day", kind: .weekday, x: 160, y: 286, size: 36, color: ice, weight: .regular),
                Layer(id: "date", kind: .date, x: 290, y: 286, size: 36, weight: .regular),
            ]
        case .stacked:
            background = .solid(.black)
            layers = [
                Layer(id: "time", kind: .time, x: 205, y: 103, size: 130, accent: coral, weight: .black, stacked: true),
                Layer(id: "day", kind: .weekday, x: 365, y: 216, size: 34, color: grey),
            ]
        case .analog:
            background = .gradient(RGB(34, 36, 42), RGB(12, 12, 16))
            layers = [
                Layer(id: "12", kind: .text, x: 233, y: 24, size: 44, color: grey, font: .standard, text: "12"),
                Layer(id: "3", kind: .text, x: 425, y: 211, size: 44, color: grey, font: .standard, text: "3"),
                Layer(id: "6", kind: .text, x: 233, y: 398, size: 44, color: grey, font: .standard, text: "6"),
                Layer(id: "9", kind: .text, x: 41, y: 211, size: 44, color: grey, font: .standard, text: "9"),
                Layer(id: "day", kind: .weekday, x: 233, y: 318, size: 30, color: coral, font: .standard),
                Layer(id: "hands", kind: .hands, x: 233, y: 233, size: 170, accent: coral),
            ]
        case .sport:
            background = .solid(RGB(14, 16, 20))
            layers = [
                Layer(id: "day", kind: .weekday, x: 233, y: 44, size: 30, color: grey),
                Layer(id: "time", kind: .time, x: 233, y: 88, size: 100, color: lime, font: .condensed, weight: .black),
                Layer(id: "steps", kind: .steps, x: 233, y: 210, size: 56, font: .condensed),
                Layer(id: "l1", kind: .text, x: 233, y: 266, size: 24, color: grey, text: "PASSI"),
                Layer(id: "heart", kind: .heartRate, x: 155, y: 312, size: 46, color: coral, font: .condensed),
                Layer(id: "l2", kind: .text, x: 155, y: 360, size: 24, color: grey, text: "BPM"),
                Layer(id: "battery", kind: .battery, x: 311, y: 312, size: 46, color: lime, font: .condensed),
                Layer(id: "l3", kind: .text, x: 311, y: 360, size: 24, color: grey, text: "BATT"),
            ]
        }
        var p = FaceProject(id: id, name: title, width: 466, height: 466, background: background, layers: layers)
            .scaled(toWidth: width, height: height)
        let builder = FaceBuilder(project: p, renderer: renderer)
        for i in p.layers.indices where p.layers[i].kind != .hands {
            let w = builder.size(of: p.layers[i]).width
            p.layers[i].x = max(0, min(width - w, p.layers[i].x - w / 2))
        }
        return p
    }
}
