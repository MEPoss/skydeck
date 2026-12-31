import AppKit
import Carbon
import SwiftUI
import UniformTypeIdentifiers

private enum Pane: String, CaseIterable, Identifiable {
    case general = "General", launchpad = "Launchpad", backup = "Backup", about = "About"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .launchpad: "square.grid.3x3"
        case .backup: "externaldrive"
        case .about: "info.circle"
        }
    }
}

/// One section in the bar at the top.
private struct PaneTab: View {
    let pane: Pane
    let selected: Bool
    let select: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: select) {
            VStack(spacing: 5) {
                Image(systemName: pane.symbol).font(.system(size: 20)).frame(height: 24)
                Text(pane.rawValue).font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .frame(width: 92, height: 58)
            .background(.primary.opacity(selected ? 0.07 : hover ? 0.04 : 0), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct IconChoice: View {
    let icon: AppIcon
    let selected: Bool
    let select: () -> Void
    @State private var image: NSImage?   // read once, not at every redraw
    @State private var hover = false

    var body: some View {
        Button(action: select) {
            VStack(spacing: 3) {
                Image(nsImage: image ?? NSImage()).resizable().frame(width: 48, height: 48)
                    .scaleEffect(hover ? 1.06 : 1)
                Text(icon.name).font(.caption)
                if let system = icon.system {
                    Text(system).font(.caption2).foregroundStyle(.secondary)
                }
                Circle().fill(.tint).frame(width: 5, height: 5).opacity(selected ? 1 : 0)
            }
            .lineLimit(1)
            .frame(width: 84)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .onAppear { image = icon.image }
        .accessibilityLabel([icon.name, icon.system].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SettingsView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var settings: Settings
    let recording: (Bool) -> Void
    @ObservedObject private var updates = Updates.shared
    @State private var pane = Pane.general

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(Pane.allCases) { p in
                    PaneTab(pane: p, selected: pane == p) { pane = p }
                }
            }
            .padding(.top, 34).padding(.bottom, 10)   // below the window buttons
            Divider()
            if pane == .about {
                about   // a page of its own: a Form would box the icon and title
            } else {
                Form { content }
                    .formStyle(.grouped)
                    .scrollContentBackground(.hidden)
                    .toggleStyle(.switch)
            }
        }
        .frame(width: SettingsWindow.size.width, height: SettingsWindow.size.height)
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
        Section {
            Toggle("Dock Tile", isOn: $settings.dockTile)
            Picker("Dock menu", selection: $settings.dockMenu) {
                ForEach(DockMenuContent.allCases) { Text($0.rawValue).tag($0) }
            }
            .help("What a right click on the Dock tile shows")
            .disabled(!settings.dockTile)
            VStack(alignment: .leading, spacing: 10) {
                Text("App icon")
                VStack(alignment: .leading, spacing: 6) {
                    icons(AppIcon.own)
                    icons(AppIcon.classic)
                }
            }
        }
        Section {
            Toggle("Check for updates automatically", isOn: $updates.checks)
            Toggle("Install updates automatically", isOn: $updates.installs)
                .disabled(!updates.checks)
        }
    }

    private func icons(_ icons: [AppIcon]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(icons) { icon in
                IconChoice(icon: icon, selected: settings.appIcon == icon) { settings.appIcon = icon }
            }
        }
    }

    @ViewBuilder private var launchpad: some View {
        Section {
            LabeledContent("Display Mode") {
                HStack(spacing: 14) {
                    ForEach(DisplayMode.allCases) { mode in
                        ModeChoice(mode: mode, selected: settings.displayMode == mode) { settings.displayMode = mode }
                    }
                }
            }
            Toggle("Hide Dock", isOn: Binding(get: { !settings.showDock }, set: { settings.showDock = !$0 }))
                .disabled(settings.displayMode == .window)   // the window never covers it
        }
        Section("Layout") {
            Picker("Sort By", selection: $settings.sortBy) {
                ForEach(SortBy.allCases) { Text($0.rawValue).tag($0) }
            }
            .help("Your own order is kept while sorting by name")
            LabeledContent("Browsing Style") {
                Picker("Browsing Style", selection: $settings.browsing) {
                    ForEach(Browsing.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .horizontalRadioGroupLayout()
                .labelsHidden()
            }
            LabeledContent("Icon Grid") {
                HStack(spacing: 8) {
                    count("Columns", $settings.columns, Settings.columnRange)
                    Text("×").foregroundStyle(.secondary)
                    count("Rows", $settings.rows, Settings.rowRange)
                        .disabled(settings.browsing == .scroll)
                        .opacity(settings.browsing == .scroll ? 0.4 : 1)
                }
            }
        }
        Section("Appearance") {
            Picker("Fly-in animation", selection: $settings.flyIn) {
                ForEach(FlyIn.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("Dim background", isOn: $settings.dimBackground)
                .disabled(settings.displayMode == .window)
            Toggle("Show live icons", isOn: $settings.liveIcons)
            Toggle("Show app names", isOn: $settings.showNames)
            Toggle("Large folders with scrolling", isOn: $settings.bigFolders)
        }
    }

    private func count(_ name: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        HStack(spacing: 6) {
            Text("\(value.wrappedValue)").monospacedDigit().frame(width: 22, alignment: .trailing)
            Stepper(name, value: value, in: range).labelsHidden()
        }
        .help("\(name), from \(range.lowerBound) to \(range.upperBound)")
    }

    @ViewBuilder private var backup: some View {
        Section {
            action("Import Layout", "Replace your folders with a saved layout.",
                   "square.and.arrow.down") { Task { await model.importLayout() } }
            action("Export Layout", "Save your folders as a file.",
                   "square.and.arrow.up") { Task { await model.exportLayout() } }
        }
    }

    private func action(_ title: String, _ detail: String, _ symbol: String,
                        run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(.secondary).frame(width: 28)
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
            Image(nsImage: settings.appIcon.image)
                .resizable().frame(width: 128, height: 128)
                .padding(.top, 20)
            Text(AppInfo.name).font(.system(size: 30, weight: .bold))
                .padding(.top, 8)
            Text("Version \(AppInfo.version)").font(.system(size: 15)).foregroundStyle(.secondary)
                .padding(.top, 2)
            HStack(spacing: 8) {
                Button("Check for Updates…") { updates.check() }
                    .disabled(!updates.canCheck)
                Button("Replay Intro") { model.onReplayIntro() }
                    .disabled(settings.displayMode == .window)   // it ends on the full screen grid
                    .help(settings.displayMode == .window ? "Only in Full Screen display mode" : "")
            }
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

/// A small drawing of the launcher over the whole screen or in a window.
private struct ModeChoice: View {
    let mode: DisplayMode
    let selected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 7)
                    .fill(LinearGradient(colors: [.teal, .blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        if mode == .full { dots(size: 5, gap: 5, color: .white.opacity(0.8)) } else {
                            RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.85))
                                .overlay { dots(size: 3.5, gap: 3.5, color: .black.opacity(0.45)) }
                                .padding(.horizontal, 15).padding(.vertical, 11)
                        }
                    }
                    .frame(width: 86, height: 56)
                    .padding(3)
                    .overlay {
                        if selected { RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: 2) }
                    }
                Text(mode.rawValue).font(.callout)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dots(size: CGFloat, gap: CGFloat, color: Color) -> some View {
        VStack(spacing: gap) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: gap) {
                    ForEach(0..<5, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: size / 3).fill(color).frame(width: size, height: size)
                    }
                }
            }
        }
    }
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
    static let size = NSSize(width: 480, height: 640)

    // No main menu in a menu bar app, so handle Cmd+W here.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "w" { close(); return true }
        return super.performKeyEquivalent(with: e)
    }

    static func make(model: LauncherModel, recording: @escaping (Bool) -> Void) -> SettingsWindow {
        let w = SettingsWindow(contentRect: NSRect(origin: .zero, size: size),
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
        w.setContentSize(size)
        host.frame = blur.bounds
        blur.addSubview(host)
        w.center()
        return w
    }
}

/// Sheets, because a separate dialog would open behind the launcher.
@MainActor extension LauncherModel {
    func exportLayout() async {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Skydeck layout.json"
        guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
        do { try JSONEncoder().encode(slots).write(to: url) }
        catch { await NSAlert(error: error).beginSheetModal(for: window) }
    }

    func importLayout() async {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
        do {
            let new = try JSONDecoder().decode([Slot].self, from: Data(contentsOf: url))
            let confirm = NSAlert()
            confirm.messageText = "Replace your current layout?"
            confirm.informativeText = "Your folders will be replaced by the ones in this file."
            confirm.addButton(withTitle: "Replace")
            confirm.addButton(withTitle: "Cancel")
            guard await confirm.beginSheetModal(for: window) == .alertFirstButtonReturn else { return }
            slots = Layout.sync(new, installed: apps.map(\.id))
        } catch {
            await NSAlert(error: error).beginSheetModal(for: window)
        }
    }
}
