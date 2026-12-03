import Foundation
import ArrayReaderCore

/// Imported projects, kept on the phone so they can be reopened without the original file.
/// Each project is its SystemDesign as JSON in Application Support/Projects, plus a small index.
@MainActor
final class ProjectStore: ObservableObject {
    struct Entry: Identifiable, Codable, Hashable {
        var id: UUID
        var name: String
        var vendor: String?
        var source: String?
        var importedAt: Date
        var arrayCount: Int
    }

    @Published private(set) var entries: [Entry] = []
    @Published var lastError: String?

    private let folder: URL
    private var indexURL: URL { folder.appendingPathComponent("index.json") }

    init(folder: URL? = nil) {
        let base = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Projects", isDirectory: true)
        self.folder = base
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        }
    }

    /// Saves a newly imported design and puts it at the top of the list.
    @discardableResult
    func add(_ design: SystemDesign) -> Entry {
        let entry = Entry(id: UUID(), name: design.name, vendor: design.vendor, source: design.source,
                          importedAt: Date(), arrayCount: design.arrays.count)
        do {
            try JSONEncoder().encode(design).write(to: fileURL(entry.id), options: .atomic)
            entries.insert(entry, at: 0)
            saveIndex()
        } catch {
            lastError = error.localizedDescription
        }
        return entry
    }

    func design(for entry: Entry) -> SystemDesign? {
        guard let data = try? Data(contentsOf: fileURL(entry.id)) else { return nil }
        return try? JSONDecoder().decode(SystemDesign.self, from: data)
    }

    /// Saves changes made on the phone (links and amp channels set by hand).
    func update(_ design: SystemDesign, for entry: Entry) {
        do { try JSONEncoder().encode(design).write(to: fileURL(entry.id), options: .atomic) }
        catch { lastError = error.localizedDescription }
    }

    func delete(at offsets: IndexSet) {
        for i in offsets { try? FileManager.default.removeItem(at: fileURL(entries[i].id)) }
        entries.remove(atOffsets: offsets)
        saveIndex()
    }

    private func fileURL(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    private func saveIndex() {
        do { try JSONEncoder().encode(entries).write(to: indexURL, options: .atomic) }
        catch { lastError = error.localizedDescription }
    }
}
