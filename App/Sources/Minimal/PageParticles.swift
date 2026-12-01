import UIKit

/// PTLab 2.60 (the owner, a wish since the first release): going from Home to
/// analytics, Home's buttons and icons fall apart into small particles that fly up,
/// and analytics gathers from particles coming from below; the other way, analytics
/// falls apart downwards and Home gathers from above.
///
/// While a page moves, both pages are hidden and a picture of each, cut into small
/// squares, stands over the screen. Every square has its own animation; they all
/// hang on one layer whose clock is stopped and set from the page's position, so the
/// finger runs them forwards and back and the main thread only moves one number.
///
/// 2.63 (the owner: both pages again; «ragged outlines, pixels missing»): a square is
/// kept if any point in it is drawn (thin strokes were lost when only three points were
/// looked at); squares are whole points, on the pixel grid, drawn without smoothing (no
/// seams); at rest each page shows as one whole picture, the squares only once it moves.
/// The page being left is cut at once; the other on the next frame (they used to be
/// made in one frame, a hitch at the start).
final class PageParticles {
    static let key = "pt.lab.pageParticles"

    static var enabled: Bool {
        #if LAB
        UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key)
        #else
        false
        #endif
    }

    private let overlay = UIView()
    private let clock = CALayer()
    /// Each page whole, shown at rest (0: Home, 1: analytics).
    private var wholes: [CALayer?] = [nil, nil]
    private weak var top: UIView?
    private weak var bottom: UIView?
    private var progress: CGFloat = 0
    private var finished = false

    /// `top`, `bottom`: the two pages (Home over analytics), each a screen tall;
    /// `from`: the page standing as the move begins.
    init?(in host: UIView, above: UIView, top: UIView, bottom: UIView, from: Int) {
        let size = host.bounds.size
        guard size.width > 0, size.height > 0 else { return nil }
        let leaving = from == 0 ? top : bottom
        let arriving = from == 0 ? bottom : top
        guard let picture = Self.picture(of: leaving, onScreen: true) else { return nil }
        self.top = top
        self.bottom = bottom
        overlay.frame = host.bounds
        overlay.isUserInteractionEnabled = false
        clock.frame = overlay.bounds
        clock.speed = 0
        clock.timeOffset = 0
        overlay.layer.addSublayer(clock)
        let scale = host.window?.screen.scale ?? UIScreen.main.scale
        // Home's particles leave upwards (time 0 → 1), analytics' arrive from below (also
        // 0 → 1): the clock is the page's position, whichever way it goes.
        add(picture, scale: scale, size: size, page: from)
        host.insertSubview(overlay, aboveSubview: above)
        top.alpha = 0
        bottom.alpha = 0
        update(from == 0 ? 0 : 1)
        // The other page on the next frame (it is off screen and drawn anew).
        DispatchQueue.main.async { [weak self, weak arriving] in
            guard let self, !self.finished, let arriving, let picture = Self.picture(of: arriving, onScreen: false) else { return }
            self.add(picture, scale: scale, size: size, page: 1 - from)
            self.update(self.progress)
        }
    }

    private func add(_ picture: CGImage, scale: CGFloat, size: CGSize, page: Int) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let whole = CALayer()
        whole.frame = CGRect(origin: .zero, size: size)
        whole.contents = picture
        whole.contentsScale = scale
        whole.isHidden = true
        overlay.layer.addSublayer(whole)
        wholes[page] = whole
        Self.scatter(picture, scale: scale, size: size, leaving: page == 0, into: clock)
        CATransaction.commit()
    }

    /// 0 — Home in place; 1 — analytics in place.
    func update(_ value: CGFloat) {
        progress = max(0, min(1, value))
        let atHome = progress < 0.002, atAnalytics = progress > 0.998
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // At rest a page is its own picture, whole and sharp; the squares only move.
        wholes[0]?.isHidden = !atHome
        wholes[1]?.isHidden = !atAnalytics
        clock.isHidden = atHome || atAnalytics
        let time = CFTimeInterval(progress)
        if abs(clock.timeOffset - time) > 0.0005 { clock.timeOffset = time }
        CATransaction.commit()
    }

    func finish() {
        finished = true
        top?.alpha = 1
        bottom?.alpha = 1
        overlay.removeFromSuperview()
    }

    // MARK: Pictures

    private static func picture(of view: UIView, onScreen: Bool) -> CGImage? {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            // The page off screen has never been drawn there: it is drawn now.
            view.drawHierarchy(in: bounds, afterScreenUpdates: !onScreen)
        }
        return image.cgImage
    }

    /// Cuts the picture into squares where anything is drawn (at most about 1000 of
    /// them: the squares grow, in whole points, on a busy page) and gives each its way.
    private static func scatter(_ image: CGImage, scale: CGFloat, size: CGSize, leaving: Bool, into clock: CALayer) {
        // A point a pixel: each point keeps the most drawn of its pixels, so a hairline
        // still counts.
        let width = max(1, Int(size.width.rounded(.up))), height = max(1, Int(size.height.rounded(.up)))
        let fullWidth = image.width, fullHeight = image.height
        var pixels = [UInt8](repeating: 0, count: fullWidth * fullHeight * 4)
        let drew: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: fullWidth, height: fullHeight, bitsPerComponent: 8, bytesPerRow: fullWidth * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: fullWidth, height: fullHeight))
            return true
        }
        guard drew else { return }
        let pixel = max(1, Int((CGFloat(fullWidth) / size.width).rounded()))
        var points = [Bool](repeating: false, count: width * height)
        var drawn = 0
        for py in 0 ..< height {
            for px in 0 ..< width {
                var any = false
                let x0 = px * pixel, y0 = py * pixel
                var y = y0
                while y < min(fullHeight, y0 + pixel), !any {
                    var x = x0
                    while x < min(fullWidth, x0 + pixel) {
                        if pixels[(y * fullWidth + x) * 4 + 3] > 8 { any = true; break }
                        x += 1
                    }
                    y += 1
                }
                if any { points[py * width + px] = true; drawn += 1 }
            }
        }
        let side = max(3, Int((CGFloat(drawn) / 1000).squareRoot().rounded(.up)))
        var row = 0
        while row < height {
            var column = 0
            while column < width {
                let cellWidth = min(side, width - column), cellHeight = min(side, height - row)
                var kept = false
                for y in row ..< row + cellHeight where !kept {
                    for x in column ..< column + cellWidth where points[y * width + x] { kept = true; break }
                }
                if kept {
                    let cell = CGRect(x: column, y: row, width: cellWidth, height: cellHeight)
                    let layer = CALayer()
                    layer.contents = image
                    layer.contentsScale = scale
                    layer.contentsRect = CGRect(x: cell.minX / size.width, y: cell.minY / size.height,
                                                width: cell.width / size.width, height: cell.height / size.height)
                    // Pixel for pixel: no smoothing to bleed one square into the next.
                    layer.magnificationFilter = .nearest
                    layer.minificationFilter = .nearest
                    layer.frame = cell
                    layer.opacity = leaving ? 1 : 0
                    clock.addSublayer(layer)
                    layer.add(way(for: cell, in: size, leaving: leaving), forKey: "particle")
                }
                column += side
            }
            row += side
        }
    }

    /// A square's way. Leaving (Home, going up): the higher ones first; each drifts up
    /// and aside, shrinks and fades. Arriving (analytics, from below): the lower ones
    /// first; each comes from below, scattered, and settles. Run backwards, the same
    /// ways make analytics fall apart downwards and Home gather from above.
    private static func way(for cell: CGRect, in size: CGSize, leaving: Bool) -> CAAnimation {
        let depth = cell.midY / size.height
        let chance = CGFloat.random(in: 0 ... 1)
        let start: CGFloat, length: CGFloat
        if leaving {
            start = 0.32 * depth + 0.08 * chance
            length = 0.38
        } else {
            start = 0.3 + 0.34 * (1 - depth) + 0.06 * chance
            length = 0.3
        }
        let home = CGPoint(x: cell.midX, y: cell.midY)
        let rise = 140 + 300 * CGFloat.random(in: 0 ... 1)
        let aside = CGFloat.random(in: -46 ... 46)
        let away = leaving ? CGPoint(x: home.x + aside, y: home.y - rise) : CGPoint(x: home.x + aside, y: home.y + rise)
        let spin = CGFloat.random(in: -1.2 ... 1.2)

        let position = CABasicAnimation(keyPath: "position")
        position.fromValue = NSValue(cgPoint: leaving ? home : away)
        position.toValue = NSValue(cgPoint: leaving ? away : home)
        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = leaving ? 1 : 0
        opacity.toValue = leaving ? 0 : 1
        let transform = CABasicAnimation(keyPath: "transform")
        let small = CATransform3DRotate(CATransform3DMakeScale(0.35, 0.35, 1), spin, 0, 0, 1)
        transform.fromValue = NSValue(caTransform3D: leaving ? CATransform3DIdentity : small)
        transform.toValue = NSValue(caTransform3D: leaving ? small : CATransform3DIdentity)
        let group = CAAnimationGroup()
        group.animations = [position, opacity, transform]
        group.timingFunction = CAMediaTimingFunction(name: leaving ? .easeIn : .easeOut)
        group.beginTime = max(0.0001, CFTimeInterval(start))
        group.duration = CFTimeInterval(length)
        group.fillMode = .both
        group.isRemovedOnCompletion = false
        return group
    }
}
