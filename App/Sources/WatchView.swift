import FaceKit
import SwiftUI
import UniformTypeIdentifiers

struct WatchView: View {
    @EnvironmentObject private var watch: WatchManager
    @EnvironmentObject private var store: ProjectStore
    @State private var importing = false
    @State private var importResult: String?

    var body: some View {
        NavigationStack {
            Form {
                WatchConnection()
                if let c = watch.config {
                    Section {
                        LabeledContent("Quadrante", value: currentFace(c))
                        Button { importing = true } label: { Label("Importa il file originale", systemImage: "square.and.arrow.down") }
                        if let importResult { Text(importResult).font(.subheadline) }
                    } header: { Text("Quadrante attuale") } footer: {
                        Text("L'orologio comunica solo il numero del quadrante, non il suo contenuto. Per modificare l'originale serve il suo file .bin.")
                    }
                    Section("Quadranti supportati") {
                        LabeledContent("Schermo", value: "\(c.width) × \(c.height)")
                        LabeledContent("Peso massimo", value: "\(c.maxSize / 1024) KB")
                        LabeledContent("Formato", value: "\(c.formatVersion)")
                    }
                }
                if !watch.log.isEmpty {
                    Section {
                        DisclosureGroup("Registro tecnico") {
                            Text(watch.log.joined(separator: "\n")).font(.caption2.monospaced()).textSelection(.enabled)
                        }
                        Button("Copia registro") { UIPasteboard.general.string = watch.log.joined(separator: "\n") }
                    } footer: { Text("Contiene solo messaggi sui quadranti, nessun dato di salute.") }
                }
            }
            .navigationTitle("Orologio")
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
                do {
                    let p = try store.importFace(from: result.get())
                    importResult = "«\(p.name)» importato: lo trovi nella scheda Quadranti."
                } catch { importResult = error.message }
            }
        }
    }

    private func currentFace(_ c: DialConfig) -> String {
        switch c.currentFace {
        case .catalog(let n): return "Catalogo n. \(n)"
        case .custom: return "Personalizzato"
        case .unknown: return "Non indicato"
        }
    }
}

/// Sezione riutilizzata sia nella scheda Orologio sia nella schermata di invio.
struct WatchConnection: View {
    @EnvironmentObject private var watch: WatchManager

    var body: some View {
        Section {
            switch watch.phase {
            case .ready:
                LabeledContent("Collegato", value: watch.name ?? "Orologio")
                if let f = watch.firmware { LabeledContent("Firmware", value: f) }
                Button("Scollega", role: .destructive) { watch.disconnect() }.disabled(watch.isUploading)
            case .connecting:
                HStack { ProgressView(); Text("Collegamento a \(watch.name ?? "orologio")…").padding(.leading, 8) }
            case .scanning:
                HStack { ProgressView(); Text("Ricerca in corso…").padding(.leading, 8) }
                results
            case .off, .idle:
                Button { watch.scan() } label: { Label("Cerca l'orologio", systemImage: "magnifyingglass") }
                results
            }
        } header: { Text("Connessione") } footer: {
            if let p = watch.problem {
                Text(p).foregroundStyle(.orange)
            } else if watch.phase != .ready {
                Text("Prima chiudi del tutto GloryFit: due app che parlano insieme all'orologio si disturbano.")
            }
        }
    }

    private var results: some View {
        ForEach(watch.found.sorted { ($0.connected ? 0 : 1, -$0.rssi) < ($1.connected ? 0 : 1, -$1.rssi) }) { f in
            Button { watch.connect(f) } label: {
                HStack {
                    Text(f.name).foregroundStyle(.primary)
                    Spacer()
                    Text(f.connected ? "già collegato" : "\(f.rssi) dBm").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct SendView: View {
    let project: FaceProject
    let builder: FaceBuilder

    @EnvironmentObject private var watch: WatchManager
    @EnvironmentObject private var store: ProjectStore
    @Environment(\.dismiss) private var dismiss
    @State private var preparing = false
    @State private var error: String?
    @State private var adapted = false

    var body: some View {
        NavigationStack {
            Form {
                WatchConnection()
                if let c = watch.config { sendSection(c) }
                if let error { Section { Text(error).foregroundStyle(.orange) } }
            }
            .navigationTitle("Invia all'orologio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() }.disabled(watch.isUploading) }
            }
            .interactiveDismissDisabled(watch.isUploading)
            .onAppear { watch.clearUpload() }
        }
    }

    @ViewBuilder private func sendSection(_ c: DialConfig) -> some View {
        if !c.isFormatSupported {
            Section { Text("Il tuo orologio usa il formato \(c.formatVersion), che l'app non conosce ancora. Per sicurezza l'invio è bloccato: copia il registro tecnico e segnalalo.") }
        } else if c.width != project.width || c.height != project.height {
            Section {
                Text("Questo quadrante è \(project.width) × \(project.height), ma l'orologio è \(c.width) × \(c.height).")
                Button(adapted ? "Copia creata nella scheda Quadranti" : "Crea una copia adattata") {
                    do {
                        _ = try store.duplicate(project, name: "\(project.name) \(c.width)×\(c.height)", width: c.width, height: c.height)
                        adapted = true
                    } catch { self.error = error.message }
                }
                .disabled(adapted)
            }
        } else {
            Section {
                switch watch.upload {
                case .sending(let p):
                    ProgressView(value: p) { Text("Invio: \(Int(p * 100))%") }
                    Button("Annulla", role: .destructive) { watch.cancelUpload() }
                case .done:
                    Label("Quadrante inviato", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    sendButton("Invia di nuovo", c)
                case .failed(let m):
                    Text(m).foregroundStyle(.orange)
                    sendButton("Riprova", c)
                case .none:
                    sendButton("Invia «\(project.name)»", c)
                }
            } footer: {
                Text("Tieni l'orologio vicino e l'app aperta. Può sostituire il quadrante scaricato o personalizzato presente ora sull'orologio.")
            }
        }
    }

    private func sendButton(_ title: String, _ c: DialConfig) -> some View {
        Button {
            preparing = true; error = nil
            let b = builder
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result { try b.build(version: c.formatVersion, maxSize: c.maxSize) }
                DispatchQueue.main.async {
                    preparing = false
                    switch result {
                    case .success(let bytes): watch.send(bytes)
                    case .failure(let e): error = e.message
                    }
                }
            }
        } label: {
            if preparing { ProgressView() } else { Text(title).bold() }
        }
        .disabled(preparing)
    }
}
