import AppKit
import SwiftUI

/// Holds the pages side by side and slides them with Core Animation. The slide runs in macOS's
/// render server, so it stays smooth even while the app or the Mac is busy.
struct PageStrip: NSViewRepresentable {
    let store: Store
    let metrics: LauncherMetrics

    func makeNSView(context: Context) -> PageStripView { PageStripView(store: store, metrics: metrics) }
    func updateNSView(_ view: PageStripView, context: Context) { view.metrics = metrics }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PageStripView, context: Context) -> CGSize? { metrics.size }
}

/// Moves one hosting view that holds every page.
final class PageStripView: NSView {
    private let store: Store
    private let host: NSHostingView<Pages>
    var metrics: LauncherMetrics {
        didSet {
            guard metrics != oldValue else { return }
            host.rootView = Pages(store: store, metrics: metrics)
            place(animated: false)
        }
    }

    override var isFlipped: Bool { true }

    init(store: Store, metrics: LauncherMetrics) {
        self.store = store
        self.metrics = metrics
        host = NSHostingView(rootView: Pages(store: store, metrics: metrics))
        super.init(frame: CGRect(origin: .zero, size: metrics.size))
        wantsLayer = true
        host.sizingOptions = []
        host.safeAreaRegions = []
        addSubview(host)
        track()
    }

    required init?(coder: NSCoder) { fatalError() }

    private var page = 0

    /// Follows the page number and the swipe directly, without involving SwiftUI.
    private func track() {
        withObservationTracking { place(animated: true) } onChange: { [weak self] in
            // Called just before the change, and a swipe's end changes two values. Wait for both.
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.track() } }
        }
    }

    /// Puts the strip where the current page and swipe say, sliding there after a page turn.
    private func place(animated: Bool) {
        let width = metrics.size.width
        let target = CGRect(x: -(CGFloat(store.page) + store.pager.pull) * width, y: 0,
                            width: CGFloat(store.pageCount) * width, height: metrics.size.height)
        let turned = page != store.page || store.pager.isSettling
        page = store.page
        guard host.frame != target else { return }
        let distance = host.frame.minX - target.minX
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.frame = target
        CATransaction.commit()
        guard animated, turned, store.isShown, let layer = host.layer else { return }
        // Added on top of the new position, so a swipe can take over halfway without a jump.
        let slide = CASpringAnimation(perceptualDuration: 0.4, bounce: 0.08)
        slide.keyPath = "position.x"
        slide.isAdditive = true
        slide.fromValue = distance
        slide.toValue = 0
        slide.duration = slide.settlingDuration
        slide.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        layer.add(slide, forKey: nil)
    }
}

/// All pages, each as wide as the launcher.
struct Pages: View {
    let store: Store
    let metrics: LauncherMetrics

    var body: some View {
        let pages = store.shown.pages, folderOpen = store.openFolderID != nil
        HStack(spacing: 0) {
            ForEach(Array(pages.enumerated()), id: \.offset) { index, items in
                PageView(store: store, metrics: metrics, items: items, isCurrent: index == store.page)
                    .frame(width: metrics.size.width, height: metrics.size.height)
                    .modifier(Zoom(isOut: index == store.page && (store.opening == .waiting || !store.isShown), isClosing: !store.isShown))
                    .blur(radius: folderOpen ? 14 : 0)
                    .opacity(folderOpen ? 0.45 : 1)
                    .accessibilityHidden(index != store.page)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.smooth(duration: 0.26), value: folderOpen)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}
