import SwiftUI

private enum Metrics {
    static let icon: CGFloat = 120
    static let cellW: CGFloat = 130
    static let cellH: CGFloat = 138
    static let gapX: CGFloat = 61
    static let gapY: CGFloat = 32
    static let landing: Double = 0.35
    static let pageSpring = Animation.spring(response: 0.45, dampingFraction: 0.86)
}

extension EnvironmentValues {
    /// White over the wallpaper; in the window it follows light and dark mode.
    @Entry var ink: Color = .white
    /// How much the cells shrink to fit the chosen rows and columns.
    @Entry var cellScale: CGFloat = 1
}

/// Shrinks a cell, room included.
private struct Shrunk: ViewModifier {
    let scale: CGFloat
    func body(content: Content) -> some View {
        content
            .environment(\.cellScale, scale)
            .scaleEffect(scale)
            .frame(width: Metrics.cellW * scale, height: Metrics.cellH * scale)
    }
}

private enum DropZone { case before, onto, after }

/// The open folder: a square with pages of 3 x 3 apps, or, in the large style,
/// a wide panel whose grid scrolls vertically.
private struct Panel {
    let big: Bool
    let frame: CGRect
    let cols: Int
    var scroll: CGFloat = 0

    static let header: CGFloat = 86   // the name, in the large panel
    // The small panel: the same margin, 45 pt around the icons, on top and sides.
    static let smallHeight: CGFloat = 580
    static let smallGapX: CGFloat = 54
    static let smallTop: CGFloat = 36
    static let bigIcon: CGFloat = 96
    static let bigCellH: CGFloat = 118
    static let bigGapX: CGFloat = 38
    static let bigGapY: CGFloat = 37

    init(screen: CGSize, big: Bool, dockInset: CGFloat) {
        self.big = big
        if big {
            let step = Metrics.cellW + Self.bigGapX
            cols = min(7, max(3, Int((screen.width - 220) / step)))
            let w = CGFloat(cols) * step - Self.bigGapX + 96
            let h = min(780, screen.height - 160 - dockInset)
            frame = CGRect(x: (screen.width - w) / 2, y: (screen.height - dockInset - h) / 2 + 11, width: w, height: h)
        } else {
            cols = 3
            frame = CGRect(x: (screen.width - 560) / 2, y: (screen.height - Self.smallHeight) / 2 + 11,
                           width: 560, height: Self.smallHeight)
        }
    }

    private var gapX: CGFloat { big ? Self.bigGapX : Self.smallGapX }
    private var gapY: CGFloat { big ? Self.bigGapY : Metrics.gapY }
    private var cellH: CGFloat { big ? Self.bigCellH : Metrics.cellH }

    /// Where the apps are visible.
    var viewport: CGRect {
        big ? CGRect(x: frame.minX, y: frame.minY + Self.header, width: frame.width,
                     height: frame.height - Self.header - 12) : frame
    }

    /// Centre of the app at `i`: its index in the folder, or in the page of a small one.
    func center(_ i: Int) -> CGPoint {
        let left = frame.minX + (frame.width - CGFloat(cols) * (Metrics.cellW + gapX) + gapX) / 2
        let top = big ? viewport.minY + 10 - scroll : frame.minY + Self.smallTop
        return CGPoint(x: left + CGFloat(i % cols) * (Metrics.cellW + gapX) + Metrics.cellW / 2,
                       y: top + CGFloat(i / cols) * (cellH + gapY) + cellH / 2)
    }

    /// The app under a point, numbered as in `center`.
    func hit(_ p: CGPoint, count: Int) -> Int? {
        guard viewport.contains(p) else { return nil }
        return (0..<(big ? count : 9)).first {
            let c = center($0)
            return abs(p.x - c.x) <= Metrics.cellW / 2 && abs(p.y - c.y) <= cellH / 2
        }
    }
}

/// An icon being dragged. It is drawn by us, not by the system drag and drop, so
/// that on release it can glide from under the pointer straight to its place.
private struct Dragged {
    let slot: Slot
    let grab: CGSize        // cell centre minus pointer
    var center: CGPoint
    var target: (id: String, zone: DropZone)?
    var landing = false
    var gone = false        // merged into a folder, or landed on another page
    var group: [String] = []   // the selected apps moving with it, itself included
    var places: [String: CGPoint] = [:]   // where the rest of the group starts, then lands
    var folder: String?     // still inside this open folder
    var extracted = false   // taken out of a folder during this drag
}

private struct Grid {
    let cols: Int, rows: Int, page: Int, width: CGFloat
    var scale: CGFloat = 1
    let top: CGFloat          // of the first row
    let header: CGFloat       // nothing can be grabbed above it
    var scroll: CGFloat = 0
    var per: Int { cols * rows }
    var stepX: CGFloat { (Metrics.cellW + Metrics.gapX) * scale }
    var stepY: CGFloat { (Metrics.cellH + Metrics.gapY) * scale }
    private var cellW: CGFloat { Metrics.cellW * scale }
    private var cellH: CGFloat { Metrics.cellH * scale }
    private var left: CGFloat { (width - CGFloat(cols) * stepX + Metrics.gapX * scale) / 2 }

    func center(_ index: Int) -> CGPoint {
        let i = index - page * per
        return CGPoint(x: left + CGFloat(i % cols) * stepX + cellW / 2,
                       y: top - scroll + CGFloat(i / cols) * stepY + cellH / 2)
    }

