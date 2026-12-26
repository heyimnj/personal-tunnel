@_exported import Foundation

// What `AccentFlow` asks of UIKit and Core Animation, for Linux: layers that only remember what they are given, a clock
// the bench turns by hand.

// MARK: The clock and the screen

nonisolated(unsafe) public var clock: Double = 0
public func CACurrentMediaTime() -> Double { clock }
public typealias CFTimeInterval = Double

public struct CAFrameRateRange { public init(minimum: Float, maximum: Float, preferred: Float?) {} }
public final class RunLoop { public static let main = RunLoop(); public enum Mode { case common } }

public final class CADisplayLink {
    public var timestamp: CFTimeInterval = 0, targetTimestamp: CFTimeInterval = 0
    public var preferredFrameRateRange = CAFrameRateRange(minimum: 0, maximum: 0, preferred: 0)
    public init() {}
    public func add(to: RunLoop, forMode: RunLoop.Mode) {}
    public func invalidate() {}
}

public final class UIScreen {
    public static let main = UIScreen()
    public var scale: CGFloat = 3, maximumFramesPerSecond = 120
}

extension ProcessInfo { public var isLowPowerModeEnabled: Bool { false } }

// MARK: Core Graphics

public final class CGColorSpace { public static let sRGB = "sRGB"; public init?(name: String) {} }
public enum CGColorRenderingIntent { case defaultIntent }

public final class CGColor: Equatable {
    public let components: [CGFloat]?
    public init(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) { components = [red, green, blue, 1] }
    public static func == (one: CGColor, other: CGColor) -> Bool { one.components == other.components }
    public func converted(to: CGColorSpace, intent: CGColorRenderingIntent, options: Any?) -> CGColor? { self }
}

public class CGPath {
    public init() {}
    public init(roundedRect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform: UnsafePointer<Int>?) {}
}

public final class CGMutablePath: CGPath {
    /// Everything it is given, in turn.
    public private(set) var points: [CGPoint] = []
    public override init() { super.init() }
    public func move(to point: CGPoint) { points.append(point) }
    public func addLine(to point: CGPoint) { points.append(point) }
    public func addCurve(to point: CGPoint, control1: CGPoint, control2: CGPoint) { points += [control1, control2, point] }
    public func closeSubpath() {}
}

public enum CGPathFillRule { case evenOdd }
public final class CGContext { public func addPath(_: CGPath) {}; public func fillPath(using: CGPathFillRule) {} }
public typealias CFData = Data
public final class CGDataProvider { let data: Data; public init?(data: CFData) { self.data = data } }
public enum CGImageAlphaInfo: UInt32 { case premultipliedFirst = 2 }

public struct CGBitmapInfo {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let byteOrder32Little = CGBitmapInfo(rawValue: 2 << 12)
}

public final class CGImage {
    public init?(width: Int, height: Int, bitsPerComponent: Int, bitsPerPixel: Int, bytesPerRow: Int, space: CGColorSpace, bitmapInfo: CGBitmapInfo,
                 provider: CGDataProvider, decode: Any?, shouldInterpolate: Bool, intent: CGColorRenderingIntent) {
        precondition(provider.data.count == bytesPerRow * height && bytesPerRow == width * 4)
    }
}

public final class UIGraphicsImageRendererFormat {
    public enum Range { case standard }
    public var scale: CGFloat = 3, opaque = false, preferredRange = Range.standard
    public init() {}
}

public final class UIGraphicsImageRendererContext { public let cgContext = CGContext() }
public final class UIImage { public var cgImage: CGImage? }

public final class UIGraphicsImageRenderer {
    public init(size: CGSize, format: UIGraphicsImageRendererFormat) {}
    public func image(_ actions: (UIGraphicsImageRendererContext) -> Void) -> UIImage { actions(UIGraphicsImageRendererContext()); return UIImage() }
}

public final class NSValue { public init(cgRect: CGRect) {} }

// MARK: Core Animation

public struct CATransform3D {
    public var m11: CGFloat = 1, m22: CGFloat = 1, m24: CGFloat = 0, m42: CGFloat = 0
}

public let CATransform3DIdentity = CATransform3D()
public func CATransform3DConcat(_ one: CATransform3D, _: CATransform3D) -> CATransform3D { one }
public func CATransform3DMakeRotation(_: CGFloat, _: CGFloat, _: CGFloat, _: CGFloat) -> CATransform3D { CATransform3D() }
public func CATransform3DMakeScale(_: CGFloat, _: CGFloat, _: CGFloat) -> CATransform3D { CATransform3D() }
public func CATransform3DMakeTranslation(_: CGFloat, _: CGFloat, _: CGFloat) -> CATransform3D { CATransform3D() }

public class CALayer {
    public var bounds = CGRect.zero, position = CGPoint.zero, anchorPoint = CGPoint(x: 0.5, y: 0.5), transform = CATransform3DIdentity
    public var frame: CGRect {
        get { CGRect(x: position.x - bounds.width / 2, y: position.y - bounds.height / 2, width: bounds.width, height: bounds.height) }
        set { bounds.size = newValue.size; position = CGPoint(x: newValue.midX, y: newValue.midY) }
    }
    public var isHidden = false, masksToBounds = false, opacity: Float = 1
    public var backgroundColor: CGColor?, mask: CALayer?
    public var contents: Any?, contentsScale: CGFloat = 1
    public var contentsCenter = CGRect(x: 0, y: 0, width: 1, height: 1), contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    public private(set) var sublayers: [CALayer]?
    public private(set) weak var superlayer: CALayer?

    public init() {}
    public func addSublayer(_ layer: CALayer) { sublayers = (sublayers ?? []) + [layer]; layer.superlayer = self }
    public func removeFromSuperlayer() {}
    public func add(_: CAAnimation, forKey: String?) {}
    public func removeAnimation(forKey: String) {}
}

public final class CAShapeLayer: CALayer { public var path: CGPath?, fillColor: CGColor? }

public struct CAMediaTimingFillMode { public static let backwards = CAMediaTimingFillMode() }
public struct CAMediaTimingFunctionName { public static let easeInEaseOut = CAMediaTimingFunctionName() }
public final class CAMediaTimingFunction { public init(name: CAMediaTimingFunctionName) {} }

public class CAAnimation {
    public var duration: CFTimeInterval = 0, beginTime: CFTimeInterval = 0
    public var fillMode = CAMediaTimingFillMode.backwards, timingFunction: CAMediaTimingFunction?
    public var preferredFrameRateRange = CAFrameRateRange(minimum: 0, maximum: 0, preferred: 0)
}

public class CAPropertyAnimation: CAAnimation { public init(keyPath: String?) {} }
public final class CABasicAnimation: CAPropertyAnimation { public var fromValue: Any?, toValue: Any? }
public final class CAKeyframeAnimation: CAPropertyAnimation { public var values: [Any]?, keyTimes: [NSNumber]? }

public enum CATransaction {
    public static func begin() {}
    public static func commit() {}
    public static func setDisableActions(_: Bool) {}
    public static func setCompletionBlock(_: (() -> Void)?) {}
}
