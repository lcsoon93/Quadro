import Combine
import FaceKit
import PhotosUI
import SwiftUI

final class EditorModel: ObservableObject {
    @Published var project: FaceProject { didSet { projectChanged(from: oldValue) } }
    @Published var selection: String?
    @Published private(set) var background = UIImage()

    let store: ProjectStore
    private var builder: FaceBuilder
    private var cache: [Layer: (image: UIImage, anchor: CGPoint)] = [:]

    init(project: FaceProject, store: ProjectStore) {
        self.project = project; self.store = store
        builder = store.builder(for: project)
        background = builder.background().uiImage
    }

    private func projectChanged(from old: FaceProject) {
        builder.project = project
        if old.weekdayLabels != project.weekdayLabels { cache.removeAll() }
        if old.background != project.background { background = builder.background().uiImage }
    }

    func sprite(_ l: Layer) -> (image: UIImage, anchor: CGPoint) {
        if let hit = cache[l.appearance] { return hit }
        let p = builder.preview(of: l)
        let made: (image: UIImage, anchor: CGPoint) = (image: p.image.uiImage, anchor: CGPoint(x: p.anchorX, y: p.anchorY))
        if cache.count > 80 { cache.removeAll() }
        cache[l.appearance] = made
        return made
    }

    /// Collegamento per id e non per indice: resta valido anche mentre l'elemento viene rimosso.
    var selectedLayer: Binding<Layer>? {
        guard let current = project.layers.first(where: { $0.id == selection }) else { return nil }
        return Binding(get: { [weak self] in
            self?.project.layers.first { $0.id == current.id } ?? current
        }, set: { [weak self] new in
            guard let self, let i = self.project.layers.firstIndex(where: { $0.id == current.id }) else { return }
            self.project.layers[i] = new
        })
    }

    func move(_ id: String, to p: CGPoint) {
        guard let i = project.layers.firstIndex(where: { $0.id == id }) else { return }
        let l = project.layers[i], s = sprite(l)
        let w = Int(s.image.size.width), h = Int(s.image.size.height)
        if s.anchor == .zero {
            var x = Int(p.x), y = Int(p.y)
            // Aggancio al centro dello schermo.
            if abs(x + w / 2 - project.width / 2) < 5 { x = (project.width - w) / 2 }
            if abs(y + h / 2 - project.height / 2) < 5 { y = (project.height - h) / 2 }
            project.layers[i].x = max(0, min(max(0, project.width - w), x))
            project.layers[i].y = max(0, min(max(0, project.height - h), y))
        } else {
            project.layers[i].x = max(0, min(project.width - 1, Int(p.x)))
            project.layers[i].y = max(0, min(project.height - 1, Int(p.y)))
        }
    }

    func centerHorizontally(_ id: String) {
        guard let i = project.layers.firstIndex(where: { $0.id == id }) else { return }
        let s = sprite(project.layers[i])
        project.layers[i].x = s.anchor == .zero ? max(0, (project.width - Int(s.image.size.width)) / 2) : project.width / 2
    }

    func add(_ kind: LayerKind) {
        let hands = kind == .hands
        let l = Layer(id: UUID().uuidString, kind: kind, x: project.width / 2, y: project.height / 2,
                      size: hands ? min(project.width, project.height) * 2 / 5 : kind == .time ? project.width / 5 : project.width / 10,
                      accent: hands ? RGB(255, 107, 74) : .white, text: kind == .text ? "Testo" : "")
        project.layers.append(l)
        if !hands { centerHorizontally(l.id) }
        selection = l.id
    }

    func remove(_ id: String) {
        project.layers.removeAll { $0.id == id }
        if selection == id { selection = nil }
    }

    func setPhoto(_ image: UIImage) throws {
        try store.setPhoto(image, for: project)
        builder = store.builder(for: project)
        project.background = .photo
        background = builder.background().uiImage
    }

    var hasImportedBackground: Bool { builder.base?.block(BlockType.background) != nil }
    var hasPhoto: Bool { builder.photo != nil }

    func save() throws { try store.save(project) }
    func currentBuilder() -> FaceBuilder { builder }
}

struct EditorView: View {
    @StateObject private var model: EditorModel
    @EnvironmentObject private var watch: WatchManager
    @State private var dragStart: CGPoint?
    @State private var photoItem: PhotosPickerItem?
    @State private var error: String?
    @State private var sending = false
    @State private var exported: ExportedFile?

    init(model: @autoclosure @escaping () -> EditorModel) { _model = StateObject(wrappedValue: model()) }

