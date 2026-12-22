import AppKit
import SwiftUI

/// Holds the pages side by side, and slides and zooms them with Core Animation.
///
/// Each page is its own view, kept as a finished picture while nothing on it changes. Moving pictures is
/// work for the graphics chip in macOS's render server, so it stays smooth even while the app or the Mac is busy.
struct PageStrip: NSViewRepresentable {
    let store: Store
    let metrics: LauncherMetrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> PageStripView { PageStripView(store: store, metrics: metrics) }
    func updateNSView(_ view: PageStripView, context: Context) {
        view.reduceMotion = reduceMotion
        view.metrics = metrics
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PageStripView, context: Context) -> CGSize? { metrics.size }
}

extension NSView {
    /// Runs an update now and whenever something it read changes, for as long as the view exists, without involving SwiftUI.
    fileprivate func observe(_ update: @escaping @MainActor () -> Void) {
        withObservationTracking(update) { [weak self] in
            // Called just before the change, and a swipe's end changes two values. Wait for both.
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.observe(update) } }
        }
    }
}

/// The theme's background, which fades in and out with the launcher. Core Animation does the fading, because
/// SwiftUI would redraw the whole window for every frame of it.
struct Backdrop: NSViewRepresentable {
    let store: Store

    func makeNSView(context: Context) -> NSView {
        let view = NSHostingView(rootView: BackdropContent(store: store))
        view.sizingOptions = []
        view.safeAreaRegions = []
        view.wantsLayer = true
        view.alphaValue = 0
        view.observe { [weak view, store] in
            guard let view, view.alphaValue != (store.isShown ? 1 : 0) else { return }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = view.layer?.presentation()?.opacity ?? Float(view.alphaValue)
            fade.toValue = store.isShown ? 1 : 0
            fade.duration = store.isShown ? 0.3 : 0.16
            view.alphaValue = store.isShown ? 1 : 0
            view.layer?.add(fade, forKey: "fade")
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

private struct BackdropContent: View {
    let store: Store
    var body: some View {
        let look = store.preferences.theme.look
        if look == .linen { LinenBackground() } else { Color.black.opacity(look.dimming) }
    }
}

/// A view whose content runs from the top, like SwiftUI's.
private final class FlippedView: NSView { override var isFlipped: Bool { true } }

/// `stage` zooms and fades. Inside it, `strip` slides. Inside that are the pages.
final class PageStripView: NSView {
    private let store: Store
    private let stage = FlippedView(), strip = FlippedView()
    private var pages: [NSHostingView<PageView>] = []
    var reduceMotion = false
    var metrics: LauncherMetrics {
        didSet {
            guard metrics != oldValue else { return }
            for (index, page) in pages.enumerated() { page.rootView = PageView(store: store, metrics: metrics, index: index) }
            arrange()
            slide(animated: false)
        }
    }

    override var isFlipped: Bool { true }

    init(store: Store, metrics: LauncherMetrics) {
        self.store = store
        self.metrics = metrics
        super.init(frame: CGRect(origin: .zero, size: metrics.size))
        wantsLayer = true
        for view in [stage, strip] { view.wantsLayer = true }
        addSubview(stage)
        stage.addSubview(strip)
        stage.alphaValue = 0
        store.isSliding = { [weak self] in self?.isSliding ?? false }
        observe { [weak self] in self?.arrange(); self?.slide(animated: true) }
        observe { [weak self] in self?.keepPictures() }
        observe { [weak self] in self?.dim() }
        observe { [weak self] in self?.zoom() }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Makes the change at once, without Core Animation's usual fade.
    private func instantly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    // MARK: Pages

    /// Adds or removes pages to match the layout, and puts each in its place.
    private func arrange() {
        let count = store.pageCount, size = metrics.size
        instantly {
            while pages.count > count { pages.removeLast().removeFromSuperview() }
            while pages.count < count {
                let page = NSHostingView(rootView: PageView(store: store, metrics: metrics, index: pages.count))
                page.sizingOptions = []
                page.safeAreaRegions = []
                strip.addSubview(page)
                pages.append(page)
            }
            stage.frame = CGRect(origin: .zero, size: size)
            strip.setFrameSize(CGSize(width: size.width * CGFloat(count), height: size.height))
            for (index, page) in pages.enumerated() {
                let frame = CGRect(x: CGFloat(index) * size.width, y: 0, width: size.width, height: size.height)
                if page.frame != frame { page.frame = frame }
            }
        }
        keepPictures()
    }

    /// Pages are drawn afresh for each frame while icons jiggle or move, and kept as pictures otherwise.
    private func keepPictures() {
        let still = !store.isEditing && store.drag == nil, scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        for page in pages {
            guard let layer = page.layer, layer.shouldRasterize != still || layer.rasterizationScale != scale else { continue }
            layer.rasterizationScale = scale
            layer.shouldRasterize = still
        }
    }

    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); keepPictures() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); keepPictures() }

    // MARK: Sliding

    private var page = 0

    /// Puts the strip where the current page and swipe say, gliding there after a page turn.
    private func slide(animated: Bool) {
        let x = -(CGFloat(store.page) + store.pager.pull) * metrics.size.width
        let turned = page != store.page || store.pager.isSettling
        page = store.page
        let distance = strip.frame.minX - x
        guard distance != 0 else { return }
        instantly { strip.setFrameOrigin(CGPoint(x: x, y: 0)) }
        guard animated, turned, store.isShown, !reduceMotion, let layer = strip.layer else { return }
        // Added on top of the new position, so a swipe can take over halfway without a jump.
        let glide = CASpringAnimation(perceptualDuration: 0.36, bounce: 0.05)
        glide.keyPath = "position.x"
        glide.isAdditive = true
        glide.fromValue = distance
        glide.toValue = 0
        glide.duration = glide.settlingDuration
        glide.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        layer.add(glide, forKey: nil)
    }

    /// True while what is on screen is noticeably away from where it will end up.
    private var isSliding: Bool {
        guard let layer = strip.layer, let shown = layer.presentation() else { return false }
        return abs(shown.position.x - layer.position.x) > 12
    }

    // MARK: Folders

    /// Fades the pages behind an open folder.
    private func dim() {
        let alpha: CGFloat = store.openFolderID == nil ? 1 : 0.3
        guard strip.alphaValue != alpha else { return }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.22; strip.animator().alphaValue = alpha }
    }

