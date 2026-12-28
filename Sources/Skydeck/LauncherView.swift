import SwiftUI

private enum Metrics {
    static let icon: CGFloat = 120
    static let cellW: CGFloat = 130
    static let cellH: CGFloat = 138
    static let gapX: CGFloat = 61
    static let gapY: CGFloat = 32
    static let gridTop: CGFloat = 62 + 36 + 16   // search field and the space around it
    static let landing: Double = 0.35
    static let pageSpring = Animation.spring(response: 0.45, dampingFraction: 0.86)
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
    var per: Int { cols * rows }
    private var stepX: CGFloat { Metrics.cellW + Metrics.gapX }
    private var stepY: CGFloat { Metrics.cellH + Metrics.gapY }
    private var left: CGFloat { (width - CGFloat(cols) * stepX + Metrics.gapX) / 2 }

    func center(_ index: Int) -> CGPoint {
        let i = index - page * per
        return CGPoint(x: left + CGFloat(i % cols) * stepX + Metrics.cellW / 2,
                       y: Metrics.gridTop + CGFloat(i / cols) * stepY + Metrics.cellH / 2)
    }

    /// The nearest cell of the page to a point, as an index into all the items.
    func index(at p: CGPoint) -> Int {
        let col = Int(((p.x - left - Metrics.cellW / 2) / stepX).rounded())
        let row = Int(((p.y - Metrics.gridTop - Metrics.cellH / 2) / stepY).rounded())
        return page * per + min(max(row, 0), rows - 1) * cols + min(max(col, 0), cols - 1)
    }

