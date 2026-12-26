import Combine
import FaceKit
import UIKit

/// Ogni progetto è una cartella: project.json, thumb.png e, se servono, photo.png e base.bin.
final class ProjectStore: ObservableObject {
    @Published private(set) var projects: [FaceProject] = []
    @Published private(set) var thumbnails: [String: UIImage] = [:]

    private let root: URL

    init() {
        root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Quadranti", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        projects = folders.compactMap { f in
            (try? Data(contentsOf: f.appendingPathComponent("project.json"))).flatMap { try? JSONDecoder().decode(FaceProject.self, from: $0) }
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for p in projects { thumbnails[p.id] = UIImage(contentsOfFile: folder(p.id).appendingPathComponent("thumb.png").path) }
    }

    private func folder(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }

    func save(_ p: FaceProject) throws {
        let dir = folder(p.id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode(p).write(to: dir.appendingPathComponent("project.json"), options: .atomic)
        let thumb = builder(for: p).render().resized(width: 240, height: 240 * p.height / p.width).uiImage
        try? thumb.pngData()?.write(to: dir.appendingPathComponent("thumb.png"), options: .atomic)
        thumbnails[p.id] = thumb
        if let i = projects.firstIndex(where: { $0.id == p.id }) { projects[i] = p } else { projects.append(p) }
    }

    func delete(_ p: FaceProject) {
        try? FileManager.default.removeItem(at: folder(p.id))
        projects.removeAll { $0.id == p.id }
        thumbnails[p.id] = nil
    }

    func duplicate(_ p: FaceProject, name: String? = nil, width: Int? = nil, height: Int? = nil) throws -> FaceProject {
        var copy = p.scaled(toWidth: width ?? p.width, height: height ?? p.height)
        copy.id = UUID().uuidString
        copy.name = name ?? p.name + " copia"
        try FileManager.default.createDirectory(at: folder(copy.id), withIntermediateDirectories: true)
        for f in ["photo.png", "base.bin"] {
            let from = folder(p.id).appendingPathComponent(f)
            if FileManager.default.fileExists(atPath: from.path) {
                try FileManager.default.copyItem(at: from, to: folder(copy.id).appendingPathComponent(f))
            }
        }
        try save(copy)
        return copy
    }

    func create(_ template: Template, width: Int, height: Int) throws -> FaceProject {
        let p = template.project(id: UUID().uuidString, width: width, height: height, renderer: SystemGlyphRenderer())
        try save(p)
        return p
    }

    func importFace(from url: URL) throws -> FaceProject {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 16 << 20 else { throw FaceError.tooLarge(size: size, max: 16 << 20) }
        let data = try Data(contentsOf: url)
        let face = try WatchFace(data: [UInt8](data))
        let p = FaceProject(id: UUID().uuidString, name: url.deletingPathExtension().lastPathComponent, importing: face)
        try FileManager.default.createDirectory(at: folder(p.id), withIntermediateDirectories: true)
        try data.write(to: folder(p.id).appendingPathComponent("base.bin"))
        try save(p)
        return p
    }

    func setPhoto(_ image: UIImage, for p: FaceProject) throws {
        let px = PixelImage.filling(image, width: p.width, height: p.height)
        try FileManager.default.createDirectory(at: folder(p.id), withIntermediateDirectories: true)
        try px.uiImage.pngData()?.write(to: folder(p.id).appendingPathComponent("photo.png"), options: .atomic)
    }

    func builder(for p: FaceProject) -> FaceBuilder {
        let photo = UIImage(contentsOfFile: folder(p.id).appendingPathComponent("photo.png").path)
            .map { PixelImage.filling($0, width: p.width, height: p.height) }
        let base = (try? Data(contentsOf: folder(p.id).appendingPathComponent("base.bin"))).flatMap { try? WatchFace(data: [UInt8]($0)) }
        return FaceBuilder(project: p, renderer: SystemGlyphRenderer(), photo: photo, base: base)
    }
}

extension Error {
    var message: String { (self as? FaceError)?.description ?? localizedDescription }
}
