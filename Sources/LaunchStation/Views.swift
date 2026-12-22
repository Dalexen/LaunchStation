import AppKit
import LaunchStationCore
import SwiftUI

/// Everything the launcher places on screen, worked out in one spot for drawing and hit testing.
struct LauncherMetrics: Equatable {
    var size: CGSize
    var grid: GridMetrics
    var icon: CGFloat
    var showsLabels: Bool

    init(size: CGSize, preferences: Preferences) {
        self.size = size
        let side = max(24, size.width * 0.06), top = max(76, size.height * 0.1), bottom = max(52, size.height * 0.07)
        let frame = CGRect(x: side, y: top, width: max(100, size.width - side * 2), height: max(100, size.height - top - bottom))
        grid = GridMetrics(frame: frame, columns: preferences.grid.columns, rows: preferences.grid.rows)
        showsLabels = !preferences.theme.largeIcons
        icon = grid.iconSize(large: preferences.theme.largeIcons)
    }

    /// Columns in an open folder: a little wider than square.
    static func folderColumns(_ count: Int) -> Int { Int((Double(count) * 1.4).squareRoot().rounded(.up)).clamped(3...6) }

    /// The open folder's panel and its grid. Icons shrink so any number of apps fits.
    func folder(count: Int) -> (panel: CGRect, grid: GridMetrics, icon: CGFloat) {
        let columns = Self.folderColumns(count), rows = max(1, (count + columns - 1) / columns)
        let title: CGFloat = 58, pad: CGFloat = 20
        let available = CGSize(width: size.width * 0.86 - pad * 2, height: size.height * 0.84 - title - pad)
        let width = min(max(grid.cell.width, 96), available.width / CGFloat(columns))
        let height = min(max(grid.cell.height, 96), available.height / CGFloat(rows))
        let content = CGSize(width: width * CGFloat(columns), height: height * CGFloat(rows))
        let panel = CGRect(x: (size.width - content.width) / 2 - pad, y: (size.height - content.height - title - pad) / 2,
                           width: content.width + pad * 2, height: content.height + title + pad)
        let inner = GridMetrics(frame: CGRect(x: panel.minX + pad, y: panel.minY + title, width: content.width, height: content.height),
                                columns: columns, rows: rows)
        return (panel, inner, inner.iconSize(large: !showsLabels))
    }
}

// MARK: - Root

/// The whole launcher: background, pages, open folder, dragged item and controls.
struct LauncherView: View {
    @Bindable var store: Store
    @State private var panStarted = false

