import TunnelCore
import UIKit

/// PTLab 3.39 (the owner's log: each time the servers' panel opened, the connect button stood still for a tenth of a
/// second): the panel was built, filled, laid out and drawn from nothing between the tap and its first frame, and
/// taken apart again as it closed. There is one panel now. Closed, it waits here as it was made, and opens with
/// only what has changed meanwhile shown anew. The first one, and what a waiting one has still to catch up with, is
/// got ready while Home stands still, a piece per turn of the run loop.
final class ServersPanel: NSObject {
    static let shared = ServersPanel()

    /// It waits for its next opening.
    private var ready: MinimalServersViewController?
    /// While this is what the screen shows and nothing on it moves, there is time.
    weak var home: MinimalHomeViewController? {
        didSet { if let window = home?.viewIfLoaded?.window { self.window = window } }
    }

    /// All that the closed panel shows stands here: in the app's window, under everything, hidden. As a view comes into a
    /// window and as it leaves it, iOS goes over every one in it, and the panel has close to a thousand: that came
    /// between the tap and the sheet's first frame. From one place in the window to another they go as one.
    private let wings = UIView()
    private weak var window: UIWindow?
    /// Where the sheet stood when it was last open.
    private var place = CGRect.zero
    /// Goes up with all that a panel is made from once and for all (the theme, the accent, the font, the language, the
    /// layout, the size of the text): one made before that does not come back.
    private(set) var look = 0
    /// iOS is short of memory: nothing waits until the app is opened next.
    private var spare = true
    private var looking = false
    private var tries = 0
    /// Done since the last opening: whatever goes on changing meanwhile, there is an end to it.
    private var pieces = 0

    override private init() {
        super.init()
        wings.isHidden = true
        wings.isUserInteractionEnabled = false
        wings.accessibilityElementsHidden = true
        // Drawn in the colours it is to be shown in: iOS has its own shades of them for a sheet.
        if #available(iOS 17.0, *) { wings.traitOverrides.userInterfaceLevel = .elevated }
        Prefs.appearanceChanged.observe(self) { [weak self] in self?.renew() }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(renew), name: UIContentSizeCategory.didChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(shortOfMemory), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        center.addObserver(self, selector: #selector(asleep), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(active), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// The theme the panel is to be shown in, where the app follows the system's.
    var style: UIUserInterfaceStyle { home?.viewIfLoaded?.traitCollection.userInterfaceStyle ?? .unspecified }

    /// The panel is open.
    func opened(_ sheet: UIView) {
        guard let window = sheet.window else { return }
        self.window = window
        place = sheet.convert(sheet.bounds, to: window)
    }

    /// What a panel shows goes to the wings, or is there already: in the theme and as large as it is to be shown.
    /// False: there is no window yet.
    @discardableResult
    func stand(_ stage: UIView) -> Bool {
        guard let window else { return false }
        #if LAB
        if !hasWings { return false }
        #endif
        if wings.superview !== window { window.insertSubview(wings, at: 0) }
        let screen = window.bounds, top = window.safeAreaInsets.top
        // As large as iOS makes a sheet: there it takes its own size.
        let frame = place.maxY == screen.maxY && place.width == screen.width ? place : CGRect(x: 0, y: top, width: screen.width, height: screen.height - top)
        if wings.frame != frame { wings.frame = frame }
        if wings.overrideUserInterfaceStyle != style { wings.overrideUserInterfaceStyle = style }
        guard stage.superview !== wings else { return true }
        for other in wings.subviews { other.removeFromSuperview() }
        UIView.performWithoutAnimation {
            stage.frame = wings.bounds
            wings.addSubview(stage)
        }
        return true
    }

    /// The panel, to be shown.
    func take() -> MinimalServersViewController {
        let panel = ready ?? MinimalServersViewController()
        ready = nil
        pieces = 0
        return panel
    }

    /// It has been closed.
    func put(back panel: MinimalServersViewController, again: Int = 3) {
        guard spare, ready == nil, panel.look == look else {
            panel.leave()
            return
        }
        guard panel.park() else {
            // iOS may still have something to do with it. Shown again already, it comes here once more by itself.
            guard again > 0, panel.presentingViewController == nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.put(back: panel, again: again - 1) }
            return
        }
        ready = panel
        wake()
    }

    /// Something that a panel on no screen shows has changed.
    func outOfDate(_ panel: MinimalServersViewController) {
        panel.startAgain()
        if panel === ready { wake() }
    }

    @objc private func renew() {
        // To another theme a panel goes over by itself, as every view does. And iOS draws the app in both of them each
        // time it goes to the background.
        guard !Prefs.onlyTheme else {
            ready?.startAgain()
            wake()
            return
        }
        look += 1
        drop()
        wake()
    }

    @objc private func shortOfMemory() {
        spare = false
        drop()
    }

    private func drop() {
        ready?.leave()
        ready = nil
    }

    /// What was drawn takes many times what the views themselves do. In the background it is given up: the less an app
    /// holds there, the longer iOS leaves it alone. It is drawn again, as all the rest, once the app is back.
    @objc private func asleep() { ready?.giveUpPictures() }

    @objc private func active() {
        spare = true
        wake()
    }

    #if LAB
    /// For `LabFilm`: the panel that waits, and whether there is nothing left to do for it.
    var waiting: MinimalServersViewController? { ready }
    var isReady: Bool { ready != nil && !looking }
    /// To the background and back.
    func labSleep() {
        asleep()
        active()
    }
    /// Whether the next panel is in the app's window while it is closed.
    func labWings(_ on: Bool) {
        hasWings = on
        drop()
        wake()
    }
    private var hasWings = true
    /// Nothing waits from now on.
    func labDrop() {
        spare = false
        drop()
    }
    #endif

    // MARK: Ahead

    /// Something has come to rest. From then on it is tried for some twenty seconds, and no longer: nothing goes on
    /// by itself for ever.
    func wake(after pause: TimeInterval = 0.4) {
        tries = 0
        guard spare, home != nil, !looking else { return }
        looking = true
        look(after: pause)
    }

    private func look(after time: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in self?.piece() }
    }

