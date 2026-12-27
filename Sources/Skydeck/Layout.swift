import Foundation

struct Folder: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var apps: [String]   // app paths
}

/// One cell of the grid: either a single app or a folder.
struct Slot: Codable, Identifiable, Equatable {
    var app: String?
    var folder: Folder?
    var id: String { folder?.id ?? app ?? "" }
}

/// Pure operations on the grid layout.
enum Layout {
    /// Drops apps that no longer exist and appends new ones at the end.
    static func sync(_ slots: [Slot], installed: [String]) -> [Slot] {
        let present = Set(installed)
        var known = Set<String>()
        var out: [Slot] = []
        for var slot in slots {
            if var f = slot.folder {
                f.apps = f.apps.filter { present.contains($0) && known.insert($0).inserted }
                if f.apps.isEmpty { continue }
                slot.folder = f
            } else if let a = slot.app {
                if !present.contains(a) || !known.insert(a).inserted { continue }
            }
            out.append(slot)
        }
        out += installed.filter { !known.contains($0) }.map { Slot(app: $0) }
        return out
    }

    /// Dragging `app` onto the slot `target`: makes a folder or adds to it.
    static func combine(_ slots: [Slot], app: String, onto target: String,
                        newID: String = UUID().uuidString) -> [Slot] {
        guard app != target,
              slots.contains(where: { $0.app == app }),       // only loose apps move
              slots.contains(where: { $0.id == target }) else { return slots }
        var out = slots.filter { $0.app != app }
        let i = out.firstIndex { $0.id == target }!
        if out[i].folder != nil {
            out[i].folder!.apps.append(app)
        } else if let other = out[i].app {
            out[i] = Slot(folder: Folder(id: newID, name: "Folder", apps: [other, app]))
        }
        return out
    }

    /// Moves a slot (app or folder) just before or after `target`.
    static func move(_ slots: [Slot], _ id: String, next target: String, after: Bool) -> [Slot] {
        guard id != target, let from = slots.firstIndex(where: { $0.id == id }),
              slots.contains(where: { $0.id == target }) else { return slots }
        var out = slots
        let moved = out.remove(at: from)
        let to = out.firstIndex { $0.id == target }!
        out.insert(moved, at: after ? to + 1 : to)
        return out
    }

    /// Several loose apps dropped onto `target` end up in one folder, in the given order.
    static func combine(_ slots: [Slot], apps: [String], onto target: String,
                        newID: String = UUID().uuidString) -> [Slot] {
        var out = slots, goal = target
        for app in apps {
            out = combine(out, app: app, onto: goal, newID: newID)
            if !out.contains(where: { $0.id == goal }) { goal = newID }   // the target became a folder
        }
        return out
    }

    /// Moves several slots together, keeping their order.
    static func move(_ slots: [Slot], ids: [String], next target: String, after: Bool) -> [Slot] {
        let chosen = Set(ids)
        guard !chosen.contains(target) else { return slots }
        let moved = slots.filter { chosen.contains($0.id) }
        var out = slots.filter { !chosen.contains($0.id) }
        guard let to = out.firstIndex(where: { $0.id == target }) else { return slots }
        out.insert(contentsOf: moved, at: after ? to + 1 : to)
        return out
    }

    /// Puts a folder's apps back on the grid, where the folder was.
    static func ungroup(_ slots: [Slot], _ folderID: String) -> [Slot] {
        slots.flatMap { slot in
            slot.folder?.id == folderID ? slot.folder!.apps.map { Slot(app: $0) } : [slot]
        }
    }

    /// Name of a new folder, from its apps' `LSApplicationCategoryType`: the most common
    /// category wins, and on a tie the one of the earliest app (the one dropped onto).
    static func folderName(categories: [String?]) -> String {
        let names = categories.compactMap { category -> String? in
            guard let raw = category?.replacingOccurrences(of: "public.app-category.", with: ""),
                  !raw.isEmpty else { return nil }
            if raw.hasSuffix("games") { return "Games" }   // action-games, puzzle-games...
            let joined = ["graphics-design": "Graphics & Design", "healthcare-fitness": "Health & Fitness",
                          "food-and-drink": "Food & Drink"]
            return joined[raw] ?? raw.split(separator: "-").map { $0.capitalized }.joined(separator: " ")
        }
        let counts = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
        let best = counts.values.max()
        return names.first { counts[$0] == best } ?? "Folder"
    }

    /// Takes `app` out of a folder. A folder left with one app dissolves.
    static func remove(_ slots: [Slot], app: String, from folderID: String) -> [Slot] {
        guard let i = slots.firstIndex(where: { $0.folder?.id == folderID }),
              slots[i].folder!.apps.contains(app) else { return slots }
        var out = slots
        out[i].folder!.apps.removeAll { $0 == app }
        if out[i].folder!.apps.count == 1 { out[i] = Slot(app: out[i].folder!.apps[0]) }
        else if out[i].folder!.apps.isEmpty { out.remove(at: i) }
        out.insert(Slot(app: app), at: min(i + 1, out.count))
        return out
    }
}
