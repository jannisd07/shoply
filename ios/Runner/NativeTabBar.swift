import Flutter
import UIKit

/// Registers the `shoply/tab_bar` platform view: the real system tab bar
/// (`UITabBar`) at the bottom of the app shell.
///
/// On iOS 26 a standalone `UITabBar` draws the floating Liquid Glass capsule,
/// the selection lens that flows between tabs and follows a finger dragged
/// across them, SF Symbols and VoiceOver on its own; the large content viewer
/// is added here. Flutter only says which tabs exist and which one is
/// selected. Only used on iOS 26+, but the file compiles for iOS 15.
///
/// Layout: the view sits at the very bottom of the screen. The bar is pinned
/// to the bottom of the view at the height `sizeThatFits` gives for the
/// view's width (it includes the home indicator area). Above the bar the view
/// keeps `NativeTabBarView.lensHeadroom` points free: while a finger presses,
/// the capsule grows and the lens lifts out of it.
///
/// Contract with Dart (`lib/presentation/widgets/design/native_tab_bar.dart`):
/// - creation params and `update`: `items` (list of maps with `title`,
///   `symbol`, `selectedSymbol`, `accessibilityId`), `selectedIndex`, `tint`
///   (ARGB int), `style` (`light`/`dark`), `covered` (bool, default false;
///   true while Flutter content lies over the capsule, see `PinnedTabBar`).
/// - `metrics` (call): returns the last metrics map, `{}` until measured.
/// - native → Dart `didSelect` (int): the person tapped a tab, also the one
///   that is already selected (Dart then goes to that tab's root).
/// - native → Dart `metrics` (map, all values doubles, in the coordinates
///   of the view at the reported `height`, so they hold even while Flutter
///   still gives the view its estimated height):
///   - `height`: the total height Flutter should give the view
///     (`barHeight` + `lensHeadroom`),
///   - `width`: the view's width,
///   - `barHeight`: the bar's own height,
///   - `platterLeft`, `platterTop`, `platterRight`, `platterBottom`: the
///     visible glass capsule, or the bar's whole rect (`0`…`width`,
///     `lensHeadroom`…`lensHeadroom + barHeight`) when `platterFallback`
///     is set,
///   - `platterFallback`: `1.0` when the platter values are the bar's rect
///     instead of the capsule, else `0.0`,
///   - `safeBottom`: the view's bottom safe area inset (home indicator).
///   The capsule is the largest visible subview of the bar (private UIKit
///   hierarchy), so it is checked before use: at least 44 pt high, no
///   higher than the bar, at least 44 pt wide per tab and inside the bar's
///   bounds (0.5 pt tolerance each). Dart hit-tests only the platter
///   rect, so when the capsule is implausible (the lens, a shadow, Reduce
///   Transparency, another iOS version) or still missing after a few layout
///   passes, the whole bar becomes the hit area and no tap on a tab falls
///   through to Flutter.
///   The capsule is always the resting one, never the grown one during a
///   press, so padding derived from it does not jump. Measured again only
///   when the view's size, the bar's height, the safe area, the number of
///   tabs, the text size, bold text or the horizontal size class changed;
///   sent only when the values differ from the last ones sent.
final class NativeTabBarFactory: NSObject, FlutterPlatformViewFactory {
    private let messenger: FlutterBinaryMessenger

    init(messenger: FlutterBinaryMessenger) {
        self.messenger = messenger
        super.init()
    }

    func create(
        withFrame frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?
    ) -> FlutterPlatformView {
        return NativeTabBarView(
            frame: frame,
            viewId: viewId,
            args: args as? [String: Any] ?? [:],
            messenger: messenger
        )
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        return FlutterStandardMessageCodec.sharedInstance()
    }
}

/// Container that tells its owner when its layout changed. Safe area and
/// trait changes (Dynamic Type, bold text) lead to a new layout pass.
private final class TabBarContainer: UIView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        setNeedsLayout()
    }
}

