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
    private weak var leaving: UIView?

    /// PTLab 2.62 (the owner: «laggy, hardly one swipe through; the data wrong»): only
    /// the page being left falls apart — it is on screen, so its picture is quick and
    /// right; the other page comes in itself, live, as it always did. `upward`: Home
    /// going (its particles fly up); otherwise analytics going (they fall down).
    init?(in host: UIView, above: UIView, leaving page: UIView, upward: Bool) {
        let size = host.bounds.size
        guard size.width > 0, size.height > 0, let picture = Self.picture(of: page) else { return nil }
        leaving = page
        overlay.frame = host.bounds
        overlay.isUserInteractionEnabled = false
        clock.frame = overlay.bounds
        clock.speed = 0
        clock.timeOffset = 0
        overlay.layer.addSublayer(clock)
        let scale = host.window?.screen.scale ?? UIScreen.main.scale
        let origin = page.convert(CGPoint.zero, to: host)
        Self.scatter(picture, scale: scale, size: page.bounds.size, origin: origin, upward: upward, into: clock)
        host.insertSubview(overlay, aboveSubview: above)
        page.alpha = 0
    }

    /// 0 — the page in place; 1 — the other page in place.
    func update(_ progress: CGFloat) {
        let value = CFTimeInterval(max(0, min(1, progress)))
        if abs(clock.timeOffset - value) > 0.0005 { clock.timeOffset = value }
    }

    func finish() {
        leaving?.alpha = 1
        overlay.removeFromSuperview()
    }

    // MARK: Pictures

    private static func picture(of view: UIView) -> CGImage? {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            view.drawHierarchy(in: bounds, afterScreenUpdates: false)
        }
        return image.cgImage
    }

    /// Cuts the picture into squares where it is not empty (at most about 900 of
    /// them: the squares grow on a busy page) and gives each its way.
    private static func scatter(_ image: CGImage, scale: CGFloat, size: CGSize, origin: CGPoint, upward: Bool, into clock: CALayer) {
        // Looked at a point a pixel: a small copy is enough to tell empty from drawn.
        let width = max(1, Int(size.width)), height = max(1, Int(size.height))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drew: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return }
        func filled(_ x: CGFloat, _ y: CGFloat) -> Bool {
            let px = min(width - 1, max(0, Int(x))), py = min(height - 1, max(0, Int(y)))
            return pixels[(py * width + px) * 4 + 3] > 18
        }
        var drawn = 0
        var y: CGFloat = 2
        while y < size.height {
            var x: CGFloat = 2
            while x < size.width { if filled(x, y) { drawn += 1 }; x += 4 }
            y += 4
        }
        let side = max(4, (CGFloat(drawn) * 16 / 900).squareRoot())
        CATransaction.begin()
        CATransaction.setDisableActions(true)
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
                let place = cell.offsetBy(dx: origin.x, dy: origin.y)
                layer.frame = place
                clock.addSublayer(layer)
                layer.add(way(for: place, depth: cell.midY / size.height, upward: upward), forKey: "particle")
            }
            row += side
        }
        CATransaction.commit()
    }

    /// A square's way: the part of the page further along goes first (the top going
    /// up, the bottom going down); each drifts away and aside, turns, shrinks and
    /// fades — all gone by the time the other page is two thirds of its way in.
    private static func way(for cell: CGRect, depth: CGFloat, upward: Bool) -> CAAnimation {
        let order = upward ? depth : 1 - depth
        let start = 0.3 * order + 0.08 * CGFloat.random(in: 0 ... 1)
        let length: CGFloat = 0.32
        let home = CGPoint(x: cell.midX, y: cell.midY)
        let rise = (120 + 260 * CGFloat.random(in: 0 ... 1)) * (upward ? -1 : 1)
        let away = CGPoint(x: home.x + CGFloat.random(in: -46 ... 46), y: home.y + rise)
        let spin = CGFloat.random(in: -1.2 ... 1.2)
        let position = CABasicAnimation(keyPath: "position")
        position.fromValue = NSValue(cgPoint: home)
        position.toValue = NSValue(cgPoint: away)
        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = 1
        opacity.toValue = 0
        let transform = CABasicAnimation(keyPath: "transform")
        transform.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
        transform.toValue = NSValue(caTransform3D: CATransform3DRotate(CATransform3DMakeScale(0.35, 0.35, 1), spin, 0, 0, 1))
        let group = CAAnimationGroup()
        group.animations = [position, opacity, transform]
        group.timingFunction = CAMediaTimingFunction(name: .easeIn)
        group.beginTime = max(0.0001, CFTimeInterval(start))
        group.duration = CFTimeInterval(length)
        group.fillMode = .both
        group.isRemovedOnCompletion = false
        return group
    }
}
