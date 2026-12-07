import Foundation

/// A point on a flat surface, in points. `Model` knows only Foundation, and
/// Foundation alone gives `CGPoint` neither arithmetic nor equality; the
/// views turn this into a `CGPoint` where they draw it.
nonisolated struct PlanePoint: Hashable, Sendable {
    var x: Double
    var y: Double

    init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A rectangle on a flat surface: its corner nearest the origin and its size.
/// For the same reason as `PlanePoint`.
nonisolated struct PlaneRect: Hashable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    var minX: Double { x }
    var midX: Double { x + width / 2 }
    var maxX: Double { x + width }
    var minY: Double { y }
    var midY: Double { y + height / 2 }
    var maxY: Double { y + height }
}