/// `UITabBar` that asks its container to lay out again when its own safe
/// area changes: `sizeThatFits` only includes the home indicator area once
/// the bar actually sits at the bottom of the screen.
private final class PinnedTabBar: UITabBar {
    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        superview?.setNeedsLayout()
    }

    /// Flutter wraps every platform view in a touch interceptor whose
    /// `FlutterDelayingGestureRecognizer` holds the touches (and every
    /// recognizer inside the view) until Dart's gesture arena answers over
    /// the platform channel. A short tap can end before that answer, above
    /// all the first one after launch, and the iOS 27 tab bar then drops it
    /// (simulator 27.0: first tap after launch lost 3 of 3 with the delay,
    /// 3 of 3 arrived without it). While nothing in Flutter lies over the
    /// capsule, Dart takes every touch on it anyway (`EagerGestureRecognizer`),
    /// so the delay buys nothing and is off. While Flutter content covers
    /// the capsule (`covered`: a route, a dialog, an overlay entry) it is on
    /// again: Flutter decides each touch, and a touch meant for that content
    /// never reaches the bar, while one Flutter gives to the bar still does.
    /// Flutter 3.47 has the supported way (`doNotBlockGesture`); until then
    /// the private classes are matched by name, and without them nothing
    /// changes.
    var flutterDecides = false {
        didSet {
            if flutterDecides != oldValue { applyTouchDelay() }
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        applyTouchDelay()
        #if DEBUG
        if flutterTouchDelay().isEmpty {
            NSLog("⚠️ [TabBar] Flutter's delaying recognizer not found, taps may lag")
        }
        #endif
    }

    private func applyTouchDelay() {
        flutterTouchDelay().forEach { $0.isEnabled = flutterDecides }
    }

    /// The delaying recognizer of Flutter's interceptor around this view
    /// (the container's superview), never anything further up.
    private func flutterTouchDelay() -> [UIGestureRecognizer] {
        var view = superview
        while let current = view {
            if NSStringFromClass(type(of: current)).hasSuffix("TouchInterceptingView") {
                return (current.gestureRecognizers ?? []).filter {
                    NSStringFromClass(type(of: $0)).hasSuffix("DelayingGestureRecognizer")
                }
            }
            view = current.superview
        }
        return []
    }
}

/// Everything the resting capsule geometry depends on. Metrics are measured
/// again only when one of these changes, so a press (the capsule grows under
/// the finger) never reaches Dart.
private struct MetricsInputs: Equatable {
    let width: CGFloat
    let height: CGFloat
    let barHeight: CGFloat
    let safeBottom: CGFloat
    let itemCount: Int
    let contentSize: UIContentSizeCategory
    let legibilityWeight: UILegibilityWeight
    let horizontalSizeClass: UIUserInterfaceSizeClass
}

final class NativeTabBarView: NSObject, FlutterPlatformView, UITabBarDelegate {
    /// Room above the capsule for the lifted lens while pressing; mirrored in
    /// Dart as `NativeTabBar.lensHeadroom`.
    static let lensHeadroom: CGFloat = 14

    private let container: TabBarContainer
    private let bar = PinnedTabBar()
    private let channel: FlutterMethodChannel
    private var itemSpecs: [[String: Any]] = []
    private var selectedIndex = 0
    /// Width the items were laid out for. Flutter creates the view with a
    /// zero frame; items set then keep empty labels until they are selected
    /// once (seen on iOS 26.0), so they are (re)built once the bar is pinned
    /// at a known width.
    private var itemsWidth: CGFloat = 0
    /// Inputs of the last finished measurement (capsule or the bar's rect as
    /// fallback); nil until one finished.
    private var metricsInputs: MetricsInputs?
    private var lastMetrics: [String: Double] = [:]
    private var platterRetries = 0
    #if DEBUG
    /// The fallback is logged once per view, not on every new measurement.
    private var loggedPlatterFallback = false
    #endif

    init(
        frame: CGRect,
        viewId: Int64,
        args: [String: Any],
        messenger: FlutterBinaryMessenger
    ) {
        container = TabBarContainer(frame: frame)
        channel = FlutterMethodChannel(
            name: "shoply/tab_bar/\(viewId)",
            binaryMessenger: messenger
        )
        super.init()

        container.backgroundColor = .clear
        bar.delegate = self
        container.addSubview(bar)

        apply(args, animated: false)

        container.onLayout = { [weak self] in self?.layoutChanged() }
        channel.setMethodCallHandler { [weak self] call, result in
            self?.handle(call, result: result)
        }
    }

    deinit {
        channel.setMethodCallHandler(nil)
    }

    func view() -> UIView { container }

    // MARK: - Dart → native

