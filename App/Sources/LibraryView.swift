import FaceKit
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var store: ProjectStore
    @EnvironmentObject private var watch: WatchManager
    @State private var path: [String] = []
    @State private var importing = false
    @State private var error: String?
    @State private var toDelete: FaceProject?

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                if store.projects.isEmpty { empty }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 20)], spacing: 24) {
                    ForEach(store.projects) { p in
                        NavigationLink(value: p.id) { card(p) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button { attempt { _ = try store.duplicate(p) } } label: { Label("Duplica", systemImage: "plus.square.on.square") }
                                Button(role: .destructive) { toDelete = p } label: { Label("Elimina", systemImage: "trash") }
                            }
                    }
                }
                .padding(20)
            }
            .navigationTitle("Quadranti")
            .navigationDestination(for: String.self) { id in
                if let p = store.projects.first(where: { $0.id == id }) {
                    EditorView(model: EditorModel(project: p, store: store))
                }
            }
            .toolbar { newMenu }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
                attempt { path = [try store.importFace(from: result.get()).id] }
            }
            .alert("Qualcosa non ha funzionato", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
            .confirmationDialog("Eliminare «\(toDelete?.name ?? "")»?",
                                isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Elimina", role: .destructive) { if let p = toDelete { store.delete(p) }; toDelete = nil }
            }
        }
    }

    private var newMenu: some View {
        Menu {
            Section("Nuovo quadrante") {
                ForEach(Template.allCases, id: \.self) { t in
                    Button(t.title) { create(t) }
                }
            }
            Button { importing = true } label: { Label("Importa file .bin", systemImage: "square.and.arrow.down") }
        } label: { Image(systemName: "plus.circle.fill").font(.title2) }
        .accessibilityLabel("Nuovo quadrante")
    }

    private var empty: some View {
        VStack(spacing: 16) {
            Image(systemName: "clock.badge.plus").font(.system(size: 52)).foregroundStyle(.orange)
            Text("Crea il tuo primo quadrante").font(.title3.bold())
            Text("Parti da un modello, poi cambia sfondo, colori e posizione degli elementi.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            ForEach(Template.allCases, id: \.self) { t in
                Button(t.title) { create(t) }.buttonStyle(.bordered)
            }
        }
        .padding(32)
    }

    private func card(_ p: FaceProject) -> some View {
        VStack(spacing: 10) {
            Group {
                if let t = store.thumbnails[p.id] { Image(uiImage: t).resizable() } else { Color.gray.opacity(0.2) }
            }
            .aspectRatio(CGFloat(p.width) / CGFloat(p.height), contentMode: .fit)
            .clipShape(ScreenShape(round: p.isRound))
            .overlay(ScreenShape(round: p.isRound).stroke(.white.opacity(0.15), lineWidth: 2))
            Text(p.name).font(.subheadline.weight(.medium)).lineLimit(1)
        }
    }

    private func create(_ t: Template) {
        let size = watch.screenSize
        attempt { path = [try store.create(t, width: size.width, height: size.height).id] }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error.message }
    }
}

struct ScreenShape: Shape {
    var round: Bool
    func path(in r: CGRect) -> Path {
        round ? Path(ellipseIn: r) : Path(roundedRect: r, cornerRadius: min(r.width, r.height) * 0.16)
    }
}