    /// The nearest cell of the page to a point, as an index into all the items.
    func index(at p: CGPoint) -> Int {
        let col = Int(((p.x - left - cellW / 2) / stepX).rounded())
        let row = Int(((p.y - top + scroll - cellH / 2) / stepY).rounded())
        return page * per + min(max(row, 0), rows - 1) * cols + min(max(col, 0), cols - 1)
    }

    /// The icon under the pointer, if the point is really on one.
    func hit(_ p: CGPoint, count: Int) -> Int? {
        let i = index(at: p)
        guard p.y > header, i < count else { return nil }
        let c = center(i)
        return abs(p.x - c.x) <= cellW / 2 && abs(p.y - c.y) <= cellH / 2 ? i : nil
    }
}

/// The blurred wallpaper behind everything.
private struct Backdrop: View {
    @ObservedObject var model: LauncherModel
    let size: CGSize

    var body: some View {
        if let image = model.wallpaper {
            Image(nsImage: image)
                .resizable()
                .frame(width: size.width, height: size.height)
                .overlay(Color.black.opacity(0.45))
                .allowsHitTesting(false)
        }
    }
}

/// The top strip of the launcher's background, drawn above the menu bar.
struct MenuBarCover: View {
    let model: LauncherModel
    let size: CGSize
    let height: CGFloat
    @ObservedObject var settings = Settings.shared

    var body: some View {
        Backdrop(model: model, size: size)
            .overlay(Color.black.opacity(settings.dimBackground ? 0.3 : 0))
            .frame(width: size.width, height: height, alignment: .top)
            .clipped()
            .ignoresSafeArea()
    }
}

struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var settings = Settings.shared
    @ObservedObject private var updates = Updates.shared
    @FocusState private var focused: Bool
    @State private var drag: CGFloat = 0
    @State private var dragged: Dragged?
    @State private var lasso: CGRect?
    @State private var onDock = false   // the system is dragging now, not us
    @State private var overOptions = false
    @State private var folderScroll: CGFloat = 0   // of the large folder panel
    @State private var gridScroll: CGFloat = 0     // with the Scroll browsing style
    @State private var gridPosition = ScrollPosition(edge: .top)
    @State private var lassoBase: Set<String> = []
    @State private var turning: Task<Void, Never>?

    private var searching: Bool { !model.query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let windowed = model.windowed, scrolls = settings.browsing == .scroll
            let cols = settings.columns
            // While searching show every matching app, also those inside folders.
            let items = searching ? model.filtered.map { Slot(app: $0.id) } : model.ordered(by: settings.sortBy)
            // Search bar and the space around it.
            let header: CGFloat = windowed ? 60 : 98
            let top = header + (windowed ? 14 : 16)
            let bottom: CGFloat = windowed ? 50 : 86 + model.dockInset
            // n cells take n - 1 gaps, hence the + gap.
            let fitX = (w - (windowed ? 72 : 120)) / (CGFloat(cols) * (Metrics.cellW + Metrics.gapX) - Metrics.gapX)
            let fitY = (h - top - bottom) / (CGFloat(settings.rows) * (Metrics.cellH + Metrics.gapY) - Metrics.gapY)
            let scale = min(1, fitX, fitY)   // the same in both browsing styles
            let rows = scrolls ? max(1, (items.count + cols - 1) / cols) : settings.rows
            let per = cols * rows
            let pages = scrolls ? 1 : max(1, Int(ceil(Double(items.count) / Double(per))))
            let grid = Grid(cols: cols, rows: rows, page: scrolls ? 0 : model.page, width: w, scale: scale,
                            top: top, header: header, scroll: scrolls ? gridScroll : 0)

            // The dots sit halfway between the last row, full or not, and the Dock. Without the Dock
            // the screen edge can be far away, so they stay close to the icons.
            let lastRow = top + CGFloat(settings.rows) * grid.stepY - Metrics.gapY * scale
            let halfway = (h - lastRow - model.dockInset - PageDots.height) / 2
            let dotsGap = model.dockInset > 0 ? halfway : min(40, halfway)
            let dotsBottom = windowed ? 14 : h - lastRow - PageDots.height - dotsGap

            ZStack {
                Color.black.opacity(settings.dimBackground && !windowed ? 0.3 : 0.001)
                    .onTapGesture {
                        if model.selection.isEmpty { model.close() } else { model.selection = [] }
                    }
                VStack(spacing: 0) {
                    Group {
                        if windowed { windowHeader.frame(height: header) } else {
                            ZStack {
                                searchField
                                options
                                    .frame(width: 36, height: 36)
                                    .background(.white.opacity(overOptions ? 0.18 : 0), in: Circle())
                                    // Not interactive: that stretches it towards the pointer, and it must stay round.
                                    .glassEffect(.regular, in: Circle())
                                    .onHover { overOptions = $0 }
                                    .animation(.easeOut(duration: 0.15), value: overOptions)
                                    .offset(x: 166)
                            }
                            .padding(.top, 62)
                        }
                    }
                    .opacity(model.openFolder == nil ? 1 : 0)
                    if scrolls {
                        scroller(items: items, grid: grid, inset: top - header)
                            .mask {
                                // The window has a line there, the full screen fades out.
                                VStack(spacing: 0) {
                                    LinearGradient(colors: [windowed ? .black : .clear, .black], startPoint: .top, endPoint: .bottom)
                                        .frame(height: top - header)
                                    Color.black
                                }
                            }
                    } else {
                        pager(items: items, pages: pages, grid: grid)
                            .padding(.top, top - header)
                        Spacer(minLength: 0)
                        PageDots(pages: pages, page: $model.page)
                            .opacity(model.openFolder == nil ? 1 : 0)
                            .padding(.bottom, dotsBottom)
                    }
                }
                .blur(radius: model.openFolder == nil && model.prompt == nil ? 0 : 22)
                if let lasso {
                    Rectangle()
                        .fill(.white.opacity(0.14))
                        .overlay(Rectangle().strokeBorder(.white.opacity(0.45)))
                        .frame(width: lasso.width, height: lasso.height)
                        .position(x: lasso.midX, y: lasso.midY)
                        .allowsHitTesting(false)
                }
                if let id = model.openFolder, let folder = model.folder(id) {
                    FolderView(model: model, folder: folder, hidden: dragged?.slot.app,
                               panel: folderPanel(geo.size), scroll: $folderScroll)
                        .blur(radius: model.prompt == nil ? 0 : 22)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
                if let dragged {
                    followers(dragged, scale: scale)
                    floating(dragged, scale: scale)
                }
                if let prompt = model.prompt {
                    TrashPromptView(model: model, prompt: prompt)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
                if model.previewing {
                    Color.black.opacity(0.001).onTapGesture { model.onPreviewClick() }
                }
            }
            .environment(\.ink, windowed ? .primary : .white)
            .animation(Metrics.pageSpring, value: [settings.columns, settings.rows])
            .animation(Metrics.pageSpring, value: settings.sortBy)
            .onChange(of: settings.sortBy) { model.selection = [] }
            .animation(.spring(response: 0.32, dampingFraction: 0.86), value: model.openFolder)
            .animation(.spring(response: 0.32, dampingFraction: 0.86), value: model.prompt == nil)
            .contentShape(Rectangle())
            // One gesture for the whole screen: it survives a page turn, a cell would not.
            .gesture(dragging(grid, items: items, panel: folderPanel(geo.size), height: h))
            .coordinateSpace(.named("launcher"))
            .background { Backdrop(model: model, size: geo.size) }
            .clipShape(RoundedRectangle(cornerRadius: windowed ? LauncherWindow.radius : 0, style: .continuous))
            .onChange(of: dragged.map { [$0.center.x, $0.center.y, $0.landing ? 1 : 0] }) {
                lift(scale: scale, height: h)
            }
            .onAppear { model.setPageCount(pages) }
            .onChange(of: [w, top, scale, CGFloat(cols), CGFloat(rows), CGFloat(items.count), CGFloat(grid.page)], initial: true) {
                model.places = { iconPlaces(items, grid: grid) }
            }
            .onChange(of: pages) { _, n in model.setPageCount(n) }
            .onChange(of: model.shown) { _, s in
                if s { focused = !model.previewing; gridPosition.scrollTo(edge: .top) } else { dragged = nil; lasso = nil; model.selection = []; turning?.cancel() }
            }
            .onChange(of: model.query) { gridPosition.scrollTo(edge: .top) }
            .onChange(of: model.openFolder) { _, f in folderScroll = 0; if f == nil { focused = true } }
        }
    }

    private func folderPanel(_ screen: CGSize) -> Panel {
        var panel = Panel(screen: screen, big: settings.bigFolders, dockInset: model.dockInset)
        panel.scroll = folderScroll
        return panel
    }

    /// The icon sits in its cell above the name, whose line is taller when the grid shrinks.
    private func iconPlaces(_ items: [Slot], grid: Grid) -> [(slot: Slot, center: CGPoint, side: CGFloat)] {
        let font = NSFont.systemFont(ofSize: 13 * min(1 / grid.scale, 1.35), weight: .medium)
        let line = NSLayoutManager().defaultLineHeight(for: font)
        let first = grid.page * grid.per
        return (first..<max(first, min(first + grid.per, items.count))).map { i in
            let c = grid.center(i)
            return (items[i], CGPoint(x: c.x, y: c.y - (line + 2) / 2 * grid.scale), Metrics.icon * grid.scale)
        }
    }

    /// Fly-in: every icon starts pushed out from the centre of the grid and lands
    /// later the farther it is, so the middle ones arrive first.
    /// Only the icons move: background and search stay put.
    private func flyIn(_ cell: some View, onScreen: Bool, index: Int, grid: Grid) -> some View {
        let cols = grid.cols, rows = min(grid.rows, settings.rows)
        let col = CGFloat(index % cols) - CGFloat(cols - 1) / 2
        let row = CGFloat(index / cols) - CGFloat(rows - 1) / 2
        let x = col * grid.stepX, y = row * grid.stepY
        let farX = CGFloat(cols - 1) / 2 * grid.stepX
        let farY = CGFloat(rows - 1) / 2 * grid.stepY
        let distance = hypot(x, y) / max(1, hypot(farX, farY))   // 0 centre, 1 corner
        // Only the page on screen: pushed out by 3x, a neighbour would sweep across it.
        let out = onScreen && model.zoom && !model.shown
        let scale: CGFloat = out ? 3 : 1
        return cell
            .scaleEffect(scale)
            .offset(x: x * (scale - 1), y: y * (scale - 1))
            .opacity(out ? 0 : 1)
            .animation(model.zoom
                ? .timingCurve(0.1, 0.9, 0.2, 1, duration: 0.45).delay(0.22 * distance)
                : nil, value: model.shown)
    }

    /// Closing gesture: the icons move away from the centre, the fly-in in reverse.
    private func burst(_ cell: some View, onScreen: Bool, index: Int, grid: Grid) -> some View {
        let cols = grid.cols, rows = min(grid.rows, settings.rows)
        let col = CGFloat(index % cols) - CGFloat(cols - 1) / 2
        let row = CGFloat(index / cols) - CGFloat(rows - 1) / 2
        let grow = onScreen ? 1.2 * model.spread : 0
        return cell
            .scaleEffect(1 + grow)
            .offset(x: col * grid.stepX * grow, y: row * grid.stepY * grow)
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
            TextField("Search", text: $model.query)
                .textFieldStyle(.plain)
                .focused($focused)
                .fixedSize()
                .frame(minWidth: 50)
        }
        .font(.system(size: 15))
        .foregroundStyle(.white.opacity(0.85))
        .frame(width: 280, height: 36)
        .contentShape(Capsule())
        .onTapGesture { focused = true }
        .glassEffect(.regular.interactive(), in: Capsule())
    }

    /// In the window the search takes the whole top bar.
    private var windowHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
            TextField("Search", text: $model.query)
                .textFieldStyle(.plain)
                .focused($focused)
            options
        }
        .font(.system(size: 20))
        .foregroundStyle(.primary.opacity(0.75))
        .padding(.leading, 22).padding(.trailing, 14)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .overlay(alignment: .bottom) { Divider() }
    }

    private var options: some View {
        Menu {
            // No icons: a single one makes macOS indent the other items, not always the same way.
            Button("Settings") { model.onSettings() }
                .keyboardShortcut(",")
            Divider()
            choice("Sort By", $settings.sortBy)
            Divider()
            choice("Display Mode", $settings.displayMode)
            choice("Browsing Style", $settings.browsing)
            Divider()
            Button(updates.available.map { "Update to Skydeck \($0)…" } ?? "Check for Updates…") { updates.check() }
                .disabled(!updates.canCheck)
            Divider()
            Button("Restart") { model.onRestart() }
            Button("Quit") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(systemName: model.windowed ? "ellipsis.circle" : "ellipsis")
                .font(.system(size: model.windowed ? 20 : 15, weight: model.windowed ? .regular : .semibold))
                .foregroundStyle(model.windowed ? Color.primary.opacity(0.75) : .white.opacity(0.85))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .overlay(alignment: .topTrailing) {
            if updates.available != nil {
                Circle().fill(.red).frame(width: 10, height: 10).allowsHitTesting(false)
            }
        }
        .help(updates.available.map { "Options: Skydeck \($0) is available" } ?? "Options")
    }

    /// A submenu with a tick on the current value.
    private func choice<T: Hashable & Identifiable & CaseIterable & RawRepresentable>(
        _ title: String, _ value: Binding<T>) -> some View where T.RawValue == String {
        Picker(title, selection: value) {
            ForEach(Array(T.allCases)) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.menu)
    }

    private func dragging(_ grid: Grid, items: [Slot], panel: Panel, height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named("launcher"))
            .onChanged { v in
                if onDock || model.previewing || model.prompt != nil { return }
                if dragged == nil || dragged?.landing == true {
                    if let id = model.openFolder {
                        guard let folder = model.folder(id) else { return }
                        let apps = folder.apps.filter { model.app($0) != nil }
                        guard let cell = panel.hit(v.startLocation, count: apps.count) else { return }
                        let i = panel.big ? cell : model.folderPage * LauncherModel.folderPageSize + cell
                        guard i < apps.count else { return }
                        if settings.sortBy == .name { return model.explainSorting() }
                        let c = panel.center(cell)
                        dragged = Dragged(slot: Slot(app: apps[i]), grab: CGSize(width: c.x - v.startLocation.x,
                                                                                 height: c.y - v.startLocation.y),
                                          center: c, folder: id)
                    } else if !searching, settings.sortBy == .name {
                        // Nothing to move, so nothing to select.
                        if grid.hit(v.startLocation, count: items.count) != nil { model.explainSorting() }
                        return
                    } else if !searching, let i = grid.hit(v.startLocation, count: items.count) {
                        let c = grid.center(i)
                        // Grabbing a selected app takes the whole selection along.
                        var group: [String] = []
                        if model.selection.contains(items[i].id) {
                            group = items.map(\.id).filter(model.selection.contains)
                        } else {
                            model.selection = []
                        }
                        dragged = Dragged(slot: items[i], grab: CGSize(width: c.x - v.startLocation.x,
                                                                        height: c.y - v.startLocation.y), center: c,
                                          group: group, places: places(of: group, in: items, grid: grid))
                    } else if searching {
                        if settings.browsing == .paged { drag = v.translation.width }
                        return
                    } else {
                        select(from: v.startLocation, to: v.location, grid: grid, items: items)
                        return
                    }
                }
                guard var d = dragged else { return }
                d.center = CGPoint(x: v.location.x + d.grab.width, y: v.location.y + d.grab.height)
                if d.folder != nil {
                    // Leaving the panel takes the app out and closes the folder; the drag goes on.
                    if !panel.frame.contains(v.location) {
                        model.removeFromOpenFolder(d.slot.id)
                        model.openFolder = nil
                        d.folder = nil
                        d.extracted = true
                    }
                    dragged = d
                    return
                }
                if handToDock(d, scale: grid.scale) { return }
                d.target = target(for: d.slot, at: v.location, grid: grid, items: items)
                dragged = d
                if settings.browsing == .scroll { scrollGrid(at: v.location.y, height: height, grid: grid) }
                else { turnPage(at: v.location.x, width: grid.width) }
            }
            .onEnded { v in
                turning?.cancel()
                turning = nil
                if onDock || model.prompt != nil { return }
                if let d = dragged, d.folder != nil, !d.landing {
                    putBack(d, panel: panel)
                } else if dragged == nil, model.openFolder != nil {
                    // Swiping the panel with the pointer turns the folder's pages.
                    if !panel.big, panel.frame.contains(v.startLocation), abs(v.translation.width) > 60 {
                        model.go(v.translation.width < 0 ? 1 : -1)
                    }
                } else if lasso != nil {
                    lasso = nil
                } else if let d = dragged, !d.landing {
                    drop(d, at: v.location, grid: grid, items: items)
                } else if drag != 0 {
                    let predicted = v.predictedEndTranslation.width
                    withAnimation(Metrics.pageSpring) {
                        drag = 0
                        if predicted < -grid.width / 4 { model.go(1) }
                        else if predicted > grid.width / 4 { model.go(-1) }
                    }
                }
            }
    }

    /// Near the Dock the icon is also drawn above it.
    private func lift(scale: CGFloat, height: CGFloat) {
        guard let d = dragged, !d.landing, settings.showDock, !model.windowed else { return DockDrag.shared.lower() }
        DockDrag.shared.lift(ZStack { followers(d, scale: scale); floating(d, scale: scale) },
                             visible: d.center.y + Metrics.cellH * scale > height - model.dockInset)
    }

    /// Over the Dock the drag becomes a system one. The grid layout stays as it was.
    private func handToDock(_ d: Dragged, scale: CGFloat) -> Bool {
        guard settings.showDock, !model.windowed, d.slot.folder == nil,
              DockDrag.pointerIsOnDock(inset: model.dockInset) else { return false }
        let urls = (d.group.isEmpty ? [d.slot.id] : d.group).compactMap { model.app($0)?.url }
        let ids = urls.map(\.path)
        // The icon is at the top of its cell, above the name.
        let offset = CGSize(width: d.grab.width,
                            height: d.grab.height - (Metrics.cellH - Metrics.icon) / 2 * scale * 1.08)
        guard DockDrag.shared.begin(urls, size: Metrics.icon * scale * 1.08, offset: offset, onEnd: { trashed in
            onDock = false
            if trashed { model.askToTrash(ids) }
        }) else { return false }
        onDock = true
        turning?.cancel()
        turning = nil
        dragged = nil
        if d.extracted { model.undo() }   // it only went through the grid on its way down
        return true
    }

    /// Finder-like rubber band: dragging from an empty spot selects the apps it touches.
    private func select(from a: CGPoint, to b: CGPoint, grid: Grid, items: [Slot]) {
        if lasso == nil {
            lassoBase = NSEvent.modifierFlags.contains(.command) ? model.selection : []
        }
        let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        lasso = rect
        let first = grid.page * grid.per
        var chosen = lassoBase
        for i in first..<max(first, min(first + grid.per, items.count)) where items[i].app != nil {
            let c = grid.center(i)
            let k = grid.scale
            let icon = CGRect(x: c.x - 52 * k, y: c.y - 61 * k, width: 104 * k, height: 104 * k)
            if rect.intersects(icon) { chosen.insert(items[i].id) }
        }
        model.selection = chosen
    }

    /// The sides of a cell move the dragged icon next to it, the middle makes a folder.
    private func target(for slot: Slot, at p: CGPoint, grid: Grid, items: [Slot]) -> (id: String, zone: DropZone)? {
        let i = min(grid.index(at: p), items.count - 1)
        guard i >= 0, items[i].id != slot.id, !(dragged?.group.contains(items[i].id) ?? false) else { return nil }
        if grid.index(at: p) >= items.count { return (items[i].id, .after) }
        let off = p.x - grid.center(i).x
        // A folder cannot go inside another icon: it is only moved.
        if abs(off) < 36 * grid.scale, slot.folder == nil { return (items[i].id, .onto) }
        return (items[i].id, off < 0 ? .before : .after)
    }

    private func drop(_ d: Dragged, at p: CGPoint, grid: Grid, items: [Slot]) {
        var d = d
        let id = d.slot.id
        let goal = target(for: d.slot, at: p, grid: grid, items: items)
        let before = model.slots
        defer { if d.extracted && model.slots != before { model.mergeUndo() } }
        if let goal {
            if d.group.count > 1 {
                if goal.zone == .onto { model.group(d.group, onto: goal.id) }
                else { model.move(d.group, next: goal.id, after: goal.zone == .after) }
                model.selection = []
            } else if goal.zone == .onto { model.combine(id, onto: goal.id) }
            else { model.move(id, next: goal.id, after: goal.zone == .after) }
        }
        // Where it ends up: its own new cell, or the folder that swallowed it.
        let index = model.slots.firstIndex { $0.id == id || $0.folder?.apps.contains(id) == true }
        d.target = nil
        d.landing = true
        dragged = d
        withAnimation(.spring(response: Metrics.landing, dampingFraction: 0.9)) {
            if let index, index / grid.per == grid.page { d.center = grid.center(index) }
            d.places = places(of: d.group, in: model.slots, grid: grid)
            d.gone = goal?.zone == .onto || index.map { $0 / grid.per != grid.page } ?? true
            dragged = d
        } completion: {
            if dragged?.landing == true && dragged?.slot.id == id { dragged = nil }
        }
    }

    /// Released inside the folder: the icon glides back to where it was.
    private func putBack(_ d: Dragged, panel: Panel) {
        var d = d
        let id = d.slot.id
        d.landing = true
        dragged = d
        let apps = d.folder.flatMap(model.folder)?.apps.filter { model.app($0) != nil } ?? []
        let index = apps.firstIndex(of: id) ?? 0
        let cell = panel.big ? index : index % LauncherModel.folderPageSize
        withAnimation(.spring(response: Metrics.landing, dampingFraction: 0.9)) {
            d.center = panel.center(cell)
            dragged = d
        } completion: {
            if dragged?.landing == true && dragged?.slot.id == id { dragged = nil }
        }
    }

    /// Holding a dragged icon near the screen edge turns the page.
    private func turnPage(at x: CGFloat, width: CGFloat) {
        let delta = x < 60 ? -1 : x > width - 60 ? 1 : 0
        guard delta != 0 else { turning?.cancel(); turning = nil; return }
        guard turning == nil else { return }
        turning = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(600))
                if !Task.isCancelled { model.go(delta) }
            }
        }
    }

    /// The same with the Scroll style: near the top or the bottom the grid moves.
    private func scrollGrid(at y: CGFloat, height: CGFloat, grid: Grid) {
        let edge: CGFloat = 70, bottom = height - (model.windowed ? 0 : model.dockInset)
        let delta: CGFloat = y < grid.header + edge ? -8 : y > bottom - edge ? 8 : 0
        guard delta != 0 else { turning?.cancel(); turning = nil; return }
        guard turning == nil else { return }
        let end = max(0, grid.top + CGFloat(grid.rows) * grid.stepY - bottom)
        turning = Task { @MainActor in
            while !Task.isCancelled {
                gridPosition.scrollTo(y: min(max(0, gridScroll + delta), end))
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    /// The cells of these apps on the page in view; a folder's cell for the apps inside it.
    private func places(of ids: [String], in items: [Slot], grid: Grid) -> [String: CGPoint] {
        var found: [String: CGPoint] = [:]
        for id in ids {
            if let i = items.firstIndex(where: { $0.id == id || $0.folder?.apps.contains(id) == true }),
               i / grid.per == grid.page { found[id] = grid.center(i) }
        }
        return found
    }

    /// The rest of a group gathers behind the dragged icon and trails it a little.
    private func followers(_ d: Dragged, scale: CGFloat) -> some View {
        ZStack {
            ForEach(Array(d.group.filter { $0 != d.slot.id }.enumerated()), id: \.element) { n, id in
                if let app = model.app(id) {
                    let place = d.places[id]
                    let side: CGFloat = n % 2 == 0 ? -1 : 1
                    Follower(app: app, start: place ?? d.center,
                             pose: d.landing
                                ? .init(center: place ?? d.center, angle: 0,
                                        scale: scale * (d.gone || place == nil ? 0.3 : 1),
                                        opacity: d.gone || place == nil ? 0 : 1)
                                : .init(center: CGPoint(x: d.center.x + side * 13, y: d.center.y - 9),
                                        angle: Double(side) * 8, scale: scale, opacity: n < 2 ? 1 : 0),
                             landing: d.landing)
                        .zIndex(-Double(n))
                }
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func floating(_ d: Dragged, scale: CGFloat) -> some View {
        Group {
            if let folder = d.slot.folder {
                FolderCell(model: model, folder: folder)
            } else if let path = d.slot.app, let app = model.app(path) {
                AppCell(app: app, isNew: model.isNew(app),
                        size: d.folder != nil && settings.bigFolders ? Panel.bigIcon : Metrics.icon)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !d.landing && d.group.count > 1 {
                Text("\(d.group.count)")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(minWidth: 26, minHeight: 26)
                    .background(.red, in: Capsule())
            }
        }
        .environment(\.cellScale, d.folder == nil ? scale : 1)
        .scaleEffect((d.folder == nil ? scale : 1) * (d.gone ? 0.3 : d.landing ? 1 : 1.08))
        .opacity(d.gone ? 0 : 1)
        .position(d.center)
        .allowsHitTesting(false)
    }

    private func pager(items: [Slot], pages: Int, grid: Grid) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(0..<pages, id: \.self) { p in
                Group {
                    if abs(p - model.page) <= 1 {
                        cells(Array(items[min(p * grid.per, items.count)..<min((p + 1) * grid.per, items.count)]),
                              onScreen: p == model.page, grid: grid)
                    } else {
                        Color.clear.frame(height: 1)
                    }
                }
                .frame(width: grid.width)
            }
        }
        .frame(width: grid.width, alignment: .leading)
        .offset(x: -CGFloat(model.page) * grid.width + drag)
        .animation(Metrics.pageSpring, value: model.page)
    }

    private func scroller(items: [Slot], grid: Grid, inset: CGFloat) -> some View {
        ScrollView(.vertical) {
            cells(items, onScreen: true, grid: grid)
                .frame(width: grid.width)
                .padding(.top, inset).padding(.bottom, 24 + model.dockInset)   // the last row stops above the Dock
        }
        .scrollIndicators(.never)
        .scrollPosition($gridPosition)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top }
            action: { _, y in gridScroll = y }
    }

    private func cells(_ slice: [Slot], onScreen: Bool, grid: Grid) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Metrics.cellW * grid.scale), spacing: Metrics.gapX * grid.scale),
                                 count: grid.cols),
                  spacing: Metrics.gapY * grid.scale) {
            ForEach(Array(slice.enumerated()), id: \.element.id) { index, slot in
                burst(flyIn(SlotCell(model: model, slot: slot,
                                     zone: dragged?.target?.id == slot.id ? dragged?.target?.zone : nil,
                                     // Dragging an app: folders show where it would go.
                                     lastPage: dragged.map { $0.slot.folder == nil } ?? false)
                                .modifier(Shrunk(scale: grid.scale)),
                            onScreen: onScreen, index: index, grid: grid),
                      onScreen: onScreen, index: index, grid: grid)
                    // Its floating copy stands for it while it moves.
                    .opacity(dragged.map { $0.slot.id == slot.id || $0.group.contains(slot.id) } == true ? 0 : 1)
                    // No removal effect: it would play at the place the icon just left.
                    .transition(.asymmetric(insertion: .scale(scale: 0.8).combined(with: .opacity),
                                            removal: .identity))
            }
        }
    }
}