    var body: some View {
        GeometryReader { proxy in
            let metrics = LauncherMetrics(size: proxy.size, preferences: store.preferences)
            ZStack {
                ZStack {
                    Backdrop(store: store).allowsHitTesting(false).accessibilityHidden(true)
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { store.backgroundTapped() }
                        .accessibilityHidden(true)
                    if store.isSearching {
                        SearchResults(store: store, metrics: metrics).transition(.opacity)
                    } else {
                        PageStrip(store: store, metrics: metrics)
                        .allowsHitTesting(store.openFolderID == nil && !store.isCustomizing)
                        .accessibilityHidden(store.openFolderID != nil || store.isCustomizing)
                    }
                    if let folder = store.openFolder {
                        FolderOverlay(store: store, metrics: metrics, folder: folder)
                            .id(folder.id)
                            .transition(.scale(scale: 0.86).combined(with: .opacity))
                    }
                    if let drag = store.drag {
                        ItemIcon(store: store, item: drag.item, size: metrics.icon * 1.1)
                            .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                            .position(drag.location)
                            .allowsHitTesting(false)
                    }
                }
                .simultaneousGesture(dragGesture(metrics))

                if store.openFolderID == nil { chrome(metrics) }
                if store.isCustomizing {
                    CustomizePanel(store: store)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .coordinateSpace(.named("launcher"))
        }
        .animation(.smooth(duration: 0.26), value: store.openFolderID)
        .animation(.smooth(duration: 0.26), value: store.isCustomizing)
        .animation(.smooth(duration: 0.26), value: store.isEditing)
        .animation(.smooth(duration: 0.18), value: store.isSearching)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    /// The search field, editing buttons and page dots.
    private func chrome(_ metrics: LauncherMetrics) -> some View {
        VStack {
            ZStack {
                SearchField(store: store).frame(width: min(300, metrics.size.width * 0.34))
                HStack { Spacer(); if store.isEditing { Toolbar(store: store).transition(.blurReplace) } }.padding(.trailing, 20)
            }
            .padding(.top, max(20, metrics.grid.frame.minY * 0.36))
            Spacer()
            if store.pageCount > 1, !store.isSearching, !store.isCustomizing {
                PageDots(store: store).padding(.bottom, 16)
            }
        }
    }

    // MARK: Dragging

    /// One gesture for the whole launcher. A gesture on the icon itself would end when the icon
    /// changes page or leaves its folder.
    private func dragGesture(_ metrics: LauncherMetrics) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("launcher"))
            .onChanged { value in
                if store.drag == nil && !panStarted {
                    guard !store.isSearching, !store.isCustomizing, !store.isRenaming else { return }
                    if let folder = store.openFolder {
                        let grid = metrics.folder(count: folder.apps.count).grid
                        guard store.isEditing, let slot = grid.slot(at: value.startLocation), folder.apps.indices.contains(slot) else { return }
                        store.beginDrag(.app(folder.apps[slot]), folderID: folder.id, at: value.location)
                    } else if store.isEditing, let slot = metrics.grid.slot(at: value.startLocation), store.layout.pages.indices.contains(store.page),
                              store.layout.pages[store.page].indices.contains(slot),
                              near(value.startLocation, metrics.grid.center(slot), metrics.icon * 0.75) {
                        store.beginDrag(store.layout.pages[store.page][slot], at: value.location)
                    } else {
                        panStarted = true
                        store.isPanning = true
                    }
                }
                if let drag = store.drag {
                    if let id = drag.folderID, let folder = store.openFolder, folder.id == id {
                        let area = metrics.folder(count: folder.apps.count)
                        store.dragOverFolder(at: value.location, grid: area.grid, panel: area.panel)
                    } else {
                        withAnimation(.smooth(duration: 0.25)) {
                            store.dragOverGrid(at: value.location, grid: metrics.grid, iconSize: metrics.icon, width: metrics.size.width)
                        }
                    }
                } else if panStarted {
                    store.pager.pull = resisted(-value.translation.width / metrics.size.width)
                }
            }
            .onEnded { value in
                if store.drag != nil {
                    withAnimation(.smooth(duration: 0.25)) { store.endDrag() }
                } else if panStarted {
                    store.finishSwipe(velocity: -value.velocity.width / metrics.size.width)
                }
                panStarted = false
                store.isPanning = false
            }
    }

    private func near(_ a: CGPoint, _ b: CGPoint, _ distance: CGFloat) -> Bool { hypot(a.x - b.x, a.y - b.y) < distance }

    private func resisted(_ pull: CGFloat) -> CGFloat { store.resisted(pull) }
}

extension Store {
    /// A click on nothing. It closes the launcher, but puts away an open folder or panel, or ends editing, first.
    func backgroundTapped() {
        guard !isPanning, Date.now.timeIntervalSince(lastDragEnd) > 0.15, clicks.allows(at: now) else { return }
        // Searching doesn't count: with only results in the way, a click beside them means leave.
        if isCustomizing || openFolderID != nil || isEditing { _ = stepBack() } else { backgroundClicked() }
    }

    /// What to ask `IconProvider` for to draw an app at a size.
    func iconRequest(_ id: String, size: CGFloat, scale: CGFloat, look: IconLook? = nil) -> IconRequest {
        // Sizes are rounded up so resizing a window reuses renders.
        IconRequest(path: id, stamp: apps[id]?.stamp ?? 0, look: look ?? self.look, pixels: Int((size * scale / 32).rounded(.up)) * 32,
                    art: apps[id].flatMap { packs.art(for: $0, pack: preferences.theme.packID) })
    }

