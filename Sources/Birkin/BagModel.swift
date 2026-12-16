import AppKit
import Combine

@MainActor
final class BagModel: ObservableObject {
    @Published var leather: Leather {
        didSet {
            defaults.set(leather.id, forKey: keys.leather)
            if leather != oldValue { tint = Self.loadTint(leather.id, defaults, key: keys.tints) }
        }
    }
    /// Hue and intensity tweaks, remembered per colour.
    @Published var tint: Tint { didSet { scheduleTintSave() } }
    private var tintSave: DispatchWorkItem?

    /// Saved once the sliders pause, not on every tick of a drag.
    private func scheduleTintSave() {
        tintSave?.cancel()
        let id = leather.id, value = tint, defaults = defaults, key = keys.tints
        let work = DispatchWorkItem {
            var all = defaults.dictionary(forKey: key) as? [String: [Double]] ?? [:]
            all[id] = value == .none ? nil : [value.hue, value.intensity]
            defaults.set(all, forKey: key)
        }
        tintSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }
    /// The colour actually painted on the bag.
    var bagColor: NSColor { tint.apply(to: leather.color) }

    private static func loadTint(_ id: String, _ defaults: UserDefaults, key: String) -> Tint {
        guard let v = (defaults.dictionary(forKey: key) as? [String: [Double]])?[id], v.count == 2 else { return .none }
        return Tint(hue: v[0], intensity: v[1])
    }
    @Published var charm: Charm { didSet { defaults.set(charm.rawValue, forKey: keys.charm) } }
    @Published var style: BagStyle { didSet { defaults.set(style.rawValue, forKey: keys.style) } }
    @Published var texture: LeatherTexture { didSet { defaults.set(texture.rawValue, forKey: keys.texture) } }
    @Published var hardware: Hardware { didSet { defaults.set(hardware.rawValue, forKey: keys.hardware) } }
    @Published var stitching: Stitching { didSet { defaults.set(stitching.rawValue, forKey: keys.stitching) } }
    @Published var scale: Double { didSet { defaults.set(scale, forKey: keys.scale) } }
    @Published var launchAtLogin: Bool = LoginItem.isEnabled {
        didSet { if launchAtLogin != LoginItem.isEnabled { launchAtLogin = LoginItem.set(launchAtLogin) } }
    }
    @Published var idleFloat: Bool { didSet { defaults.set(idleFloat, forKey: keys.idleFloat) } }
    @Published var alwaysOnTop: Bool { didSet { defaults.set(alwaysOnTop, forKey: keys.onTop) } }
    /// Arrives in its dust bag on first launch.
    @Published var inDustBag: Bool { didSet { defaults.set(inDustBag, forKey: keys.dustBag) } }
    /// True when the menu bar is too full and macOS hid our icon behind the notch.
    @Published var menuBarIconHidden = false
    @Published private(set) var items: [BagItem] = []

    /// nil for the first bag; duplicates get their own id, settings and folder.
    let id: String?
    var isPrimary: Bool { id == nil }
    @Published private(set) var store: BagStore
    let updater = Updater.shared
    var onBringHere: (() -> Void)?
    var onDuplicate: (() -> Void)?
    var onPutAway: (() -> Void)?

    private let defaults = UserDefaults.standard
    private let keys: BagKeys

    /// The first bag keeps the original, unprefixed keys.
    struct BagKeys {
        let prefix: String
        var leather: String { prefix + "leather" }
        var tints: String { prefix + "tints" }
        var style: String { prefix + "style" }
        var charm: String { prefix + "charm" }
        var texture: String { prefix + "texture" }
        var hardware: String { prefix + "hardware" }
        var stitching: String { prefix + "stitching" }
        var scale: String { prefix + "scale" }
        var idleFloat: String { prefix + "idleFloat" }
        var onTop: String { prefix + "alwaysOnTop" }
        var dustBag: String { prefix + "inDustBag" }
        var origin: String { prefix + "bagOrigin" }
        var centre: String { prefix + "bagCentre" }
        var folder: String { prefix + "folder" }
    }
    var centreKey: String { keys.centre }
    var originKey: String { keys.origin }

    /// A duplicate starts out looking like `source`, empty and out of its dust bag.
    convenience init(duplicating source: BagModel, id: String) {
        self.init(id: id)
        leather = source.leather
        tint = source.tint
        charm = source.charm
        style = source.style
        texture = source.texture
        hardware = source.hardware
        stitching = source.stitching
        scale = source.scale
        idleFloat = source.idleFloat
        alwaysOnTop = source.alwaysOnTop
        inDustBag = false
    }

    /// Forgets a duplicate's settings once it's put away.
    func forgetSettings() {
        guard !isPrimary else { return }
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(keys.prefix) {
            defaults.removeObject(forKey: key)
        }
    }

