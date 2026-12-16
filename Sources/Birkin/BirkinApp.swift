import AppKit
import SwiftUI

@main
struct BirkinApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // Everything lives in the floating bag and the status item.
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = BagModel()
    /// Every bag on screen, the first one included.
    private var controllers: [ObjectIdentifier: (model: BagModel, controller: BagController)] = [:]
    private var statusItem: StatusItemController?
    private static let extraBagsKey = "extraBags"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if Exporter.runIfRequested() || Snapshot.runIfRequested(model: model) {
            NSApp.terminate(nil)
            return
        }
        open(model)
        let ids = UserDefaults.standard.stringArray(forKey: Self.extraBagsKey) ?? []
        for id in ids where UUID(uuidString: id) != nil { open(BagModel(id: id)) }
        statusItem = StatusItemController(model: model)
        model.updater.start()
        Textures.prewarm()
        #if DEBUG
        CharmMeshes.prewarm(first: model.charm)
        #endif
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let pending = controllers.values.map(\.model).filter(\.isAdding)
        guard !pending.isEmpty else { return .terminateNow }
        Task {
            for bag in pending { await bag.finishDrops() }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func open(_ bag: BagModel, beside: NSRect? = nil) {
        let controller = BagController(model: bag, beside: beside)
        controllers[ObjectIdentifier(bag)] = (bag, controller)
        bag.onDuplicate = { [weak self, weak bag] in if let bag { self?.duplicate(bag) } }
        bag.onPutAway = { [weak self, weak bag] in if let bag { self?.putAway(bag) } }
        controller.show()
    }

    private func duplicate(_ source: BagModel) {
        let id = UUID().uuidString
        let copy = BagModel(duplicating: source, id: id)
        let ids = UserDefaults.standard.stringArray(forKey: Self.extraBagsKey) ?? []
        UserDefaults.standard.set(ids + [id], forKey: Self.extraBagsKey)
        open(copy, beside: controllers[ObjectIdentifier(source)]?.controller.frame)
    }

    /// Puts a duplicate away, first returning anything inside to where it came from.
    private func putAway(_ bag: BagModel) {
        guard !bag.isAdding, !bag.isPrimary, let id = bag.id, let entry = controllers[ObjectIdentifier(bag)] else { return }
        // A chosen folder's things belong to it and stay there.
        if !bag.items.isEmpty, bag.customFolder == nil {
            let alert = NSAlert()
            alert.messageText = "Put this bag away?"
            alert.informativeText = bag.items.count == 1
                ? "The 1 thing inside goes back where it came from."
                : "The \(bag.items.count.formatted()) things inside go back where they came from."
            alert.addButton(withTitle: "Put Away")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            bag.takeOutAll()
            // Anything that couldn't go back keeps the bag out.
            guard bag.items.isEmpty else { return }
        }
        entry.controller.close()
        controllers[ObjectIdentifier(bag)] = nil
        bag.store.removeIfEmpty()
        bag.forgetSettings()
        let ids = UserDefaults.standard.stringArray(forKey: Self.extraBagsKey) ?? []
        UserDefaults.standard.set(ids.filter { $0 != id }, forKey: Self.extraBagsKey)
    }
}