    // MARK: Zooming

    private var wasShown = false

    /// Icons come in from beyond the screen's corners and settle into the grid, as Launchpad's did,
    /// and go back out the same way.
    private func zoom() {
        guard store.isShown != wasShown, let layer = stage.layer else { return }
        wasShown = store.isShown
        layer.removeAllAnimations()
        instantly { stage.alphaValue = wasShown ? 1 : 0 }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = wasShown ? 0 : 1
        fade.toValue = wasShown ? 1 : 0
        fade.duration = wasShown ? 0.28 : 0.17
        layer.add(fade, forKey: "fade")
        guard !reduceMotion else { return }
        let scale: CABasicAnimation
        if wasShown {
            let spring = CASpringAnimation(perceptualDuration: 0.42, bounce: 0)
            spring.duration = spring.settlingDuration
            scale = spring
        } else {
            scale = CABasicAnimation()
            scale.duration = 0.17
            scale.timingFunction = CAMediaTimingFunction(name: .easeIn)
        }
        scale.keyPath = "transform"
        scale.fromValue = wasShown ? centered(1.6, layer) : CATransform3DIdentity
        scale.toValue = wasShown ? CATransform3DIdentity : centered(1.25, layer)
        scale.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        layer.add(scale, forKey: "zoom")
    }

    /// Scales about the middle. AppKit anchors a view's layer at its corner.
    private func centered(_ scale: CGFloat, _ layer: CALayer) -> CATransform3D {
        let x = layer.bounds.width * (0.5 - layer.anchorPoint.x), y = layer.bounds.height * (0.5 - layer.anchorPoint.y)
        return CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(x, y, 0), scale, scale, 1), -x, -y, 0)
    }
}

/// One page of the grid. A click between the icons closes the launcher.
struct PageView: View {
    let store: Store
    let metrics: LauncherMetrics
    let index: Int

    var body: some View {
        let pages = store.shown.pages, items = pages.indices.contains(index) ? pages[index] : []
        ZStack {
            Color.clear.contentShape(Rectangle()).onTapGesture { store.backgroundTapped() }.accessibilityHidden(true)
            ForEach(Array(items.enumerated()), id: \.element.id) { slot, item in
                ItemView(store: store, item: item, icon: metrics.icon, cell: metrics.grid.cell, showsLabel: metrics.showsLabels, page: index)
                    .position(metrics.grid.center(slot))
            }
        }
        .animation(.smooth(duration: 0.25), value: items)
        .modifier(HiddenUnlessCurrent(store: store, index: index))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

/// Keeps VoiceOver on the page in view. Apart from the page, so turning it doesn't redo every icon.
private struct HiddenUnlessCurrent: ViewModifier {
    let store: Store
    let index: Int
    func body(content: Content) -> some View { content.accessibilityHidden(index != store.page) }
}
