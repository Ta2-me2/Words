import CoreGraphics

/// The model's points and rectangles (`PlanePoint`, `PlaneRect`) where the
/// views need CoreGraphics ones, and back.
extension PlanePoint {
    init(_ point: CGPoint) {
        self.init(x: Double(point.x), y: Double(point.y))
    }

    var cg: CGPoint { CGPoint(x: x, y: y) }
}

extension PlaneRect {
    init(_ rect: CGRect) {
        self.init(x: Double(rect.minX), y: Double(rect.minY), width: Double(rect.width), height: Double(rect.height))
    }

    var cg: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}