    var body: some View {
        VStack(spacing: 0) {
            canvas.padding(.horizontal, 28).padding(.vertical, 12)
            Form {
                if let layer = model.selectedLayer {
                    LayerInspector(layer: layer, model: model)
                } else {
                    projectSections
                }
            }
        }
        .navigationTitle(model.project.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button { export() } label: { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Esporta file .bin")
                Button { sending = true } label: { Label("Invia", systemImage: "applewatch.radiowaves.left.and.right") }
            }
        }
        .sheet(isPresented: $sending) { SendView(project: model.project, builder: model.currentBuilder()) }
        .sheet(item: $exported) { ShareSheet(url: $0.url) }
        .alert("Qualcosa non ha funzionato", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
        .onChange(of: photoItem) { item in loadPhoto(item) }
        .onDisappear { attempt { try model.save() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            attempt { try model.save() }
        }
    }

    // MARK: Tela

    private var canvas: some View {
        GeometryReader { geo in
            let k = geo.size.width / CGFloat(model.project.width)
            ZStack(alignment: .topLeading) {
                Image(uiImage: model.background).resizable()
                    .frame(width: geo.size.width, height: CGFloat(model.project.height) * k)
                    .onTapGesture { model.selection = nil }
                ForEach(model.project.layers.filter(\.visible)) { l in sprite(l, k) }
            }
            .clipShape(ScreenShape(round: model.project.isRound))
            .overlay(ScreenShape(round: model.project.isRound).stroke(.white.opacity(0.2), lineWidth: 3))
        }
        .aspectRatio(CGFloat(model.project.width) / CGFloat(model.project.height), contentMode: .fit)
        .frame(maxHeight: 330)
    }

    private func sprite(_ l: Layer, _ k: CGFloat) -> some View {
        let s = model.sprite(l)
        let w = s.image.size.width * k, h = s.image.size.height * k
        return Image(uiImage: s.image).resizable()
            .frame(width: w, height: h)
            .overlay {
                if model.selection == l.id {
                    RoundedRectangle(cornerRadius: 4).stroke(.orange, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                }
            }
            .contentShape(HitArea(centerOnly: s.anchor != .zero))
            .offset(x: (CGFloat(l.x) - s.anchor.x) * k, y: (CGFloat(l.y) - s.anchor.y) * k)
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { g in
                        if dragStart == nil { dragStart = CGPoint(x: l.x, y: l.y); model.selection = l.id }
                        guard let start = dragStart else { return }
                        model.move(l.id, to: CGPoint(x: start.x + g.translation.width / k, y: start.y + g.translation.height / k))
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .onTapGesture { model.selection = l.id }
            .accessibilityLabel(l.kind.title)
    }

    // MARK: Impostazioni generali

    private enum BackgroundKind: String, CaseIterable { case solid = "Tinta", gradient = "Sfumatura", photo = "Foto", imported = "Originale" }

    private var backgroundKind: Binding<BackgroundKind> {
        Binding(get: {
            switch model.project.background {
            case .solid: return .solid
            case .gradient: return .gradient
            case .photo: return .photo
            case .imported: return .imported
            }
        }, set: { kind in
            switch kind {
            case .solid: model.project.background = .solid(.black)
            case .gradient: model.project.background = .gradient(RGB(10, 24, 44), RGB(8, 60, 74))
            case .photo: model.project.background = .photo
            case .imported: model.project.background = .imported
            }
        })
    }

    @ViewBuilder private var projectSections: some View {
        Section("Sfondo") {
            Picker("Tipo", selection: backgroundKind) {
                ForEach(BackgroundKind.allCases.filter { $0 != .imported || model.hasImportedBackground }, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            switch model.project.background {
            case .solid(let c):
                ColorPicker("Colore", selection: rgb(c) { .solid($0) }, supportsOpacity: false)
            case .gradient(let a, let b):
                ColorPicker("In alto", selection: rgb(a) { .gradient($0, b) }, supportsOpacity: false)
                ColorPicker("In basso", selection: rgb(b) { .gradient(a, $0) }, supportsOpacity: false)
            case .photo:
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(model.hasPhoto ? "Cambia foto" : "Scegli una foto", systemImage: "photo")
                }
            case .imported:
                EmptyView()
            }
        }
        Section {
            ForEach($model.project.layers) { $l in
                HStack {
                    Button { model.selection = l.id } label: {
                        Text(l.kind == .text ? "Testo: \(l.text)" : l.kind.title).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .foregroundStyle(.primary)
                    Button { l.visible.toggle() } label: { Image(systemName: l.visible ? "eye" : "eye.slash") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(l.visible ? "Nascondi" : "Mostra")
                }
            }
            .onDelete { model.project.layers.remove(atOffsets: $0) }
            Menu {
                ForEach(LayerKind.creatable.filter { model.project.canAdd($0) }, id: \.self) { k in
                    Button(k.isExperimental ? "\(k.title) (sperimentale)" : k.title) { model.add(k) }
                }
            } label: { Label("Aggiungi elemento", systemImage: "plus") }
        } header: { Text("Elementi") } footer: { Text("Trascina gli elementi sul quadrante per spostarli.") }
        Section("Quadrante") {
            TextField("Nome", text: $model.project.name)
            Picker("Giorni", selection: $model.project.weekdayLabels) {
                Text("Italiano").tag(FaceProject.italianDays)
                Text("Inglese").tag(FaceProject.englishDays)
            }
            LabeledContent("Schermo", value: "\(model.project.width) × \(model.project.height)")
        }
    }

    private func rgb(_ c: RGB, _ make: @escaping (RGB) -> BackgroundStyle) -> Binding<Color> {
        Binding(get: { c.color }, set: { model.project.background = make(RGB($0)) })
    }

    private func loadPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task { @MainActor in
            do {
                guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                    error = "Non riesco a leggere questa foto."; return
                }
                try model.setPhoto(image)
            } catch { self.error = error.message }
            photoItem = nil
        }
    }

    private func export() {
        attempt {
            let data = try model.currentBuilder().build(version: watch.config?.formatVersion ?? 2, maxSize: watch.config?.maxSize ?? 1 << 20)
            let name = model.project.name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent((name.isEmpty ? "Quadrante" : name) + ".bin")
            try Data(data).write(to: url, options: .atomic)
            exported = ExportedFile(url: url)
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error.message }
    }
}

/// Le lancette occupano un riquadro enorme: si afferrano solo dal centro, così non coprono il resto.
struct HitArea: Shape {
    var centerOnly: Bool
    func path(in r: CGRect) -> Path {
        Path(centerOnly ? r.insetBy(dx: r.width * 0.38, dy: r.height * 0.38) : r)
    }
}

struct ExportedFile: Identifiable { let url: URL; var id: URL { url } }

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct LayerInspector: View {
    @Binding var layer: Layer
    @ObservedObject var model: EditorModel

    private var isImported: Bool { if case .imported = layer.kind { return true } else { return false } }

    var body: some View {
        Section {
            if layer.kind == .text { TextField("Testo", text: $layer.text) }
            if isImported {
                Toggle("Ricolora", isOn: Binding(get: { layer.tint != nil }, set: { layer.tint = $0 ? RGB(255, 160, 60) : nil }))
                if let t = layer.tint {
                    ColorPicker("Colore", selection: Binding(get: { t.color }, set: { layer.tint = RGB($0) }), supportsOpacity: false)
                }
            } else {
                VStack(alignment: .leading) {
                    Text("Grandezza: \(layer.size) px").font(.subheadline)
                    Slider(value: Binding(get: { Double(layer.size) }, set: { layer.size = Int($0) }), in: sizeRange)
                }
                ColorPicker(layer.kind == .time ? "Colore ore" : "Colore", selection: $layer.color.asColor, supportsOpacity: false)
                if layer.kind == .time || layer.kind == .hands {
                    ColorPicker(layer.kind == .time ? "Colore minuti" : "Lancetta secondi", selection: $layer.accent.asColor, supportsOpacity: false)
                }
                if layer.kind != .hands {
                    Picker("Carattere", selection: $layer.font) {
                        Text("Standard").tag(FontStyle.standard)
                        Text("Arrotondato").tag(FontStyle.rounded)
                        Text("Stretto").tag(FontStyle.condensed)
                        Text("Monospazio").tag(FontStyle.monospaced)
                        Text("Con grazie").tag(FontStyle.serif)
                    }
                    Picker("Spessore", selection: $layer.weight) {
                        Text("Sottile").tag(FontWeight.light)
                        Text("Normale").tag(FontWeight.regular)
                        Text("Grassetto").tag(FontWeight.bold)
                        Text("Nero").tag(FontWeight.black)
                    }
                }
                if layer.kind == .time { Toggle("Minuti sotto le ore", isOn: $layer.stacked) }
                if layer.kind == .date { Toggle("Prima il mese", isOn: $layer.monthFirst) }
            }
        } header: {
            HStack {
                Text(layer.kind.title)
                Spacer()
                Button("Fine") { model.selection = nil }.font(.subheadline.bold())
            }
        } footer: {
            if layer.kind.isExperimental {
                Text("Elemento sperimentale: il formato lo prevede, ma non è ancora provato sul tuo orologio.")
            }
        }
        Section("Posizione") {
            Stepper("Orizzontale: \(layer.x)", value: $layer.x, in: 0...(model.project.width - 1))
            Stepper("Verticale: \(layer.y)", value: $layer.y, in: 0...(model.project.height - 1))
            Button("Centra in orizzontale") { model.centerHorizontally(layer.id) }
        }
        Section {
            Button("Rimuovi elemento", role: .destructive) { model.remove(layer.id) }
        }
    }

    private var sizeRange: ClosedRange<Double> {
        let side = Double(min(model.project.width, model.project.height))
        switch layer.kind {
        case .hands: return 40...max(41, min(200, side / 2))
        case .time: return 24...(side * 0.4)
        default: return 16...(side * 0.25)
        }
    }
}