    private func piece() {
        guard spare, let home, pieces < 1500, UIApplication.shared.applicationState == .active else {
            looking = false
            return
        }
        // What the panel shows stands still as well.
        guard home.isCalm, !App.shared.latency.progress.value.running, App.shared.refreshing.value.isEmpty else {
            tries += 1
            looking = tries < 20
            if looking { look(after: min(1.5, 0.15 * Double(tries))) }
            return
        }
        let panel = ready ?? MinimalServersViewController()
        ready = panel
        pieces += 1
        if panel.getReady() { look(after: 0.012) } else { looking = false }
    }
}

/// PTLab 3.39: what is on no screen is drawn by hand. Its layers keep what they are given, and the screen has only to
/// show it.
final class DrawnAhead {
    private var layers: [CALayer]

    init(_ view: UIView) { layers = [view.layer] }

    /// As much of it as goes unnoticed. False: all of it is drawn.
    func next(for time: CFTimeInterval = 0.002) -> Bool {
        let end = CACurrentMediaTime() + time
        while let layer = layers.popLast() {
            layer.displayIfNeeded()
            for part in layer.sublayers ?? [] where !part.isHidden { layers.append(part) }
            if CACurrentMediaTime() > end { return true }
        }
        return false
    }

    /// The texts give up their pictures, and are to be drawn again.
    static func undo(_ view: UIView) {
        if view is UILabel {
            for layer in [view.layer] + (view.layer.sublayers ?? []) { layer.contents = nil }
            view.setNeedsDisplay()
        }
        for part in view.subviews { undo(part) }
    }
}

extension UIView {
    /// All of it at once, hidden itself or not (`DrawnAhead`).
    func drawNow() {
        layoutIfNeeded()
        _ = DrawnAhead(self).next(for: .infinity)
    }
}