/// An app of the dragged group. Its spring chases the pointer, so it always arrives a bit late.
private struct Follower: View {
    struct Pose: Equatable {
        var center: CGPoint
        var angle: Double, scale: CGFloat, opacity: Double
    }

    let app: AppItem
    let pose: Pose
    let landing: Bool
    @State private var shown: Pose

    init(app: AppItem, start: CGPoint, pose: Pose, landing: Bool) {
        self.app = app
        self.pose = pose
        self.landing = landing
        _shown = State(initialValue: Pose(center: start, angle: 0, scale: pose.scale, opacity: 1))
    }

    var body: some View {
        VStack(spacing: 2) {
            Image(nsImage: IconCache.icon(for: app))
                .resizable().frame(width: Metrics.icon, height: Metrics.icon)
            CellLabel(text: app.name, isNew: false)
                .opacity(landing ? 1 : 0)
        }
        .frame(width: Metrics.cellW, height: Metrics.cellH)
        .rotationEffect(.degrees(shown.angle))
        .scaleEffect(shown.scale)
        .opacity(shown.opacity)
        .position(shown.center)
        .onAppear { chase() }
        .onChange(of: pose) { chase() }
    }

    private func chase() {
        withAnimation(.spring(response: landing ? Metrics.landing : 0.3, dampingFraction: 0.9)) { shown = pose }
    }
}