    /// Renders the grid's icons ahead of time, so the launcher doesn't open with blanks.
    func prewarmIcons(for screen: CGSize, scale: CGFloat) async {
        let size = LauncherMetrics(size: screen, preferences: preferences).icon
        for id in layout.placedApps {
            if Task.isCancelled || isShown { return }
            _ = await IconProvider.shared.image(iconRequest(id, size: size, scale: scale))
        }
    }

    /// Pulls past the first or last page move less, like a stretched band.
    func resisted(_ pull: CGFloat) -> CGFloat {
        let atEdge = (pull < 0 && page == 0) || (pull > 0 && page >= pageCount - 1)
        return atEdge ? pull * 0.25 : max(-1, min(1, pull))
    }

    /// Turns the page if the swipe went far or fast enough, then lets it settle. Velocity is in pages per second.
    func finishSwipe(velocity: CGFloat) {
        let target = pager.pull + velocity * 0.18
        if target > 0.35 { turnPage(1) } else if target < -0.35 { turnPage(-1) }
        pager.settle()
    }
}

// MARK: - Items

/// An app or folder with its name, and everything you can do to it.
struct ItemView: View {
    let store: Store
    let item: LayoutItem
    let icon: CGFloat
    let cell: CGSize
    let showsLabel: Bool
    /// The page it is on, or nil in a folder or search.
    var page: Int?
    /// When a long press started editing, until the click that ends it has been ignored.
    @State private var longPressed: Date?

    private var title: String {
        switch item {
        case .app(let id): store.name(id)
        case .folder(let folder): folder.name
        }
    }

    /// Grid items are selected by item ID; search results and folder contents by app ID.
    private var isSelected: Bool {
        guard let selection = store.selection else { return false }
        if case .app(let id) = item, selection == id { return true }
        return selection == item.id
    }

    var body: some View {
        // A real button: tap, long-press and drag gestures on the same view block each other.
        Button(action: activate) { content }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(item.isFolder ? "Folder, \(item.appIDs.count) apps" : "")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityActions {
                if case .app(let id) = item, !store.layout.hidden.contains(id) { Button("Hide") { store.hide(id) } }
            }
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.6, maximumDistance: 4).onEnded { _ in
                guard !store.isSearching, !store.isEditing else { return }
                store.isEditing = true
                longPressed = .now
            })
            .contextMenu { menu }
            .overlay(alignment: .top) { hideBadge }
            .modifier(Jiggle(store: store, page: page, seed: item.id.hashValue))
            .opacity(store.drag?.item.id == item.id ? 0 : 1)
    }

    @ViewBuilder private var content: some View {
        let isTarget = store.dropTarget == item.id
        VStack(spacing: max(2, icon * 0.03)) {
            ItemIcon(store: store, item: item, size: icon)
                .background {
                    if isTarget {
                        RoundedRectangle(cornerRadius: icon * 0.26, style: .continuous).fill(.white.opacity(0.3))
                    }
                }
                .scaleEffect(isTarget ? 1.12 : 1)
            if showsLabel {
                Text(title)
                    .font(.system(size: min(13, max(10.5, icon * 0.14)), weight: .medium))
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: cell.width - 8)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(6)
        .background {
            if isSelected { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.2)) }
        }
        .contentShape(ItemShape(icon: icon, labelHeight: showsLabel ? 24 : 0))
    }

    @ViewBuilder private var hideBadge: some View {
        if store.isEditing, case .app(let id) = item {
            let size = max(20, icon * 0.27)
            Button { withAnimation { store.hide(id) } } label: {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: max(9, icon * 0.12), weight: .bold))
                    .frame(width: size, height: size)
                    .background(.black.opacity(0.65), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.35)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hide \(title)")
            .help("Hide \(title)")
            .offset(x: -icon * 0.38, y: 4)
        }
    }

    /// A click: opens the folder or app, unless it ended a long press or drag.
    private func activate() {
        // Letting go of a long press also presses the button.
        // Unless it turned into a drag, which releases without a press. Then this is a new click.
        if let pressed = longPressed {
            longPressed = nil
            if store.lastDragEnd < pressed { return }
        }
        // The page follows the pointer, so a swipe that starts on an app also ends on it.
        guard !store.isPanning, Date.now.timeIntervalSince(store.lastDragEnd) > 0.15, store.clicks.allows(at: store.now) else { return }
        switch item {
        case .folder(let folder): store.openFolderID = folder.id
        case .app(let id): if !store.isEditing { store.launch(id) }
        }
    }

    @ViewBuilder private var menu: some View {
        switch item {
        case .app(let id):
            Button("Open", systemImage: "arrow.up.forward.app") { store.launch(id) }
            Button("Show in Finder", systemImage: "folder") { store.reveal(id) }
            Divider()
            if store.layout.hidden.contains(id) {
                Button("Unhide", systemImage: "eye") { store.unhide(id) }
            } else {
                Button("Hide", systemImage: "eye.slash") { withAnimation { store.hide(id) } }
            }
        case .folder(let folder):
            Button("Open", systemImage: "folder") { store.openFolderID = folder.id }
            Button("Ungroup", systemImage: "square.grid.2x2") { withAnimation { store.ungroup(folder.id) } }
        }
    }
}