    private func handle(_ call: FlutterMethodCall, result: FlutterResult) {
        switch call.method {
        case "update":
            apply(call.arguments as? [String: Any] ?? [:], animated: true)
            result(nil)
        case "metrics":
            result(lastMetrics)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func apply(_ args: [String: Any], animated: Bool) {
        if let style = args["style"] as? String {
            container.overrideUserInterfaceStyle =
                style == "dark" ? .dark : (style == "light" ? .light : .unspecified)
        }
        if let tint = args["tint"] as? Int {
            bar.tintColor = UIColor(argb: tint)
        }
        if let index = args["selectedIndex"] as? Int {
            selectedIndex = index
        }
        if let covered = args["covered"] as? Bool {
            // Flutter content over the capsule: Flutter decides each touch
            // again (`PinnedTabBar.flutterDecides`), and VoiceOver skips the
            // bar like the rest of what lies underneath.
            bar.flutterDecides = covered
            bar.accessibilityElementsHidden = covered
        }
        if let specs = args["items"] as? [[String: Any]],
           !Self.sameItems(specs, itemSpecs) {
            itemSpecs = specs
            buildItems(animated: animated)
        }
        select(selectedIndex)
        container.setNeedsLayout()
    }

    private func buildItems(animated: Bool) {
        // The bar's own width: it only gets one once it is pinned in a layout
        // pass, which then builds the items.
        let width = bar.bounds.width
        guard width > 0 else { return }
        itemsWidth = width
        let items = itemSpecs.enumerated().map { index, spec in
            Self.makeItem(spec, tag: index)
        }
        bar.setItems(items, animated: animated && bar.items != nil)
        select(selectedIndex)
        ensureLargeContentViewer()
    }

    private func select(_ index: Int) {
        guard let items = bar.items, items.indices.contains(index) else { return }
        if bar.selectedItem !== items[index] {
            bar.selectedItem = items[index]
        }
    }

    /// A standalone `UITabBar` may not get the large content viewer (long
    /// press at accessibility text sizes shows the tab's title and symbol
    /// big). Added once, unless one is there already.
    private func ensureLargeContentViewer() {
        let present = bar.interactions.contains { $0 is UILargeContentViewerInteraction }
        if !present {
            bar.addInteraction(UILargeContentViewerInteraction(delegate: nil))
        }
    }

    private func layoutChanged() {
        let width = container.bounds.width
        guard width > 0 else { return }
        var fit = pinBar(width: width)
        if abs(width - itemsWidth) > 0.5 {
            // After pinning, so the bar already has its width.
            buildItems(animated: false)
            fit = pinBar(width: width)
        }
        updateMetrics(fit: fit)
    }

    /// Pins the bar to the bottom of the container at the height it wants for
    /// `width`. Only assigns a frame that differs, so being called from the
    /// container's `layoutSubviews` cannot loop.
    private func pinBar(width: CGFloat) -> CGSize {
        let fit = bar.sizeThatFits(
            CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        )
        let target = CGRect(
            x: 0,
            y: container.bounds.height - fit.height,
            width: width,
            height: fit.height
        )
        if !Self.nearlyEqual(bar.frame, target) {
            bar.frame = target
        }
        return fit
    }

    private static func makeItem(_ spec: [String: Any], tag: Int) -> UITabBarItem {
        let title = spec["title"] as? String
        let symbol = spec["symbol"] as? String ?? "circle"
        let selected = spec["selectedSymbol"] as? String ?? symbol
        let item = UITabBarItem(
            title: title,
            image: UIImage(systemName: symbol),
            selectedImage: UIImage(systemName: selected)
        )
        item.tag = tag
        if let id = spec["accessibilityId"] as? String {
            item.accessibilityIdentifier = id
        }
        return item
    }

    private static func sameItems(_ a: [[String: Any]], _ b: [[String: Any]]) -> Bool {
        guard a.count == b.count else { return false }
        for (x, y) in zip(a, b) {
            if (x["title"] as? String) != (y["title"] as? String) { return false }
            if (x["symbol"] as? String) != (y["symbol"] as? String) { return false }
            if (x["selectedSymbol"] as? String) != (y["selectedSymbol"] as? String) {
                return false
            }
            // Only set when the items are built, so a change of just the id
            // must rebuild them too.
            if (x["accessibilityId"] as? String) != (y["accessibilityId"] as? String) {
                return false
            }
        }
        return true
    }

    private static func nearlyEqual(_ a: CGRect, _ b: CGRect) -> Bool {
        let tolerance: CGFloat = 0.01
        return abs(a.minX - b.minX) < tolerance
            && abs(a.minY - b.minY) < tolerance
            && abs(a.width - b.width) < tolerance
            && abs(a.height - b.height) < tolerance
    }

    // MARK: - Native → Dart

    func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
        // UIKit calls this on every tap, also on the tab that is already
        // selected; Dart relies on that to go back to the tab's root.
        selectedIndex = item.tag
        channel.invokeMethod("didSelect", arguments: item.tag)
    }

    /// Measures the resting capsule if an input changed and sends the
    /// metrics when they differ from the last ones sent. Without a plausible
    /// capsule it retries a few layout passes, then reports the bar's own
    /// rect instead.
    private func updateMetrics(fit: CGSize) {
        let traits = container.traitCollection
        let inputs = MetricsInputs(
            width: container.bounds.width,
            height: container.bounds.height,
            barHeight: fit.height,
            safeBottom: container.safeAreaInsets.bottom,
            itemCount: bar.items?.count ?? 0,
            contentSize: traits.preferredContentSizeCategory,
            legibilityWeight: traits.legibilityWeight,
            horizontalSizeClass: traits.horizontalSizeClass
        )
        guard inputs != metricsInputs else { return }

        bar.layoutIfNeeded()
        var resting = Self.restingPlatterRect(in: bar)
        if let rect = resting, !Self.isPlausiblePlatter(
            rect, in: bar.bounds, tabs: bar.items?.count ?? 0
        ) {
            resting = nil
        }
        if resting == nil && scheduleRetry() {
            // Not laid out yet, or only part of it (an implausible rect can
            // be a capsule still being built): inputs stay uncached, the next
            // pass measures again.
            return
        }
        // Found, or the retries are used up: cache the inputs either way, so
        // the fallback is sent once and later passes with the same inputs
        // stop here instead of measuring again.
        platterRetries = 0
        metricsInputs = inputs
        let usedFallback = resting == nil
        #if DEBUG
        if usedFallback && !loggedPlatterFallback {
            loggedPlatterFallback = true
            NSLog("⚠️ [TabBar] capsule not plausible/not found, using the bar's rect")
        }
        #endif

        // In the view at its reported height (bar at the bottom, headroom
        // above), not in the container: on the first pass the container still
        // has the height Dart estimated, and Dart reads the capsule against
        // `height`. The fallback is the bar's own bounds through the same
        // conversion (x 0…width, y lensHeadroom…lensHeadroom + barHeight),
        // so the whole bar is the hit area and every value comes from UIKit.
        let platter = (resting ?? bar.bounds).offsetBy(
            dx: bar.frame.minX - bar.bounds.minX,
            dy: Self.lensHeadroom - bar.bounds.minY
        )
        let metrics: [String: Double] = [
            "height": Double(fit.height + Self.lensHeadroom),
            "width": Double(container.bounds.width),
            "barHeight": Double(fit.height),
            "platterLeft": Double(platter.minX),
            "platterTop": Double(platter.minY),
            "platterRight": Double(platter.maxX),
            "platterBottom": Double(platter.maxY),
            "platterFallback": usedFallback ? 1.0 : 0.0,
            "safeBottom": Double(container.safeAreaInsets.bottom),
        ]
        guard metrics != lastMetrics else { return }
        lastMetrics = metrics
        channel.invokeMethod("metrics", arguments: metrics)
    }

    /// Asks for one more layout pass when no plausible capsule was found yet.
    /// A few times at most, so a bar without a capsule cannot keep the run
    /// loop busy; returns false once they are used up (the caller then falls
    /// back to the bar's rect).
    private func scheduleRetry() -> Bool {
        guard platterRetries < 3 else { return false }
        platterRetries += 1
        DispatchQueue.main.async { [weak self] in
            self?.container.setNeedsLayout()
        }
        return true
    }

    /// Whether `rect` (in the bar's coordinates) can be the resting capsule.
    /// It is found by size in a private hierarchy, so on another iOS version
    /// or with Reduce Transparency the largest subview may be something else
    /// (the lens, a shadow). The capsule holds every tab: at least a touch
    /// target high, no higher than the bar, at least a touch target wide per
    /// tab (not a share of the bar: on an iPad in regular width the capsule
    /// sits centred and is far narrower than half the bar) and inside it.
    /// 0.5 pt tolerance for rounding to pixels.
    private static func isPlausiblePlatter(
        _ rect: CGRect, in bounds: CGRect, tabs: Int
    ) -> Bool {
        let tolerance: CGFloat = 0.5
        let minWidth = CGFloat(max(tabs, 1)) * 44
        return rect.height >= 44 - tolerance
            && rect.height <= bounds.height + tolerance
            && rect.width >= minWidth - tolerance
            && bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(rect)
    }

    /// The visible glass capsule at rest, in the bar's coordinates: the
    /// largest visible subview. Built from `bounds.size` and `center` rather
    /// than `frame`, so a transform on the capsule (it grows while a finger
    /// presses) does not leak in. Public view properties only.
    private static func restingPlatterRect(in bar: UITabBar) -> CGRect? {
        var best: CGRect?
        for sub in bar.subviews where !sub.isHidden && sub.alpha > 0.01 {
            let size = sub.bounds.size
            guard size.width > 0, size.height > 0 else { continue }
            if let current = best, current.width * current.height >= size.width * size.height {
                continue
            }
            let center = sub.center
            best = CGRect(
                x: center.x - size.width / 2,
                y: center.y - size.height / 2,
                width: size.width,
                height: size.height
            )
        }
        return best
    }
}

private extension UIColor {
    convenience init(argb: Int) {
        let a = CGFloat((argb >> 24) & 0xFF) / 255
        let r = CGFloat((argb >> 16) & 0xFF) / 255
        let g = CGFloat((argb >> 8) & 0xFF) / 255
        let b = CGFloat(argb & 0xFF) / 255
        self.init(red: r, green: g, blue: b, alpha: a)
    }
}
