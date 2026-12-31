import AppKit
import SwiftUI

final class LauncherModel: ObservableObject {
    @Published var apps: [AppItem] = []
    @Published var query = "" {
        didSet {
            // The search field writes the same text again when it loses focus, as on renaming a folder.
            if query != oldValue { page = 0; selection = [] }
        }
    }
    /// Ids of the apps selected on the grid.
    @Published var selection: Set<String> = []
    /// Set when a folder is opened to be renamed.
    var renaming = false
    @Published var page = 0
    @Published var shown = false
    /// How far the closing gesture has got, 0...1.
    @Published var spread: CGFloat = 0
    @Published var zoom = false
    /// Drawn as a window in the middle of the screen, not over all of it.
    @Published var windowed = false
    /// Behind the settings, to show their effect: it does not react to clicks.
    @Published var previewing = false
    @Published var wallpaper: NSImage?
    @Published var slots: [Slot] = [] { didSet { saveSlots() } }
    @Published var openFolder: String? { didSet { folderPage = 0 } }
    @Published var folderPage = 0
    static let folderPageSize = 9
    func folderPages(_ folder: Folder) -> Int {
        max(1, (folder.apps.count + Self.folderPageSize - 1) / Self.folderPageSize)
    }
    var pageCount = 1
    /// A question or a message over the grid, about uninstalling.
    @Published var prompt: TrashPrompt?
    /// macOS is moving apps to the Trash, maybe asking for a password.
    var trashing = false
    var onTrashed: () -> Void = {}
    var onClose: () -> Void = {}
    var onSettings: () -> Void = {}
    var onRestart: () -> Void = {}
    var onReplayIntro: () -> Void = {}
    var onPreviewClick: () -> Void = {}
    @Published var dockInset: CGFloat = 0
    /// Centre and size of every icon on the page in view, as the grid drew them last.
    var places: () -> [(slot: Slot, center: CGPoint, side: CGFloat)] = { [] }

    private let defaults = UserDefaults.standard
    private var baseline: Set<String>
    private var opened: Set<String>
    /// The last apps opened from Skydeck, newest first.
    private(set) lazy var recent = defaults.stringArray(forKey: "recent") ?? []

    // scroll state
    private var acc: CGFloat = 0
    private var fired = false
    private var lastWheel = Date.distantPast

    init() {
        let initial = AppScanner.scan()
        IconCache.refresh(initial)
        apps = initial
        if let saved = defaults.array(forKey: "baseline") as? [String] {
            baseline = Set(saved)
        } else {
            baseline = Set(initial.map(\.id))
            defaults.set(Array(baseline), forKey: "baseline")
        }
        opened = Set(defaults.array(forKey: "opened") as? [String] ?? [])
        let saved = defaults.data(forKey: "layout")
            .flatMap { try? JSONDecoder().decode([Slot].self, from: $0) } ?? []
        slots = Layout.sync(saved, installed: initial.map(\.id))
        saveSlots()
    }

    private func saveSlots() {
        defaults.set(try? JSONEncoder().encode(slots), forKey: "layout")
    }

    func app(_ id: String) -> AppItem? { apps.first { $0.id == id } }

    func folder(_ id: String) -> Folder? { slots.first { $0.folder?.id == id }?.folder }

    /// Layouts before each movement of this session, for Cmd+Z.
    private var history: [[Slot]] = []

    private func remember(unless same: [Slot]) {
        guard same != slots else { return }   // nothing moved
        history.append(slots)
        if history.count > 50 { history.removeFirst() }
    }

