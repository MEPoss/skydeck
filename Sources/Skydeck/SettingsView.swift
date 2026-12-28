import AppKit
import Carbon
import SwiftUI
import UniformTypeIdentifiers

private enum Pane: String, CaseIterable, Identifiable {
    case general = "General", launchpad = "Launchpad", backup = "Backup", about = "About"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .launchpad: "square.grid.3x3.fill"
        case .backup: "externaldrive.fill"
        case .about: "info"
        }
    }
    var color: Color {
        switch self {
        case .general, .about: .gray
        case .launchpad, .backup: .blue
        }
    }
}

private struct Badge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 26
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.28))
    }
}

struct SettingsView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var settings: Settings
    let recording: (Bool) -> Void
    @ObservedObject private var updates = Updates.shared
    @State private var pane = Pane.general

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Pane.allCases) { p in
                    HStack(spacing: 10) {
                        Badge(symbol: p.symbol, color: p.color)
                        Text(p.rawValue).font(.system(size: 14, weight: .medium))
                        Spacer()
                    }
                    .padding(8)
                    .background(pane == p ? Color.primary.opacity(0.1) : .clear,
                                in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                    .onTapGesture { pane = p }
                    .padding(.bottom, p == .general || p == .launchpad ? 14 : 0)
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.top, 52)
            .frame(width: 220)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Badge(symbol: pane.symbol, color: pane.color)
                    Text(pane.rawValue).font(.system(size: 18, weight: .bold))
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 6)
                if pane == .about {
                    about   // a page of its own: a Form would box the icon and title
                } else {
                    Form { content }
                        .formStyle(.grouped)
                        .scrollContentBackground(.hidden)
                        .toggleStyle(.switch)
                }
            }
        }
        .frame(width: 630, height: 620)
        .ignoresSafeArea()
    }

    @ViewBuilder private var content: some View {
        switch pane {
        case .general: general
        case .launchpad: launchpad
        case .backup: backup
        case .about: EmptyView()
        }
    }

    @ViewBuilder private var general: some View {
        if let version = updates.available {
            Section {
                LabeledContent("Skydeck \(version) is available") {
                    Button("Update…") { updates.check() }.buttonStyle(.borderedProminent)
                }
            }
        }
        Section {
            Toggle("Launch at login", isOn: Binding(
                get: { settings.launchAtLogin }, set: { settings.launchAtLogin = $0 }))
            if let e = settings.loginError { Text(e).font(.caption).foregroundStyle(.red) }
            Toggle("Hide menu bar icon", isOn: $settings.hideMenuBarIcon)
        }
        Section {
            Picker("Open on", selection: $settings.openOn) {
                ForEach(OpenOn.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Close when inactive", selection: $settings.closeAfter) {
                Text("Never").tag(0)
                Text("For 1 minute").tag(60)
                Text("For 5 minutes").tag(300)
            }
        }
        Section {
            LabeledContent("Keyboard shortcut") {
                ShortcutRecorder(shortcut: $settings.shortcut, recording: recording)
            }
            Picker("Hot corner", selection: $settings.hotCorner) {
                ForEach(HotCorner.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("Pinch with thumb and three fingers", isOn: $settings.pinch)
        }
        Section { Toggle("Dock Tile", isOn: $settings.dockTile) }
        Section {
            Toggle("Check for updates automatically", isOn: $updates.checks)
            Toggle("Install updates automatically", isOn: $updates.installs)
                .disabled(!updates.checks)
        }
    }

    @ViewBuilder private var launchpad: some View {
        Section { LaunchpadPreview(model: model, settings: settings).listRowInsets(EdgeInsets()) }
        Section {
            Picker("Fly-in animation", selection: $settings.flyIn) {
                ForEach(FlyIn.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("Dim background", isOn: $settings.dimBackground)
        }
        Section {
            Toggle("Show Dock", isOn: $settings.showDock)
            Toggle("Show live icons", isOn: $settings.liveIcons)
            Toggle("Show app names", isOn: $settings.showNames)
            Toggle("Large folders with scrolling", isOn: $settings.bigFolders)
        }
    }

    @ViewBuilder private var backup: some View {
        Section {
            action("Import Layout", "Replace your folders with a saved layout.",
                   "square.and.arrow.down", .blue) { model.importLayout() }
            action("Export Layout", "Save your folders as a file.",
                   "square.and.arrow.up", .orange) { model.exportLayout() }
        }
    }

    private func action(_ title: String, _ detail: String, _ symbol: String, _ color: Color,
                        run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Badge(symbol: symbol, color: color, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var about: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                .resizable().frame(width: 128, height: 128)
                .padding(.top, 20)
            Text(AppInfo.name).font(.system(size: 30, weight: .bold))
                .padding(.top, 8)
            Text("Version \(AppInfo.version)").font(.system(size: 15)).foregroundStyle(.secondary)
                .padding(.top, 2)
            Button("Check for Updates…") { updates.check() }
                .disabled(!updates.canCheck)
                .padding(.top, 12)

            portfolioCard.padding(.top, 28)

            Spacer()
            Label("Free forever", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text(AppInfo.credits)
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
                .padding(.bottom, 24)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var portfolioCard: some View {
        Button { NSWorkspace.shared.open(AppInfo.portfolio) } label: {
            HStack(spacing: 14) {
                if let url = Bundle.main.url(forResource: "portfolio", withExtension: "png"),
                   let icon = NSImage(contentsOf: url) {
                    Image(nsImage: icon).resizable().frame(width: 36, height: 36)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ugo Possenti").font(.system(size: 14, weight: .medium))
                    Text("Lover of the original Launchpad. Decided to improve it.")
                        .font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
            }
            .padding(14)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

enum AppInfo {
    static let name = "Skydeck"
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
    static let portfolio = URL(string: "https://ugopossenti.com")!
    static let credits = "An open source launcher for macOS, built for research."
}

private struct LaunchpadPreview: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var settings: Settings
    @State private var wallpaper: NSImage?

    var body: some View {
        ZStack {
            // As an overlay the wallpaper cannot widen the layout, whatever its size.
            Color.gray.overlay {
                if let wallpaper {
                    Image(nsImage: wallpaper).resizable().scaledToFill().blur(radius: 8)
                }
            }
            .clipped()
            if settings.dimBackground { Color.black.opacity(0.3) }
            VStack(spacing: 8) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 10), count: 7), spacing: 7) {
                    ForEach(model.slots.prefix(35)) { slot in   // 7 x 5, like the launcher
                        VStack(spacing: 2) {
                            if let id = slot.app, let app = model.app(id) {
                                IconView(app: app, size: 26, live: settings.liveIcons)
                            } else {
                                folderIcon(slot.folder?.apps ?? [])
                            }
                            Text(slot.folder?.name ?? slot.app.flatMap(model.app)?.name ?? "")
                                .font(.system(size: 5)).foregroundStyle(.white).lineLimit(1)
                                .opacity(settings.showNames ? 1 : 0)
                        }
                    }
                }
            }
            .padding(.bottom, 22)
        }
        .frame(height: 250)
        .frame(maxWidth: .infinity)
        // Before the clip, so the Dock rises from below the preview's edge.
        .overlay(alignment: .bottom) {
            if settings.showDock {
                miniDock
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: settings.showDock)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .onAppear {
            if let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) {
                wallpaper = NSImage(contentsOf: url)
            }
        }
    }

    private func folderIcon(_ apps: [String]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(5), spacing: 1), count: 3), spacing: 1) {
            ForEach(Array(apps.prefix(9)), id: \.self) { path in
                if let app = model.app(path) {
                    Image(nsImage: IconCache.icon(for: app)).resizable().frame(width: 6, height: 6)
                }
            }
        }
        .padding(.top, 3)
        .frame(width: 22, height: 22, alignment: .top)
        .background(.white.opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
        .padding(2)
    }

    private var miniDock: some View {
        HStack(spacing: 4) {
            ForEach(Array(Self.dockIcons.enumerated()), id: \.offset) { _, icon in
                Image(nsImage: icon).resizable().frame(width: 14, height: 14)
            }
        }
    }

    // Finder, Skydeck, Trash.
    private static let dockIcons: [NSImage] = [
        NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app"),
        NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath),
        NSImage(contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/TrashIcon.icns")
            ?? NSImage(),
    ]
}

private struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut?
    let recording: (Bool) -> Void
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Button(monitor != nil ? "Type shortcut…" : shortcut?.label ?? "Record") {
                monitor == nil ? start() : stop()
            }
            if shortcut != nil && monitor == nil {
                Button { shortcut = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if Int(e.keyCode) == kVK_Escape { stop(); return nil }
            let f = e.modifierFlags
            var mods = 0, label = ""
            if f.contains(.control) { mods |= controlKey; label += "⌃" }
            if f.contains(.option) { mods |= optionKey; label += "⌥" }
            if f.contains(.shift) { mods |= shiftKey; label += "⇧" }
            if f.contains(.command) { mods |= cmdKey; label += "⌘" }
            // Shift alone would swallow normal typing.
            guard !f.intersection([.control, .option, .command]).isEmpty else { return nil }
            label += Int(e.keyCode) == kVK_Space ? "Space"
                : (e.charactersIgnoringModifiers ?? "?").uppercased()
            shortcut = Shortcut(keyCode: UInt32(e.keyCode), modifiers: UInt32(mods), label: label)
            stop()
            return nil
        }
    }

    private func stop() {
        guard let m = monitor else { return }
        NSEvent.removeMonitor(m)
        monitor = nil
        recording(false)
    }
}

final class SettingsWindow: NSWindow {
    // No main menu in a menu bar app, so handle Cmd+W here.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "w" { close(); return true }
        return super.performKeyEquivalent(with: e)
    }

    static func make(model: LauncherModel, recording: @escaping (Bool) -> Void) -> SettingsWindow {
        let w = SettingsWindow(contentRect: NSRect(x: 0, y: 0, width: 630, height: 620),
                               styleMask: [.titled, .closable, .fullSizeContentView],
                               backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.isMovableByWindowBackground = true
        let blur = NSVisualEffectView()
        blur.material = .underWindowBackground
        blur.blendingMode = .behindWindow
        let host = NSHostingView(rootView: SettingsView(model: model, settings: .shared, recording: recording))
        host.frame = blur.bounds
        host.autoresizingMask = [.width, .height]
        w.contentView = blur
        w.setContentSize(NSSize(width: 630, height: 620))
        host.frame = blur.bounds
        blur.addSubview(host)
        w.center()
        return w
    }
}

extension LauncherModel {
    func exportLayout() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Skydeck layout.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try JSONEncoder().encode(slots).write(to: url) }
        catch { NSAlert(error: error).runModal() }
    }

    func importLayout() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let new = try JSONDecoder().decode([Slot].self, from: Data(contentsOf: url))
            let confirm = NSAlert()
            confirm.messageText = "Replace your current layout?"
            confirm.informativeText = "Your folders will be replaced by the ones in this file."
            confirm.addButton(withTitle: "Replace")
            confirm.addButton(withTitle: "Cancel")
            guard confirm.runModal() == .alertFirstButtonReturn else { return }
            slots = Layout.sync(new, installed: apps.map(\.id))
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