private struct SlotCell: View {
    @ObservedObject var model: LauncherModel
    let slot: Slot
    let zone: DropZone?
    let lastPage: Bool
    @Environment(\.ink) private var ink

    var body: some View {
        content
            .background(alignment: .top) {
                if model.selection.contains(slot.id) {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(ink.opacity(0.22))
                        .frame(width: 126, height: 126)
                        .offset(y: -3)
                }
            }
            .scaleEffect(zone == .onto ? 1.12 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: zone)
            // The bar sits in the gap between the two icons.
            .overlay(alignment: zone == .after ? .trailing : .leading) {
                if zone == .before || zone == .after {
                    Capsule().fill(ink.opacity(0.8))
                        .frame(width: 4, height: 100)
                        .offset(x: (zone == .after ? 1 : -1) * Metrics.gapX / 2)
                        .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder private var content: some View {
        if let folder = slot.folder {
            FolderCell(model: model, folder: folder, lastPage: lastPage)
                .onTapGesture { model.openFolder = folder.id }
                .contextMenu {
                    Button("Open") { model.openFolder = folder.id }
                    Button("Rename") { model.renaming = true; model.openFolder = folder.id }
                    Divider()
                    Button("Ungroup") { model.ungroup(folder.id) }
                }
        } else if let path = slot.app, let app = model.app(path) {
            AppCell(app: app, isNew: model.isNew(app))
                .onTapGesture {
                    // Cmd+click selects, a plain click opens.
                    if NSEvent.modifierFlags.contains(.command) && model.query.isEmpty {
                        model.toggleSelection(slot.id)
                    } else {
                        model.launch(app)
                    }
                }
                .contextMenu { AppMenu(model: model, app: app) }
        }
    }
}

private struct CellLabel: View {
    let text: String
    var isNew = false
    @ObservedObject var settings = Settings.shared
    @Environment(\.ink) private var ink
    @Environment(\.cellScale) private var scale

    var body: some View {
        HStack(spacing: 5) {
            if isNew { Circle().fill(.cyan).frame(width: 9, height: 9) }
            Text(text)
                // Names shrink less than icons, or they could not be read.
                .font(.system(size: 13 * min(1 / scale, 1.35), weight: .medium))
                .foregroundStyle(ink)
                .lineLimit(1)
                .shadow(color: .black.opacity(ink == .white ? 0.4 : 0), radius: 2, y: 1)
        }
        // Into the gap at the sides of the cell.
        .frame(width: scale < 1 ? Metrics.cellW + Metrics.gapX - 14 : Metrics.cellW)
        .opacity(settings.showNames ? 1 : 0)
    }
}

private struct AppCell: View {
    let app: AppItem
    let isNew: Bool
    var size = Metrics.icon
    @State private var hover = false
    @ObservedObject var settings = Settings.shared

    var body: some View {
        VStack(spacing: 2) {
            IconView(app: app, size: size, live: settings.liveIcons)
                .scaleEffect(hover ? 1.06 : 1)
            CellLabel(text: app.name, isNew: isNew)
        }
        .frame(width: Metrics.cellW, height: size + Metrics.cellH - Metrics.icon)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
    }
}

private struct FolderCell: View {
    let model: LauncherModel
    let folder: Folder
    var lastPage = false
    @Environment(\.ink) private var ink

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: 25, style: .continuous)
        let pages = model.folderPages(folder)
        VStack(spacing: 2) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(0..<pages, id: \.self) { miniPage($0).frame(width: 97, alignment: .top) }
            }
            .frame(width: 97, alignment: .leading)
            .offset(x: lastPage ? -CGFloat(pages - 1) * 97 : 0)
            .animation(.spring(response: 0.4, dampingFraction: 0.86), value: lastPage)
            .padding(.top, 11)
            .frame(width: 97, height: 97, alignment: .top)
            .clipShape(tile)
            .background(ink.opacity(0.12), in: tile)
            .overlay(tile.strokeBorder(ink.opacity(0.18)))
            .frame(width: Metrics.icon, height: Metrics.icon)
            CellLabel(text: folder.name, isNew: folder.apps.contains { model.app($0).map(model.isNew) ?? false })
        }
        .frame(width: Metrics.cellW, height: Metrics.cellH)
        .contentShape(Rectangle())
    }

    private func miniPage(_ page: Int) -> some View {
        let size = LauncherModel.folderPageSize
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(25), spacing: 0), count: 3), spacing: 0) {
            ForEach(Array(folder.apps.dropFirst(page * size).prefix(size)), id: \.self) { path in
                if let app = model.app(path) {
                    Image(nsImage: IconCache.icon(for: app))
                        .resizable().frame(width: 25, height: 25)
                }
            }
        }
    }
}