    func undo() {
        guard let previous = history.popLast() else { return }
        selection = []
        // Folder names are not movements: keep the current ones.
        var restored = Layout.sync(previous, installed: apps.map(\.id))
        for i in restored.indices {
            if let id = restored[i].folder?.id, let current = folder(id) { restored[i].folder!.name = current.name }
        }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
            slots = restored
            if let id = openFolder {
                if let left = folder(id) { folderPage = min(folderPage, folderPages(left) - 1) }
                else { openFolder = nil }
            }
        }
    }

    /// Leaving a folder and dropping somewhere is one movement for Cmd+Z.
    func mergeUndo() { _ = history.popLast() }

    /// Names the folders that did not exist before; existing names are left alone.
    private func named(_ new: [Slot]) -> [Slot] {
        var out = new
        for i in out.indices {
            guard let made = out[i].folder, folder(made.id) == nil else { continue }
            out[i].folder!.name = Layout.folderName(categories: made.apps.map { path in
                app(path).flatMap { Bundle(url: $0.url)?.infoDictionary?["LSApplicationCategoryType"] as? String }
            })
        }
        return out
    }

    func combine(_ app: String, onto target: String) {
        remember(unless: Layout.combine(slots, app: app, onto: target, newID: "preview"))
        // Animated: the folder grows in place and the other apps slide to close the gap.
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
            slots = named(Layout.combine(slots, app: app, onto: target))
        }
    }

    func move(_ id: String, next target: String, after: Bool) {
        remember(unless: Layout.move(slots, id, next: target, after: after))
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
            slots = Layout.move(slots, id, next: target, after: after)
        }
    }

    func toggleSelection(_ id: String) {
        if selection.remove(id) == nil { selection.insert(id) }
    }

    func group(_ ids: [String], onto target: String) {
        rearrange(named(Layout.combine(slots, apps: ids, onto: target)))
    }

    func move(_ ids: [String], next target: String, after: Bool) {
        rearrange(Layout.move(slots, ids: ids, next: target, after: after))
    }

    func ungroup(_ folderID: String) {
        rearrange(Layout.ungroup(slots, folderID))
    }

    private func rearrange(_ new: [Slot]) {
        remember(unless: new)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { slots = new }
    }

    func removeFromOpenFolder(_ app: String) {
        guard let id = openFolder else { return }
        remember(unless: Layout.remove(slots, app: app, from: id))
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
            slots = Layout.remove(slots, app: app, from: id)
        }
        if let left = folder(id) { folderPage = min(folderPage, folderPages(left) - 1) }
        else { openFolder = nil }
    }

    func rename(_ folderID: String, to name: String) {
        guard let i = slots.firstIndex(where: { $0.folder?.id == folderID }) else { return }
        slots[i].folder!.name = name
    }

    var filtered: [AppItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return apps }
        return apps.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    func isNew(_ app: AppItem) -> Bool {
        !baseline.contains(app.id) && !opened.contains(app.id)
    }

    /// The slots in the chosen order. The custom one stays saved while sorting by name.
    func ordered(by sort: SortBy) -> [Slot] {
        guard sort == .name else { return slots }
        let names = Dictionary(apps.map { ($0.id, $0.name) }) { first, _ in first }
        func title(_ slot: Slot) -> String { slot.folder?.name ?? slot.app.flatMap { names[$0] } ?? "" }
        return slots.sorted { title($0).localizedStandardCompare(title($1)) == .orderedAscending }
    }

    func refresh() {
        let found = AppScanner.scan()
        IconCache.refresh(found)
        apps = found
        slots = Layout.sync(slots, installed: apps.map(\.id))
    }

    func setPageCount(_ n: Int) {
        pageCount = n
        if page >= n { page = max(0, n - 1) }
    }

    func go(_ delta: Int) {
        // With a folder open, pages are the folder's.
        if let id = openFolder, let folder = folder(id) {
            let target = min(max(0, folderPage + delta), folderPages(folder) - 1)
            if target != folderPage { folderPage = target }
            return
        }
        let target = min(max(0, page + delta), pageCount - 1)
        if target != page { page = target }
    }

    func launch(_ app: AppItem) {
        opened.insert(app.id)
        defaults.set(Array(opened), forKey: "opened")
        recent = Array(([app.id] + recent.filter { $0 != app.id }).prefix(10))
        defaults.set(recent, forKey: "recent")
        NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
        onClose()
    }

    func launchFirst() {
        if let first = filtered.first { launch(first) }
    }

    func close() { onClose() }

    /// Trackpad swipe / mouse wheel -> page change. One flip per gesture.
    func scroll(_ e: NSEvent) {
        let dx = e.scrollingDeltaX, dy = e.scrollingDeltaY
        let d = abs(dx) >= abs(dy) ? dx : dy
        if e.phase.contains(.began) || e.phase.contains(.mayBegin) { acc = 0; fired = false }
        guard e.hasPreciseScrollingDeltas else {
            guard abs(d) > 0, Date().timeIntervalSince(lastWheel) > 0.25 else { return }
            lastWheel = Date()
            go(d < 0 ? 1 : -1)
            return
        }
        guard e.momentumPhase.isEmpty else { return }
        acc += d
        if !fired && abs(acc) > 40 {
            fired = true
            go(acc < 0 ? 1 : -1)
        }
        if e.phase.contains(.ended) || e.phase.contains(.cancelled) { acc = 0; fired = false }
    }
}
