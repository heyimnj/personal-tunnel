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
    private weak var top: UIView?
    private weak var bottom: UIView?

    /// `top`, `bottom`: the two pages (Home over analytics), each a screen tall.
    init?(in host: UIView, above: UIView, top: UIView, bottom: UIView) {
        let size = host.bounds.size
        guard size.width > 0, size.height > 0,
              let upper = Self.picture(of: top, onScreen: true),
              let lower = Self.picture(of: bottom, onScreen: false) else { return nil }
        self.top = top
        self.bottom = bottom
        overlay.frame = host.bounds
        overlay.isUserInteractionEnabled = false
        clock.frame = overlay.bounds
        clock.speed = 0
        clock.timeOffset = 0
        overlay.layer.addSublayer(clock)
        let scale = host.window?.screen.scale ?? UIScreen.main.scale
        Self.scatter(upper, scale: scale, size: size, leaving: true, into: clock)
        Self.scatter(lower, scale: scale, size: size, leaving: false, into: clock)
        host.insertSubview(overlay, aboveSubview: above)
        top.alpha = 0
        bottom.alpha = 0
    }

    /// 0 — Home in place; 1 — analytics in place.
    func update(_ progress: CGFloat) {
        let value = CFTimeInterval(max(0, min(1, progress)))
        if abs(clock.timeOffset - value) > 0.0005 { clock.timeOffset = value }
    }

    func finish() {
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

    /// Cuts the picture into squares where it is not empty (at most about 1800 of
    /// them: the squares grow on a busy page) and gives each its way.
    private static func scatter(_ image: CGImage, scale: CGFloat, size: CGSize, leaving: Bool, into clock: CALayer) {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drew: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return }
        let pixel = CGFloat(width) / size.width
        func filled(_ x: CGFloat, _ y: CGFloat) -> Bool {
            let px = min(width - 1, max(0, Int(x * pixel))), py = min(height - 1, max(0, Int(y * pixel)))
            // The context's rows run from the top, as the picture's.
            return pixels[(py * width + px) * 4 + 3] > 18
        }
        // How much of the page is drawn, on a 4 pt grid.
        var drawn = 0
        var y: CGFloat = 2
        while y < size.height {
            var x: CGFloat = 2
            while x < size.width { if filled(x, y) { drawn += 1 }; x += 4 }
            y += 4
        }
        let area = CGFloat(drawn) * 16
        let side = max(3.5, (area / 1800).squareRoot())
        // The clock is stopped: its own time runs 0…1 with the page.
        let begin: CFTimeInterval = 0
        var row: CGFloat = 0
        while row < size.height {
            var column: CGFloat = 0
            while column < size.width {
                let cell = CGRect(x: column, y: row, width: min(side, size.width - column), height: min(side, size.height - row))
                column += side
                guard filled(cell.midX, cell.midY) || filled(cell.minX + 1, cell.minY + 1) || filled(cell.maxX - 1, cell.maxY - 1) else { continue }
                let layer = CALayer()
                layer.contents = image
                layer.contentsScale = scale
                layer.contentsRect = CGRect(x: cell.minX / size.width, y: cell.minY / size.height,
                                            width: cell.width / size.width, height: cell.height / size.height)
                layer.frame = cell
                layer.opacity = leaving ? 1 : 0
                clock.addSublayer(layer)
                layer.add(way(for: cell, in: size, leaving: leaving, begin: begin), forKey: "particle")
            }
            row += side
        }
    }

    /// A square's way. Leaving (Home, going up): the higher ones first; each drifts up
    /// and aside, shrinks and fades. Arriving (analytics, from below): the lower ones
    /// first; each comes from below, scattered, and settles. Run backwards, the same
    /// ways make analytics fall apart downwards and Home gather from above.
    private static func way(for cell: CGRect, in size: CGSize, leaving: Bool, begin: CFTimeInterval) -> CAAnimation {
        let depth = cell.midY / size.height
        let chance = CGFloat.random(in: 0 ... 1)
        let start: CGFloat, length: CGFloat
        if leaving {
            start = 0.36 * depth + 0.1 * chance
            length = 0.4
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
        group.beginTime = begin + max(0.0001, CFTimeInterval(start))
        group.duration = CFTimeInterval(length)
        group.fillMode = .both
        group.isRemovedOnCompletion = false
        return group
    }
}