private struct FolderView: View {
    @ObservedObject var model: LauncherModel
    let folder: Folder
    var hidden: String?     // the app being dragged
    let panel: Panel
    @Binding var scroll: CGFloat
    private var side: CGFloat { panel.frame.width }
    @Environment(\.ink) private var ink
    @FocusState private var naming: Bool

    var body: some View {
        ZStack {
            // Click outside closes.
            // The grid behind is blurred by LauncherView. No dimming here: it would stop below the
            // strip over the menu bar, which is a window of its own (MenuBarCover).
            Color.black.opacity(0.001)
                .onTapGesture { model.openFolder = nil }
            if panel.big {
                large.position(x: panel.frame.midX, y: panel.frame.midY)
            } else {
                paged
            }
        }
    }

    private var large: some View {
        let shape = RoundedRectangle(cornerRadius: 44, style: .continuous)
        return VStack(spacing: 0) {
            nameField(size: 24, weight: .semibold)
                .multilineTextAlignment(.center)
                .frame(width: side - 72, height: Panel.header)
            ScrollView(.vertical) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(Metrics.cellW), spacing: Panel.bigGapX),
                                         count: panel.cols),
                          spacing: Panel.bigGapY) {
                    ForEach(folder.apps.compactMap(model.app)) { cell($0, size: Panel.bigIcon) }
                }
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.never)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top }
                action: { _, y in scroll = y }
            .frame(width: side, height: panel.viewport.height)
            .padding(.bottom, 12)
        }
        .frame(width: side, height: panel.frame.height)
        .background(.black.opacity(0.2), in: shape)
        .contentShape(shape)
        .clipShape(shape)
        .glassEffect(.clear, in: shape)
    }

    private var paged: some View {
            HStack(spacing: 0) {
                ForEach(0..<model.folderPages(folder), id: \.self) { page($0) }
            }
            .frame(width: side, alignment: .leading)
            .offset(x: -CGFloat(model.folderPage) * side)
            .animation(Metrics.pageSpring, value: model.folderPage)
            .frame(width: side, height: Panel.smallHeight)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                PageDots(pages: model.folderPages(folder), page: $model.folderPage).padding(.bottom, 14)
            }
            .clipShape(RoundedRectangle(cornerRadius: 80, style: .continuous))
            .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 80, style: .continuous))
            // The name sits above the panel, aligned to its left side.
            .overlay(alignment: .topLeading) {
                nameField(size: 46, weight: .bold)
                    .frame(width: side - 90)
                    .padding(.leading, 45)
                    .offset(y: -74)
            }
            .offset(y: 11)
    }

    private func nameField(size: CGFloat, weight: Font.Weight) -> some View {
        TextField("Folder", text: Binding(
            get: { folder.name },
            set: { model.rename(folder.id, to: $0) }))
            .textFieldStyle(.plain)
            .focused($naming)
            .onAppear { if model.renaming { naming = true; model.renaming = false } }
            .font(.system(size: size, weight: weight))
            .foregroundStyle(ink)
    }

    private func cell(_ app: AppItem, size: CGFloat) -> some View {
        AppCell(app: app, isNew: model.isNew(app), size: size)
            .onTapGesture { model.launch(app) }
            .contextMenu { AppMenu(model: model, app: app) }
            .opacity(hidden == app.id ? 0 : 1)
    }

    private func page(_ index: Int) -> some View {
        let size = LauncherModel.folderPageSize
        let apps = Array(folder.apps.compactMap(model.app).dropFirst(index * size).prefix(size))
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(Metrics.cellW), spacing: Panel.smallGapX), count: 3),
                         spacing: Metrics.gapY) {
            ForEach(apps) { cell($0, size: Metrics.icon) }
        }
        .padding(.top, Panel.smallTop)
        .frame(width: side, height: Panel.smallHeight, alignment: .top)
    }
}
