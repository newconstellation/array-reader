import Foundation

/// Side-view geometry of a hang in unit space (box depth = 1), screen orientation
/// (y down). Front of the boxes faces right, like a mechanics view. Boxes are
/// drawn as wedges hinged at the front, so the splay opens a gap at the rear.
/// Kept free of SwiftUI so it can be unit tested.
public struct HangGeometry: Sendable {
    public struct Box: Sendable {
        public var label: String
        /// front-top, rear-top, rear-bottom, front-bottom
        public var corners: [CGPoint]
        public var center: CGPoint
        /// Rear rigging link at the top of the box, where its angle is set.
        public var rearLink: CGPoint
        /// Angle set on that link, e.g. "7.5°"; nil when the report leaves it blank.
        public var angleText: String?
    }

    public var boxes: [Box]
    /// Rigging frame outline (4 corners), when the array has one.
    public var frame: [CGPoint]?
    /// Centre of the boxes, assuming equal box weights. Pick point sits above it.
    public var centreOfGravity: CGPoint
    /// Where the vertical through the centre of gravity meets the top of the frame (or top box).
    public var pickPoint: CGPoint

    public var allPoints: [CGPoint] {
        boxes.flatMap(\.corners) + (frame ?? []) + [pickPoint, centreOfGravity]
    }

    public static let boxHeight: CGFloat = 0.5    // height / depth of a typical line-array box
    static let frameHeight: CGFloat = 0.14

    public init(array: LineArray) {
        let aims = array.absoluteAngles
        var pivot = CGPoint.zero
        var boxes: [Box] = []

        func place(_ p: CGPoint, at origin: CGPoint, degrees: Double) -> CGPoint {
            let r = CGFloat(degrees) * .pi / 180
            return CGPoint(x: origin.x + p.x * cos(r) - p.y * sin(r),
                           y: origin.y + p.x * sin(r) + p.y * cos(r))
        }

        let h = Self.boxHeight
        // Rear is narrower than the front: the faces close in by half the widest splay each.
        let widest = max(array.elements.compactMap(\.splay).max() ?? 0, 10)
        let d = tan(CGFloat(widest / 2) * .pi / 180)
        // Built with the front on the left, mirrored at the end.
        let local = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: d), CGPoint(x: 1, y: h - d), CGPoint(x: 0, y: h)]
        for (box, aim) in zip(array.elements, aims) {
            let corners = local.map { place($0, at: pivot, degrees: aim) }
            boxes.append(Box(label: box.label,
                             corners: corners,
                             center: place(CGPoint(x: 0.5, y: h / 2), at: pivot, degrees: aim),
                             rearLink: place(CGPoint(x: 0.85, y: d * 0.85), at: pivot, degrees: aim),
                             angleText: box.splay.map(Enclosure.formatAngle)))
            pivot = corners[3]   // next box hangs from this one's front-bottom corner
        }
        // Mirror so the front faces right.
        func m(_ p: CGPoint) -> CGPoint { CGPoint(x: -p.x, y: p.y) }
        boxes = boxes.map { b in
            var b = b
            b.corners = b.corners.map(m); b.center = m(b.center); b.rearLink = m(b.rearLink)
            return b
        }
        self.boxes = boxes

        // Frame sits on the top box, tilted back by the top box's angle to it.
        var frameCorners: [CGPoint]?
        if array.frame != nil, let first = array.elements.first, let aim = aims.first {
            let frameAim = aim + (first.splay ?? 0)
            let f = Self.frameHeight
            frameCorners = [CGPoint(x: -0.1, y: -f), CGPoint(x: 1.1, y: -f), CGPoint(x: 1.1, y: 0), CGPoint(x: -0.1, y: 0)]
                .map { m(place($0, at: .zero, degrees: frameAim)) }
        }
        frame = frameCorners

        let n = CGFloat(max(boxes.count, 1))
        let cog = CGPoint(x: boxes.map(\.center.x).reduce(0, +) / n,
                          y: boxes.map(\.center.y).reduce(0, +) / n)
        centreOfGravity = cog

        // Top edge to hang from: the frame's top edge, else the top box's top edge.
        let edge: [CGPoint]? = frameCorners ?? boxes.first?.corners
        if let edge, edge.count >= 2, edge[1].x != edge[0].x {
            let a = edge[0], b = edge[1]
            let t = (cog.x - a.x) / (b.x - a.x)
            pickPoint = CGPoint(x: cog.x, y: a.y + t * (b.y - a.y))
        } else {
            pickPoint = CGPoint(x: cog.x, y: 0)
        }
    }
}
