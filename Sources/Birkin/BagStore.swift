import AppKit

struct BagItem: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var storedName: String
    var originalPath: String
    var addedAt: Date
}

/// Keeps the files that were thrown into the bag. They are moved into
/// ~/Library/Application Support/Birkin/Bag and can be put back where they came from.
/// Duplicate bags keep theirs in Birkin/Bags/<id>.
@MainActor
final class BagStore {
    let folder: URL
    /// A folder the user chose is the bag itself: its files stay in it and are never taken out.
    let isCustom: Bool
    private let manifestURL: URL
    /// Holds every bag; nothing inside it can be dropped into a bag.
    private let support = BagStore.support
    private let home: URL?
    private(set) var items: [BagItem] = []
    private let fm = FileManager.default

    static var support: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Birkin", isDirectory: true)
    }

    init(id: String? = nil, folder custom: URL? = nil) {
        let own: URL
        if let id, let uuid = UUID(uuidString: id) {
            let home = support.appendingPathComponent("Bags", isDirectory: true)
                .appendingPathComponent(uuid.uuidString, isDirectory: true)
            self.home = home
            own = home.appendingPathComponent("Bag", isDirectory: true)
            manifestURL = home.appendingPathComponent("manifest.json")
        } else {
            home = nil
            own = support.appendingPathComponent("Bag", isDirectory: true)
            manifestURL = support.appendingPathComponent("manifest.json")
        }
        folder = custom ?? own
        isCustom = custom != nil
        if !isCustom {
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            load()
        }
        reconcile()
    }

    /// Deletes a duplicate's own empty folder once it's put away, never a chosen one.
    func removeIfEmpty() {
        guard let home, isCustom || items.isEmpty,
              ((try? fm.contentsOfDirectory(atPath: home.appendingPathComponent("Bag").path)) ?? [])
                .allSatisfy({ $0.hasPrefix(".") })
        else { return }
        try? fm.removeItem(at: home)
        let bags = home.deletingLastPathComponent()
        if ((try? fm.contentsOfDirectory(atPath: bags.path)) ?? []).allSatisfy({ $0.hasPrefix(".") }) {
            try? fm.removeItem(at: bags)
        }
    }

    func url(for item: BagItem) -> URL {
        folder.appendingPathComponent(item.storedName)
    }

    /// The model serializes drops and keeps take-out disabled until the
    /// manifest is committed. Only immutable inputs go to the worker.
    func add(_ urls: [URL], copy: Bool) async -> (added: [BagItem], errors: [Error]) {
        let result = await Task.detached(priority: .userInitiated) { [folder, support, manifestURL, items, isCustom] in
            let result = Self.transfer(urls, copy: copy, folder: folder, support: support)
            if !isCustom, !result.added.isEmpty { Self.save(items + result.added, to: manifestURL) }
            return result
        }.value
        if isCustom { reconcile() } else { items.append(contentsOf: result.added) }
        return result
    }

    private nonisolated static func transfer(_ urls: [URL], copy: Bool, folder: URL, support: URL)
        -> (added: [BagItem], errors: [Error]) {
        let fm = FileManager.default
        var added: [BagItem] = []
        var errors: [Error] = []
        let bagPath = support.resolvingSymlinksInPath().path
        let folderPath = folder.resolvingSymlinksInPath().path

        for url in urls {
            let source = url.standardizedFileURL
            // Ignore things already in a bag, the bags themselves, or a folder holding them.
            let real = source.resolvingSymlinksInPath().path
            if real == bagPath || real.hasPrefix(bagPath + "/") || bagPath.hasPrefix(real + "/") { continue }
            if real == folderPath || folderPath.hasPrefix(real + "/")
                || (real as NSString).deletingLastPathComponent == folderPath { continue }
            let dest = uniqueURL(in: folder, name: source.lastPathComponent)
            do {
                if copy {
                    try fm.copyItem(at: source, to: dest)
                } else {
                    try fm.moveItem(at: source, to: dest)
                }
                let item = BagItem(
                    id: UUID(),
                    name: source.lastPathComponent,
                    storedName: dest.lastPathComponent,
                    originalPath: source.path,
                    addedAt: Date()
                )
                added.append(item)
            } catch {
                errors.append(error)
            }
        }
        return (added, errors)
    }

    /// Puts one item back where it came from.
    func takeOut(_ item: BagItem) throws {
        guard !isCustom else { return }
        let stored = url(for: item)
        let original = URL(fileURLWithPath: item.originalPath)
        var parent = original.deletingLastPathComponent()
        var isDir: ObjCBool = false
        if !fm.fileExists(atPath: parent.path, isDirectory: &isDir) || !isDir.boolValue {
            parent = fm.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        }
        let dest = Self.uniqueURL(in: parent, name: original.lastPathComponent)
        if fm.fileExists(atPath: stored.path) {
            try fm.moveItem(at: stored, to: dest)
        }
        items.removeAll { $0.id == item.id }
        save()
    }

    func takeOutAll() -> [Error] {
        var errors: [Error] = []
        for item in items {
            do { try takeOut(item) } catch { errors.append(error) }
        }
        return errors
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: manifestURL),
              let decoded = try? JSONDecoder().decode([BagItem].self, from: data) else { return }
        // Only plain names inside the bag folder and absolute original paths.
        items = decoded.filter { item in
            !item.storedName.isEmpty && !item.storedName.contains("/")
                && item.storedName != "." && item.storedName != ".."
                && item.originalPath.hasPrefix("/")
        }
    }

    private func save() { Self.save(items, to: manifestURL) }

    private nonisolated static func save(_ items: [BagItem], to manifestURL: URL) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: manifestURL, options: .atomic)
    }

    /// Drops manifest entries whose files are gone, and adopts files
    /// that were put into the bag folder by hand.
    func reconcile() {
        // A chosen folder keeps no manifest, and nothing in it came from the Desktop.
        if isCustom {
            items = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.map {
                BagItem(id: UUID(), name: $0, storedName: $0, originalPath: folder.appendingPathComponent($0).path,
                        addedAt: Date())
            }
            return
        }
        items.removeAll { !fm.fileExists(atPath: url(for: $0).path) }
        let known = Set(items.map(\.storedName))
        let contents = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in contents where !name.hasPrefix(".") && !known.contains(name) {
            items.append(BagItem(
                id: UUID(),
                name: name,
                storedName: name,
                originalPath: fm.urls(for: .desktopDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent(name).path,
                addedAt: Date()
            ))
        }
        save()
    }

    private nonisolated static func uniqueURL(in dir: URL, name: String) -> URL {
        let fm = FileManager.default
        var candidate = dir.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var n = 2
        while fm.fileExists(atPath: candidate.path) {
            let next = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            candidate = dir.appendingPathComponent(next)
            n += 1
        }
        return candidate
    }
}
