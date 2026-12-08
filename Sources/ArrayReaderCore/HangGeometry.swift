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
        /// Drawn as a rectangle rather than a wedge.
        public var isSub: Bool = false
    }

    /// Boxes jumpered together, drawn as a bracket in front of them.
    public struct Link: Sendable {
        public var top: CGPoint
        public var bottom: CGPoint
        /// Run number, 1 from the top, matching the box list.
        public var number: Int
    }

    /// Where a pickup bar sits on the frame.
    public enum BarPosition: String, Sendable {
        /// Bar runs back past the rear of the array (the usual down-tilt setting).
        case forward
        /// Bar runs out past the front: the rearward / maximum up-tilt setting.
        case rearward
    }

    public var boxes: [Box]
    /// Rigging frame outline (4 corners), when the array has one.
    public var frame: [CGPoint]?
    /// Pickup bar outline on top of the frame, for frames that use one.
    public var bar: [CGPoint]?
    public var barPosition: BarPosition?
    /// Centre of the boxes, assuming equal box weights. Pick point sits above it.
    public var centreOfGravity: CGPoint
    /// Where the vertical through the centre of gravity meets the top of the bar, frame or top box.
    public var pickPoint: CGPoint
    /// Front and rear pick points, when the array hangs from two motors.
    public var frontPick: CGPoint?
    public var rearPick: CGPoint?
    public var links: [Link]

    public var allPoints: [CGPoint] {
        boxes.flatMap(\.corners) + (frame ?? []) + (bar ?? []) + [pickPoint, centreOfGravity]
            + links.flatMap { [$0.top, $0.bottom] }
    }

    public static let boxHeight: CGFloat = 0.5    // height / depth of a typical line-array box
    public static let subHeight: CGFloat = 0.75   // height / depth of a typical flown or stacked sub
    static let frameHeight: CGFloat = 0.14
    static let barHeight: CGFloat = 0.06
    static let barOverhang: CGFloat = 0.6
    static let linkOffset: CGFloat = 0.12

    /// Frames that carry a pickup bar: L-Acoustics M-BAR, d&b SL-Series flying frames,
    /// Meyer grids named …-Forward / …-Rearward (PANTHER, TIGRA, LYON).
    public static func barPosition(frame: String?) -> BarPosition? {
        guard let f = frame?.lowercased() else { return nil }
        if f.contains("rearward") || f.contains("reverse") { return .rearward }
        if f.contains("forward") || f.contains("mbar") || f.contains("m-bar") || f.contains("pickup bar") { return .forward }
        if ["ksl", "gsl", "xsl"].contains(where: { f.hasPrefix($0) }) && f.contains("flying frame") { return .forward }
        return nil
    }

    public init(array: LineArray) {
        let aims = array.absoluteAngles
        var pivot = CGPoint(x: 0, y: 0)
        var boxes: [Box] = []

        func place(_ p: CGPoint, at origin: CGPoint, degrees: Double) -> CGPoint {
            let r = CGFloat(degrees) * .pi / 180
            return CGPoint(x: origin.x + p.x * cos(r) - p.y * sin(r),
                           y: origin.y + p.x * sin(r) + p.y * cos(r))
        }

        let h = Self.boxHeight
        // Rear is narrower than the front: the faces close in by half the widest splay each.
        let widest = max(array.elements.filter { !$0.isSub && !$0.isAmpCabinet }.compactMap(\.splay).max() ?? 0, 10)
        let d = tan(CGFloat(widest / 2) * .pi / 180)
        // Built with the front on the left, mirrored at the end. Line-array boxes are
        // wedges; subs are plain rectangles, a little taller for their depth.
        for (box, aim) in zip(array.elements, aims) {
            // Amp cabinets (Clair PowerShell) are boxes too.
            let square = box.isSub || box.isAmpCabinet
            let (bh, bd) = square ? (Self.subHeight, CGFloat(0)) : (h, d)
            let local = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: bd), CGPoint(x: 1, y: bh - bd), CGPoint(x: 0, y: bh)]
            let corners = local.map { place($0, at: pivot, degrees: aim) }
            boxes.append(Box(label: box.label,
                             corners: corners,
                             center: place(CGPoint(x: 0.5, y: bh / 2), at: pivot, degrees: aim),
                             rearLink: place(CGPoint(x: 0.85, y: bd * 0.85), at: pivot, degrees: aim),
                             angleText: box.splay.map(Enclosure.formatAngle),
                             isSub: square))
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
        var barCorners: [CGPoint]?
        let position = array.frame == nil ? nil : Self.barPosition(frame: array.frame)
        if array.frame != nil, let first = array.elements.first, let aim = aims.first {
            let frameAim = aim + (first.splay ?? 0)
            let f = Self.frameHeight
            func rect(_ x0: CGFloat, _ x1: CGFloat, _ y0: CGFloat, _ y1: CGFloat) -> [CGPoint] {
                [CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y0), CGPoint(x: x1, y: y1), CGPoint(x: x0, y: y1)]
                    .map { m(place($0, at: CGPoint(x: 0, y: 0), degrees: frameAim)) }
            }
            frameCorners = rect(-0.1, 1.1, -f, 0)
            if let position {
                // Before mirroring the front is at x = 0 and the rear at x = 1.
                let (x0, x1): (CGFloat, CGFloat) = position == .forward ? (0.2, 1.1 + Self.barOverhang) : (-0.1 - Self.barOverhang, 0.8)
                barCorners = rect(x0, x1, -f - Self.barHeight, -f)
            }
        }
        frame = frameCorners
        bar = barCorners
        barPosition = barCorners == nil ? nil : position

        let n = CGFloat(max(boxes.count, 1))
        let cog = CGPoint(x: boxes.map(\.center.x).reduce(0, +) / n,
                          y: boxes.map(\.center.y).reduce(0, +) / n)
        centreOfGravity = cog

        // Top edge to hang from: the bar's, else the frame's, else the top box's.
        let edge: [CGPoint]? = barCorners ?? frameCorners ?? boxes.first?.corners
        func onEdge(x: CGFloat) -> CGPoint? {
            guard let edge, edge.count >= 2, edge[1].x != edge[0].x else { return nil }
            let a = edge[0], b = edge[1]
            let t = (x - a.x) / (b.x - a.x)
            return CGPoint(x: x, y: a.y + t * (b.y - a.y))
        }
        pickPoint = onEdge(x: cog.x) ?? CGPoint(x: cog.x, y: 0)
        if array.rearPickPoint != nil, let frameCorners {
            // Two motors: front pick near the front of the frame, rear near the rear end of the bar (or frame).
            let frontX = frameCorners[0].x - 0.1 * (frameCorners[0].x - frameCorners[1].x)
            let rearEnd = (barCorners ?? frameCorners).map(\.x).min() ?? frameCorners[1].x
            frontPick = onEdge(x: frontX)
            rearPick = onEdge(x: rearEnd + 0.1)
        }

        // Jumpered runs: a bracket just in front of the boxes.
        links = array.linkRuns.enumerated().compactMap { i, run in
            guard run.upperBound < boxes.count else { return nil }
            let frontX = (boxes[run].flatMap { [$0.corners[0].x, $0.corners[3].x] }.max() ?? 0) + Self.linkOffset
            return Link(top: CGPoint(x: frontX, y: boxes[run.lowerBound].corners[0].y + 0.04),
                        bottom: CGPoint(x: frontX, y: boxes[run.upperBound].corners[3].y - 0.04),
                        number: i + 1)
        }
    }
}
