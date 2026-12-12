import Foundation

/// The four places the speaking mark can rest.
public enum MarkCorner: String, Codable, Sendable, CaseIterable {
    case topLeading, topTrailing, bottomLeading, bottomTrailing

    public var isTop: Bool { self == .topLeading || self == .topTrailing }
    public var isLeading: Bool { self == .topLeading || self == .bottomLeading }
}

/// A point in the area the mark moves in, with x measured from the leading edge.
public struct MarkPoint: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Where the speaking mark sits. The area is the window's safe area; `clearTop` and `clearBottom`
/// keep the tile off the navigation bar at the top and the tab bar and Ask field at the bottom.
public struct MarkLayout: Sendable, Equatable {
    public static let tileWidth = 84.0
    public static let tileHeight = 108.0
    public static let tabWidth = 26.0
    public static let tabHeight = 56.0
    /// How far in from the edges the tile rests.
    public static let margin = 12.0

    public var width: Double
    public var height: Double
    public var clearTop: Double
    public var clearBottom: Double

    public init(width: Double, height: Double, clearTop: Double, clearBottom: Double) {
        self.width = width
        self.height = height
        self.clearTop = clearTop
        self.clearBottom = clearBottom
    }

    /// The centre of the tile resting in a corner.
    public func centre(of corner: MarkCorner) -> MarkPoint {
        let halfWidth = Self.tileWidth / 2, halfHeight = Self.tileHeight / 2
        let left = Self.margin + halfWidth
        let right = max(left, width - Self.margin - halfWidth)
        let top = clearTop + Self.margin + halfHeight
        // In a short window the bottom corners rise no higher than the top ones.
        let bottom = max(top, height - clearBottom - Self.margin - halfHeight)
        return MarkPoint(x: corner.isLeading ? left : right, y: corner.isTop ? top : bottom)
    }

    /// The centre of the hidden tab: on the edge beside the corner, level with where the tile rests.
    public func tabCentre(of corner: MarkCorner) -> MarkPoint {
        let halfTab = Self.tabWidth / 2
        return MarkPoint(x: corner.isLeading ? halfTab : max(halfTab, width - halfTab), y: centre(of: corner).y)
    }

    /// The corner whose resting place is nearest to where the tile was let go.
    public func nearestCorner(to point: MarkPoint) -> MarkCorner {
        MarkCorner.allCases.min { a, b in
            distance(point, centre(of: a)) < distance(point, centre(of: b))
        } ?? .topTrailing
    }

    private func distance(_ a: MarkPoint, _ b: MarkPoint) -> Double {
        (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)
    }
}