/// Where a click counts: on the icon, or on the strip its name is in. Not the empty space beside the icon.
struct ItemShape: Shape {
    let icon: CGFloat
    let labelHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(CGRect(x: rect.midX - icon / 2, y: rect.minY, width: icon, height: rect.height))
        // Wide enough for most names, but never so wide that two apps touch.
        let width = min(rect.width - 12, icon * 1.25)
        if labelHeight > 0, width > icon { path.addRect(CGRect(x: rect.midX - width / 2, y: rect.maxY - labelHeight, width: width, height: labelHeight)) }
        return path
    }
}

/// Driven by a clock, not a repeating animation, which could leave icons tilted when it stopped.
/// Icons share one clock that only runs while editing, so it costs nothing the rest of the time.
private struct Jiggle: ViewModifier {
    let store: Store
    let page: Int?
    let seed: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // The page is only looked at while editing, so turning it doesn't wake every icon.
        let isOn = store.isEditing && !reduceMotion && (page == nil || page == store.page)
        content.rotationEffect(.degrees(isOn ? 1.3 * sin(store.clock.time * 22 + Double(abs(seed % 100)) / 100 * 2 * .pi) : 0))
    }
}

/// The icon of an app or folder.
struct ItemIcon: View {
    let store: Store
    let item: LayoutItem
    let size: CGFloat

    var body: some View {
        switch item {
        case .app(let id): AppIcon(store: store, id: id, size: size)
        case .folder(let folder): FolderIcon(store: store, folder: folder, size: size)
        }
    }
}

/// An app's icon in the current look, drawn in the background.
struct AppIcon: View {
    let store: Store
    let id: String
    let size: CGFloat
    var look: IconLook?
    @Environment(\.displayScale) private var scale
    @State private var image: CGImage?

    var body: some View {
        let request = store.iconRequest(id, size: size, scale: scale, look: look)
        ZStack {
            // The previous image stays up until the next is ready, so changing theme doesn't flash.
            if let image = IconProvider.shared.cached(request) ?? IconProvider.shared.standIn(for: request) ?? image {
                Image(decorative: image, scale: scale).resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: size * 0.19, style: .continuous).fill(.white.opacity(0.1))
                    .frame(width: size * 0.81, height: size * 0.81)
            }
        }
        .frame(width: size, height: size)
        .task(id: request) {
            if let next = await IconProvider.shared.image(request), !Task.isCancelled { image = next }
        }
    }
}