    init(id: String? = nil) {
        self.id = id
        keys = BagKeys(prefix: id.map { "bag.\($0)." } ?? "")
        store = BagStore(id: id, folder: Self.loadFolder(defaults, key: keys.folder))
        leather = Leather.with(id: defaults.string(forKey: keys.leather))
        tint = Self.loadTint(Leather.with(id: defaults.string(forKey: keys.leather)).id, defaults, key: keys.tints)
        #if DEBUG
        charm = Charm.with(id: defaults.string(forKey: keys.charm))
        #else
        charm = .none
        #endif
        style = BagStyle.with(id: defaults.string(forKey: keys.style))
        texture = LeatherTexture(rawValue: defaults.string(forKey: keys.texture) ?? "") ?? .togo
        hardware = Hardware(rawValue: defaults.string(forKey: keys.hardware) ?? "") ?? .gold
        stitching = Stitching(rawValue: defaults.string(forKey: keys.stitching) ?? "") ?? .toneOnTone
        scale = BagScale.clamp(defaults.object(forKey: keys.scale) as? Double ?? BagScale.default)
        idleFloat = defaults.object(forKey: keys.idleFloat) as? Bool ?? true
        alwaysOnTop = defaults.object(forKey: keys.onTop) as? Bool ?? false
        inDustBag = defaults.object(forKey: keys.dustBag) as? Bool ?? true
        items = store.items
        watchFolder()
    }

    deinit { folderWatch?.cancel() }

    // MARK: - Folder

    /// The folder this bag was pointed at, or nil while it uses its own hidden one.
    var customFolder: URL? { store.isCustom ? store.folder : nil }
    nonisolated(unsafe) private var folderWatch: DispatchSourceFileSystemObject?

    /// Saved as a bookmark so the bag follows its folder if it's renamed or moved.
    private static func loadFolder(_ defaults: UserDefaults, key: String) -> URL? {
        guard let data = defaults.data(forKey: key) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withoutUI, bookmarkDataIsStale: &stale),
              (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
              !url.path.contains("/.Trash/") else { return nil }
        if stale, let fresh = try? url.bookmarkData() { defaults.set(fresh, forKey: key) }
        return url
    }

    /// Only where the bag looks changes; nothing already in it is moved.
    func chooseFolder() {
        guard !isAdding else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Use Folder"
        panel.message = "Things dropped in the bag go into this folder and stay there."
        panel.directoryURL = customFolder
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let real = url.resolvingSymlinksInPath().path, support = BagStore.support.resolvingSymlinksInPath().path
        guard real != support, !real.hasPrefix(support + "/"), let bookmark = try? url.bookmarkData() else {
            NSSound.beep()
            return
        }
        defaults.set(bookmark, forKey: keys.folder)
        reopen(url)
    }

    /// Back to the bag's own hidden folder, where anything put in it earlier still is.
    func useOwnFolder() {
        guard !isAdding, customFolder != nil else { return }
        defaults.removeObject(forKey: keys.folder)
        reopen(nil)
    }

    private func reopen(_ folder: URL?) {
        store = BagStore(id: id, folder: folder)
        items = store.items
        watchFolder()
    }

    /// A chosen folder can change in Finder too; keep the count in step with it.
    private func watchFolder() {
        folderWatch?.cancel()
        folderWatch = nil
        guard let folder = customFolder else { return }
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isAdding else { return }
                self.store.reconcile()
                self.items = self.store.items
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        folderWatch = source
    }

    var countLabel: String {
        switch items.count {
        case 0: "Empty"
        case 1: "1 thing inside"
        default: "\(items.count.formatted()) things inside"
        }
    }

    /// Each bag has one writer. A second drop queues behind the first
    /// without blocking the window or racing its destination filenames.
    @Published private(set) var isAdding = false
    private var pendingDrops = 0
    private var lastDrop: Task<Void, Never>?

    func add(_ urls: [URL], copy: Bool, completion: @escaping ([BagItem]) -> Void) {
        pendingDrops += 1
        isAdding = true
        lastDrop = Task { [previous = lastDrop] in
            await previous?.value
            let result = await store.add(urls, copy: copy)
            items = store.items
            pendingDrops -= 1
            if pendingDrops == 0 {
                lastDrop = nil
                isAdding = false
            }
            completion(result.added)
            if !result.errors.isEmpty { present(result.errors, verb: "put in the bag") }
        }
    }

    func finishDrops() async {
        while let task = lastDrop { await task.value }
    }

    func takeOut(_ item: BagItem) {
        guard !isAdding else { return }
        do { try store.takeOut(item) } catch { present([error], verb: "take out") }
        items = store.items
    }

    func takeOutAll() {
        guard !isAdding else { return }
        let errors = store.takeOutAll()
        items = store.items
        if !errors.isEmpty { present(errors, verb: "take out") }
    }

    func openBag() {
        NSWorkspace.shared.open(store.folder)
    }

    func reveal(_ item: BagItem) {
        NSWorkspace.shared.activateFileViewerSelecting([store.url(for: item)])
    }

    private func present(_ errors: [Error], verb: String) {
        let alert = NSAlert()
        alert.messageText = errors.count == 1
            ? "Couldn’t \(verb) one item"
            : "Couldn’t \(verb) \(errors.count) items"
        alert.informativeText = errors.prefix(3).map(\.localizedDescription).joined(separator: "\n")
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
