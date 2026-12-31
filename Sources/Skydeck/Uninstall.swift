import AppKit
import SwiftUI

/// What the launcher asks, or says, before uninstalling (apps dropped on the Trash
/// of the Dock, or chosen from the menu of an icon) and on a drag that sorting by name blocks.
struct TrashPrompt {
    var apps: [AppItem] = []   // moved once confirmed; empty when there is only something to say
    var icon: AppItem?
    var sorted = false   // confirming goes back to the custom order
    let title: String
    let detail: String
}

extension LauncherModel {
    /// Why an app has to stay, nil if it can go.
    static func obstacle(_ app: AppItem) -> String? {
        // Safari is a link into a system volume.
        let path = app.url.resolvingSymlinksInPath().path
        var info = stat()
        let protected = stat(path, &info) == 0 && info.st_flags & UInt32(SF_RESTRICTED) != 0
        if path.hasPrefix("/System/") || protected { return "\(app.name) is part of macOS and can't be uninstalled." }
        let id = Bundle(url: app.url)?.bundleIdentifier
        if app.url == Bundle.main.bundleURL || (id != nil && id == Bundle.main.bundleIdentifier) {
            return "Skydeck can't uninstall itself."
        }
        if NSWorkspace.shared.runningApplications.contains(where: {
            $0.bundleURL?.resolvingSymlinksInPath().path == path
        }) { return "\(app.name) is open. Quit it first, then try again." }
        return nil
    }

    /// Nothing is moved until the user confirms.
    func askToTrash(_ ids: [String]) {
        guard !trashing else { return }
        let chosen = ids.compactMap(app)
        guard let first = chosen.first else { return }
        let reasons = chosen.compactMap(Self.obstacle)
        let free = chosen.filter { Self.obstacle($0) == nil }
        if free.isEmpty {
            prompt = TrashPrompt(icon: first, title: chosen.count == 1 ? "Can't uninstall “\(first.name)”"
                                                                      : "Can't uninstall these apps",
                                 detail: reasons.joined(separator: "\n"))
        } else {
            let one = free.count == 1
            let kept = one ? "It will be moved to the Trash. Its settings and data stay on this Mac."
                           : "They will be moved to the Trash. Their settings and data stay on this Mac."
            prompt = TrashPrompt(apps: free, icon: free[0],
                                 title: one ? "Uninstall “\(free[0].name)”?"
                                            : "Uninstall \(free.count) apps?",
                                 detail: ([kept] + reasons).joined(separator: "\n"))
        }
    }

    /// Sorted by name nothing can be dragged: says why, and offers the way out.
    func explainSorting() {
        prompt = TrashPrompt(sorted: true, title: "Icons are sorted by name",
                             detail: "To drag them, switch to the custom order.")
    }

    func confirmPrompt() {
        guard let apps = prompt?.apps else { return }
        if prompt?.sorted == true { Settings.shared.sortBy = .custom }
        prompt = nil
        guard !apps.isEmpty else { return }
        // One may have been opened while the question was on screen.
        if apps.contains(where: { Self.obstacle($0) != nil }) { return askToTrash(apps.map(\.id)) }
        trashing = true
        // Never deletes: what cannot go to the Trash stays where it is. macOS may ask for a password.
        NSWorkspace.shared.recycle(apps.map(\.url)) { [weak self] _, error in
            DispatchQueue.main.async { self?.trashed(apps, error) }
        }
    }

    private func trashed(_ apps: [AppItem], _ error: Error?) {
        trashing = false
        selection = []
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
            refresh()
            if let id = openFolder {   // the folder may be gone with its last app
                if let left = folder(id) { folderPage = min(folderPage, folderPages(left) - 1) }
                else { openFolder = nil }
            }
        }
        let left = apps.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        if let first = left.first {
            prompt = TrashPrompt(icon: first, title: left.count == 1 ? "“\(first.name)” was not moved to the Trash"
                                                                    : "\(left.count) apps were not moved to the Trash",
                                 detail: error?.localizedDescription ?? "macOS did not allow it.")
        }
        onTrashed()
    }
}

/// The menu of an app's icon. On a selected app it is about the whole selection.
struct AppMenu: View {
    let model: LauncherModel
    let app: AppItem

    var body: some View {
        let ids = model.selection.contains(app.id) ? model.apps.map(\.id).filter(model.selection.contains) : [app.id]
        Button(ids.count == 1 ? "Uninstall…" : "Uninstall \(ids.count) Apps…") { model.askToTrash(ids) }
    }
}

/// Drawn in the launcher: a window of its own would open behind it, or close it.
struct TrashPromptView: View {
    @ObservedObject var model: LauncherModel
    let prompt: TrashPrompt
    @Environment(\.ink) private var ink

    var body: some View {
        ZStack {
            Color.black.opacity(0.001).onTapGesture { model.prompt = nil }
            VStack(spacing: 0) {
                if let icon = prompt.icon {
                    Image(nsImage: IconCache.icon(for: icon)).resizable().frame(width: 72, height: 72)
                }
                Text(prompt.title)
                    .font(.system(size: 17, weight: .semibold))
                    .padding(.top, 12)
                Text(prompt.detail)
                    .font(.system(size: 13))
                    .opacity(0.8)
                    .padding(.top, 6)
                HStack(spacing: 10) {
                    if prompt.sorted {
                        button("Cancel", strong: false) { model.prompt = nil }
                        button("Use Custom Order", strong: true) { model.confirmPrompt() }
                    } else if prompt.apps.isEmpty {
                        button("OK", strong: true) { model.prompt = nil }
                    } else {
                        button("Cancel", strong: false) { model.prompt = nil }
                        button("Uninstall", strong: true) { model.confirmPrompt() }
                    }
                }
                .padding(.top, 22)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(ink)
            .padding(24)
            .frame(width: 360)
            .contentShape(Rectangle())
            .onTapGesture {}   // a click on the card is not one outside
            .background(.black.opacity(ink == .white ? 0.2 : 0), in: RoundedRectangle(cornerRadius: 32, style: .continuous))
            .glassEffect(ink == .white ? .clear : .regular, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        }
    }

    private func button(_ title: String, strong: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(ink.opacity(strong ? 0.3 : 0.12), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