/// A folder's tile, showing its first nine apps.
struct FolderIcon: View {
    let store: Store
    let folder: Folder
    let size: CGFloat

    var body: some View {
        // App artwork fills about 81% of its canvas, so the folder tile does too.
        let tile = size * 0.81, mini = tile * 0.29
        let shape = RoundedRectangle(cornerRadius: tile * 0.235, style: .continuous)
        shape.fill(.white.opacity(store.look.dark ? 0.14 : 0.26))
            .overlay(shape.strokeBorder(.white.opacity(0.22), lineWidth: 0.75))
            .overlay {
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<3, id: \.self) { column in
                                let index = row * 3 + column
                                if index < folder.apps.count {
                                    AppIcon(store: store, id: folder.apps[index], size: mini)
                                } else {
                                    Color.clear.frame(width: mini, height: mini)
                                }
                            }
                        }
                    }
                }
            }
            .frame(width: tile, height: tile)
            .frame(width: size, height: size)
    }
}

// MARK: - Folder

/// An open folder, with its name to edit.
private struct FolderOverlay: View {
    let store: Store
    let metrics: LauncherMetrics
    let folder: Folder
    @State private var name = ""
    @FocusState private var renaming: Bool

    var body: some View {
        let area = metrics.folder(count: folder.apps.count)
        ZStack {
            Color.clear.contentShape(Rectangle())
                .onTapGesture { store.openFolderID = nil }
                .accessibilityHidden(true)
            RoundedRectangle(cornerRadius: 36, style: .continuous).fill(.clear)
                .panelSurface(store.preferences.theme.look, radius: store.preferences.theme.look.folderRadius)
                .contentShape(Rectangle())
                .onTapGesture { renaming = false }
                .frame(width: area.panel.width, height: area.panel.height)
                .position(x: area.panel.midX, y: area.panel.midY)
            TextField("Folder Name", text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 22, weight: .semibold))
                .multilineTextAlignment(.center)
                .focused($renaming)
                .onSubmit { renaming = false }
                .frame(width: area.panel.width - 60)
                .position(x: area.panel.midX, y: area.panel.minY + 32)
            ZStack {
                ForEach(Array(folder.apps.enumerated()), id: \.element) { index, id in
                    ItemView(store: store, item: .app(id), icon: area.icon, cell: area.grid.cell, showsLabel: metrics.showsLabels)
                        .position(area.grid.center(index))
                }
            }
            .animation(.smooth(duration: 0.22), value: folder.apps)
        }
        .onAppear { name = folder.name }
        .onChange(of: renaming) { _, on in
            store.isRenaming = on
            if !on { save() }
        }
        .onDisappear { save(); store.isRenaming = false }
    }

    /// Saves the name, and shows the old one again if it was cleared.
    private func save() {
        store.rename(folder: folder.id, to: name)
        name = store.layout.folder(folder.id)?.name ?? name
    }
}

// MARK: - Search

/// The search field, which has the keyboard whenever the launcher is open.
private struct SearchField: View {
    @Bindable var store: Store
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.7))
            TextField("Search", text: $store.query)
                .textFieldStyle(.plain)
                .focused($focused)
                .accessibilityLabel("Search apps")
            if !store.query.isEmpty {
                Button { store.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.6)) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
            }
        }
        .font(.system(size: 14))
        .padding(.horizontal, 12)
        .frame(height: 34)
        .searchSurface(store.preferences.theme.look)
        .onAppear { focused = true }
        .onChange(of: store.isShown) { _, shown in if shown { focused = true } }
    }
}

/// Matching apps, best first.
private struct SearchResults: View {
    let store: Store
    let metrics: LauncherMetrics