    /// The icon under the pointer, if the point is really on one.
    func hit(_ p: CGPoint, count: Int) -> Int? {
        let i = index(at: p)
        guard i < count else { return nil }
        let c = center(i)
        return abs(p.x - c.x) <= Metrics.cellW / 2 && abs(p.y - c.y) <= Metrics.cellH / 2 ? i : nil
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
    @State private var folderScroll: CGFloat = 0   // of the large folder panel
    @State private var lassoBase: Set<String> = []
    @State private var turning: Task<Void, Never>?

    private var searching: Bool { !model.query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let cols = min(7, max(3, Int((w - 160) / (Metrics.cellW + Metrics.gapX))))
            // n rows take n cells and n - 1 gaps, hence the + gapY.
            let rows = min(5, max(2, Int((h - 200 - model.dockInset + Metrics.gapY) / (Metrics.cellH + Metrics.gapY))))
            let per = cols * rows
            // While searching show every matching app, also those inside folders.
            let items = searching ? model.filtered.map { Slot(app: $0.id) } : model.slots
            let pages = max(1, Int(ceil(Double(items.count) / Double(per))))

            ZStack {
                Color.black.opacity(settings.dimBackground ? 0.3 : 0.001)
                    .onTapGesture {
                        if model.selection.isEmpty { model.close() } else { model.selection = [] }
                    }
                VStack(spacing: 0) {
                    ZStack {
                        searchField
                        gear.offset(x: 166)
                    }
                    .opacity(model.openFolder == nil ? 1 : 0)
                    .padding(.top, 62)
                    pager(items: items, pages: pages, per: per, cols: cols, rows: rows, w: w)
                        .padding(.top, 16)   // part of Metrics.gridTop
                    Spacer(minLength: 12)
                    dots(pages: pages)
                        .opacity(model.openFolder == nil ? 1 : 0)
                        .padding(.bottom, 47 + model.dockInset)
                }
                .blur(radius: model.openFolder == nil ? 0 : 22)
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
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
                if let dragged {
                    followers(dragged)
                    floating(dragged)
                }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.86), value: model.openFolder)
            .contentShape(Rectangle())
            // One gesture for the whole screen: it survives a page turn, a cell would not.
            .gesture(dragging(Grid(cols: cols, rows: rows, page: model.page, width: w), items: items,
                              panel: folderPanel(geo.size)))
            .coordinateSpace(.named("launcher"))
            .background { Backdrop(model: model, size: geo.size) }
            .onAppear { model.setPageCount(pages) }
            .onChange(of: pages) { _, n in model.setPageCount(n) }
            .onChange(of: model.shown) { _, s in
                if s { focused = true } else { dragged = nil; lasso = nil; model.selection = []; turning?.cancel() }
            }
            .onChange(of: model.openFolder) { _, f in folderScroll = 0; if f == nil { focused = true } }
        }
    }

    private func folderPanel(_ screen: CGSize) -> Panel {
        var panel = Panel(screen: screen, big: settings.bigFolders, dockInset: model.dockInset)
        panel.scroll = folderScroll
        return panel
    }

    /// Fly-in: every icon starts pushed out from the centre of the grid and lands
    /// later the farther it is, so the middle ones arrive first.
    /// Only the icons move: background and search stay put.
    private func flyIn(_ cell: some View, onScreen: Bool, index: Int, cols: Int, rows: Int) -> some View {
        let col = CGFloat(index % cols) - CGFloat(cols - 1) / 2
        let row = CGFloat(index / cols) - CGFloat(rows - 1) / 2
        let x = col * (Metrics.cellW + Metrics.gapX), y = row * (Metrics.cellH + Metrics.gapY)
        let farX = CGFloat(cols - 1) / 2 * (Metrics.cellW + Metrics.gapX)
        let farY = CGFloat(rows - 1) / 2 * (Metrics.cellH + Metrics.gapY)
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
    private func burst(_ cell: some View, onScreen: Bool, index: Int, cols: Int, rows: Int) -> some View {
        let col = CGFloat(index % cols) - CGFloat(cols - 1) / 2
        let row = CGFloat(index / cols) - CGFloat(rows - 1) / 2
        let grow = onScreen ? 1.2 * model.spread : 0
        return cell
            .scaleEffect(1 + grow)
            .offset(x: col * (Metrics.cellW + Metrics.gapX) * grow, y: row * (Metrics.cellH + Metrics.gapY) * grow)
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

    private var gear: some View {
        Button { model.onSettings() } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .overlay(alignment: .topTrailing) {
            if updates.available != nil {
                Circle().fill(.red).frame(width: 10, height: 10).allowsHitTesting(false)
            }
        }
        .help(updates.available.map { "Settings: Skydeck \($0) is available" } ?? "Settings")
    }

    private func dragging(_ grid: Grid, items: [Slot], panel: Panel) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named("launcher"))
            .onChanged { v in
                if onDock { return }
                if dragged == nil || dragged?.landing == true {
                    if let id = model.openFolder {
                        guard let folder = model.folder(id) else { return }
                        let apps = folder.apps.filter { model.app($0) != nil }
                        guard let cell = panel.hit(v.startLocation, count: apps.count) else { return }
                        let i = panel.big ? cell : model.folderPage * LauncherModel.folderPageSize + cell
                        guard i < apps.count else { return }
                        let c = panel.center(cell)
                        dragged = Dragged(slot: Slot(app: apps[i]), grab: CGSize(width: c.x - v.startLocation.x,
                                                                                 height: c.y - v.startLocation.y),
                                          center: c, folder: id)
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
                        drag = v.translation.width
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
                if handToDock(d) { return }
                d.target = target(for: d.slot, at: v.location, grid: grid, items: items)
                dragged = d
                turnPage(at: v.location.x, width: grid.width)
            }
            .onEnded { v in
                turning?.cancel()
                turning = nil
                if onDock { return }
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

    /// Over the Dock the drag becomes a system one. The grid layout stays as it was.
    private func handToDock(_ d: Dragged) -> Bool {
        guard settings.showDock, d.slot.folder == nil,
              DockDrag.pointerIsOnDock(inset: model.dockInset) else { return false }
        let urls = (d.group.isEmpty ? [d.slot.id] : d.group).compactMap { model.app($0)?.url }
        guard DockDrag.shared.begin(urls, onEnd: { onDock = false }) else { return false }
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
            let icon = CGRect(x: c.x - 52, y: c.y - 61, width: 104, height: 104)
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
        if abs(off) < 36, slot.folder == nil { return (items[i].id, .onto) }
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
    private func followers(_ d: Dragged) -> some View {
        ZStack {
            ForEach(Array(d.group.filter { $0 != d.slot.id }.enumerated()), id: \.element) { n, id in
                if let app = model.app(id) {
                    let place = d.places[id]
                    let side: CGFloat = n % 2 == 0 ? -1 : 1
                    Follower(app: app, start: place ?? d.center,
                             pose: d.landing
                                ? .init(center: place ?? d.center, angle: 0,
                                        scale: d.gone || place == nil ? 0.3 : 1,
                                        opacity: d.gone || place == nil ? 0 : 1)
                                : .init(center: CGPoint(x: d.center.x + side * 13, y: d.center.y - 9),
                                        angle: Double(side) * 8, scale: 1, opacity: n < 2 ? 1 : 0),
                             landing: d.landing)
                        .zIndex(-Double(n))
                }
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func floating(_ d: Dragged) -> some View {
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
        .scaleEffect(d.gone ? 0.3 : d.landing ? 1 : 1.08)
        .opacity(d.gone ? 0 : 1)
        .position(d.center)
        .allowsHitTesting(false)
    }

    private func pager(items: [Slot], pages: Int, per: Int, cols: Int, rows: Int, w: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(0..<pages, id: \.self) { p in
                Group {
                    if abs(p - model.page) <= 1 {
                        let slice = Array(items[min(p * per, items.count)..<min((p + 1) * per, items.count)])
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Metrics.cellW), spacing: Metrics.gapX),
                                                 count: cols),
                                  spacing: Metrics.gapY) {
                            ForEach(Array(slice.enumerated()), id: \.element.id) { index, slot in
                                burst(flyIn(SlotCell(model: model, slot: slot,
                                               zone: dragged?.target?.id == slot.id ? dragged?.target?.zone : nil,
                                               // Dragging an app: folders show where it would go.
                                               lastPage: dragged.map { $0.slot.folder == nil } ?? false),
                                      onScreen: p == model.page, index: index, cols: cols, rows: rows),
                                      onScreen: p == model.page, index: index, cols: cols, rows: rows)
                                    // Its floating copy stands for it while it moves.
                                    .opacity(dragged.map { $0.slot.id == slot.id || $0.group.contains(slot.id) } == true ? 0 : 1)
                                    // No removal effect: it would play at the place the icon just left.
                                    .transition(.asymmetric(insertion: .scale(scale: 0.8).combined(with: .opacity),
                                                            removal: .identity))
                            }
                        }
                    } else {
                        Color.clear.frame(height: 1)
                    }
                }
                .frame(width: w)
            }
        }
        .frame(width: w, alignment: .leading)
        .offset(x: -CGFloat(model.page) * w + drag)
        .animation(Metrics.pageSpring, value: model.page)
    }

    private func dots(pages: Int) -> some View {
        HStack(spacing: 12) {
            ForEach(0..<pages, id: \.self) { i in
                Circle()
                    .fill(.white.opacity(i == model.page ? 0.95 : 0.35))
                    .frame(width: 8, height: 8)
                    .onTapGesture { model.page = i }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .opacity(pages > 1 ? 1 : 0)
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
        _shown = State(initialValue: Pose(center: start, angle: 0, scale: 1, opacity: 1))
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

    var body: some View {
        content
            .background(alignment: .top) {
                if model.selection.contains(slot.id) {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(.white.opacity(0.22))
                        .frame(width: 126, height: 126)
                        .offset(y: -3)
                }
            }
            .scaleEffect(zone == .onto ? 1.12 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: zone)
            // The bar sits in the gap between the two icons.
            .overlay(alignment: zone == .after ? .trailing : .leading) {
                if zone == .before || zone == .after {
                    Capsule().fill(.white.opacity(0.8))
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
        }
    }
}

private struct CellLabel: View {
    let text: String
    var isNew = false
    @ObservedObject var settings = Settings.shared

    var body: some View {
        HStack(spacing: 5) {
            if isNew { Circle().fill(.cyan).frame(width: 9, height: 9) }
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
        }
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
            .background(.white.opacity(0.12), in: tile)
            .overlay(tile.strokeBorder(.white.opacity(0.18)))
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
    @FocusState private var naming: Bool

    var body: some View {
        ZStack {
            // Click outside closes.
            // The grid behind is blurred by LauncherView, this only dims it a little.
            Color.black.opacity(0.08)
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
            .overlay(alignment: .bottom) { dots.padding(.bottom, 14) }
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
            .foregroundStyle(.white)
    }

    private func cell(_ app: AppItem, size: CGFloat) -> some View {
        AppCell(app: app, isNew: model.isNew(app), size: size)
            .onTapGesture { model.launch(app) }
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

    private var dots: some View {
        let pages = model.folderPages(folder)
        return HStack(spacing: 12) {
            ForEach(0..<pages, id: \.self) { i in
                Circle()
                    .fill(.white.opacity(i == model.folderPage ? 0.95 : 0.35))
                    .frame(width: 8, height: 8)
                    .onTapGesture { model.folderPage = i }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .opacity(pages > 1 ? 1 : 0)
    }
}