    var body: some View {
        if store.results.isEmpty {
            ContentUnavailableView.search(text: store.query).allowsHitTesting(false)
        } else {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(metrics.grid.cell.width), spacing: 0), count: metrics.grid.columns), spacing: 0) {
                        ForEach(store.results) { app in
                            ItemView(store: store, item: .app(app.id), icon: metrics.icon, cell: metrics.grid.cell, showsLabel: metrics.showsLabels)
                                .opacity(store.layout.hidden.contains(app.id) ? 0.55 : 1)
                                .frame(width: metrics.grid.cell.width, height: metrics.grid.cell.height)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: metrics.grid.frame.height, alignment: .top)
                    .background { Color.clear.contentShape(Rectangle()).onTapGesture { store.backgroundTapped() } }
                }
                .scrollIndicators(.never)
                .frame(width: metrics.grid.frame.width, height: metrics.grid.frame.height)
                .position(x: metrics.grid.frame.midX, y: metrics.grid.frame.midY)
                .onChange(of: store.selection) { _, id in if let id { reader.scrollTo(id) } }
            }
        }
    }
}

// MARK: - Chrome

/// `chromeButton` for the More menu, which can't use the same glass button style.
private struct MenuChrome: ViewModifier {
    let look: Look

    func body(content: Content) -> some View {
        if look == .glass { content.buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule()) } else { content.buttonStyle(ClassicButton(look: look)) }
    }
}

/// Shown after holding down on an app.
private struct Toolbar: View {
    let store: Store

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: 8) {
                button("Customize Icons", "paintbrush") {
                    store.query = ""
                    store.isCustomizing.toggle()
                }
                Menu {
                    Button("Sort by Name") { withAnimation { store.sortByName() } }
                    Divider()
                    Button("Export Layout…") { store.exportLayout() }
                    Button("Import Layout…") { store.importLayout() }
                    Divider()
                    Button("Settings…") { store.onShowSettings() }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 42, height: 26).contentShape(Capsule())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .modifier(MenuChrome(look: store.preferences.theme.look))
                .fixedSize()
                .accessibilityLabel("More")
                Button("Done") {
                    store.isCustomizing = false
                    store.isEditing = false
                }
                .chromeButton(store.preferences.theme.look, prominent: true)
            }
        }
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 18, height: 18) }
            .chromeButton(store.preferences.theme.look)
            .help(title)
            .accessibilityLabel(title)
    }
}

/// One dot for each page.
private struct PageDots: View {
    let store: Store

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<store.pageCount, id: \.self) { index in
                Button { store.page = index } label: {
                    Circle().fill(.white.opacity(index == store.page ? 1 : 0.35))
                        .frame(width: 8, height: 8)
                        .frame(width: 20, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Page \(index + 1) of \(store.pageCount)")
                .accessibilityAddTraits(index == store.page ? .isSelected : [])
            }
        }
    }
}

// MARK: - Customize

/// The panel behind the paintbrush button.
struct CustomizePanel: View {
    @Bindable var store: Store

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Customize").font(.headline)
                Spacer()
                Button("Done") { store.isCustomizing = false }.chromeButton(store.preferences.theme.look)
            }
            ThemeControls(store: store)
        }
        .padding(20)
        .frame(width: 520)
        .panelSurface(store.preferences.theme.look, radius: store.preferences.theme.look == .linen ? 12 : 30, dark: true)
    }
}

/// The theme and icon style controls, shared by the launcher and the Settings window.
struct ThemeControls: View {
    @Bindable var store: Store

    private static let names: [IconStyle: String] = [.automatic: "Automatic", .light: "Default", .dark: "Dark", .clear: "Clear", .tinted: "Tinted"]

    private var sample: String {
        let preferred = ["/System/Applications/Photos.app", "/System/Applications/Notes.app"]
        return preferred.first { store.apps[$0] != nil } ?? store.apps.keys.min() ?? ""
    }

    var body: some View {
        let theme = store.preferences.theme
        VStack(spacing: 16) {
            LookPicker(store: store)
            PackPicker(store: store)
            HStack(spacing: 8) {
                ForEach(IconStyle.allCases, id: \.self) { style in
                    let selected = theme.style == style
                    Button { store.preferences.theme.style = style } label: {
                        VStack(spacing: 4) {
                            AppIcon(store: store, id: sample, size: 62, look: look(style)).id(style)
                            Text(Self.names[style]!).font(.system(size: 12, weight: selected ? .semibold : .regular))
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .background(selected ? AnyShapeStyle(.primary.opacity(0.16)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            if theme.style == .clear || theme.style == .tinted {
                Picker("Backdrop", selection: $store.preferences.theme.shade) {
                    Text("Automatic").tag(Shade.automatic)
                    Text("Light").tag(Shade.light)
                    Text("Dark").tag(Shade.dark)
                }
                .pickerStyle(.segmented)
            }
            if theme.style == .tinted {
                ColorSlider(label: "Hue", value: $store.preferences.theme.hue,
                            colors: stride(from: 0, through: 1, by: 0.125).map { Color(hue: $0, saturation: 0.85, brightness: 1) },
                            knob: Color(hue: theme.hue, saturation: 0.85, brightness: 1))
                ColorSlider(label: "Saturation", value: $store.preferences.theme.saturation,
                            colors: [0, 1].map { Color(hue: theme.hue, saturation: $0, brightness: theme.brightness) },
                            knob: Color(hue: theme.hue, saturation: theme.saturation, brightness: theme.brightness))
                ColorSlider(label: "Brightness", value: $store.preferences.theme.brightness,
                            colors: [0, 1].map { Color(hue: theme.hue, saturation: theme.saturation, brightness: $0) },
                            knob: Color(hue: theme.hue, saturation: theme.saturation, brightness: theme.brightness))
            }
            Toggle("Large icons without names", isOn: $store.preferences.theme.largeIcons)
                .toggleStyle(.switch)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The look a style would give, for its preview.
    private func look(_ style: IconStyle) -> IconLook {
        var theme = store.preferences.theme
        theme.style = style
        return IconLook(theme: theme, systemDark: store.systemDark)
    }
}

/// Chooses the icon pack. Hidden until there is one to choose; packs are added in Settings.
private struct PackPicker: View {
    @Bindable var store: Store

    var body: some View {
        let packs = store.packs.packs, chosen = store.preferences.theme.pack
        // The themes can bring packs of their own, but none come with the app at the moment.
        let matched = store.packs.pack(store.preferences.theme.look.packID), themed = Look.allCases.contains { store.packs.pack($0.packID) != nil }
        if !packs.isEmpty {
            Picker("Icons", selection: Binding {
                !themed && chosen == IconTheme.appIcons ? IconTheme.matchTheme : chosen
            } set: { store.preferences.theme.pack = $0 }) {
                if themed { Text("Match Theme (\(matched?.pack.name ?? "App Icons"))").tag(IconTheme.matchTheme) }
                Text("App Icons").tag(themed ? IconTheme.appIcons : IconTheme.matchTheme)
                Section("Icon Packs") {
                    ForEach(packs) { Text($0.pack.name).tag($0.id) }
                    // Keeps the menu from going blank when the chosen pack has been removed.
                    if chosen != IconTheme.matchTheme, chosen != IconTheme.appIcons, store.packs.pack(chosen) == nil {
                        Text("Missing pack").tag(chosen)
                    }
                }
            }
            .pickerStyle(.menu)
        }
    }
}

/// A slider drawn over the colors it chooses from.
private struct ColorSlider: View {
    let label: String
    @Binding var value: Double
    let colors: [Color]
    let knob: Color

    var body: some View {
        GeometryReader { proxy in
            let travel = max(1, proxy.size.width - 26)
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)).frame(height: 18)
                Circle().fill(knob).overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .frame(width: 26, height: 26)
                    .offset(x: value * travel)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value = Double(($0.location.x - 13) / travel).clamped(0...1) })
        }
        .frame(height: 26)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { value = (value + ($0 == .increment ? 0.05 : -0.05)).clamped(0...1) }
    }
}
