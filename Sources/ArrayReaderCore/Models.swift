import Foundation

/// A whole system design: every hang/stack in one show file.
public struct SystemDesign: Codable, Hashable, Sendable {
    public var name: String
    public var source: String?          // file name it was imported from
    public var arrays: [LineArray]

    public init(name: String, source: String? = nil, arrays: [LineArray]) {
        self.name = name
        self.source = source
        self.arrays = arrays
    }
}

public enum Deployment: String, Codable, Sendable {
    case flown, stacked
}

/// One line array (e.g. "Main L"), top box first when flown.
public struct LineArray: Codable, Hashable, Identifiable, Sendable {
    public var id: String { name }
    public var name: String
    public var deployment: Deployment
    /// Rigging frame / bumper model, e.g. "K2-BUMP".
    public var frame: String?
    /// Pick-up point on the frame as printed in the report (hole number/letter, or front/rear motor offsets).
    public var pickPoint: String?
    /// Site angle of the top (flown) or bottom (stacked) enclosure, degrees. Negative = down tilt.
    public var siteAngle: Double?
    /// Height of the frame / bottom of array, metres.
    public var trimHeight: Double?
    /// Total load including frame, kg.
    public var totalWeight: Double?
    public var elements: [Enclosure]

    public init(name: String, deployment: Deployment = .flown, frame: String? = nil, pickPoint: String? = nil,
                siteAngle: Double? = nil, trimHeight: Double? = nil, totalWeight: Double? = nil,
                elements: [Enclosure]) {
        self.name = name
        self.deployment = deployment
        self.frame = frame
        self.pickPoint = pickPoint
        self.siteAngle = siteAngle
        self.trimHeight = trimHeight
        self.totalWeight = totalWeight
        self.elements = elements
    }
}

/// One box in the array. `index` 1 = top box when flown.
public struct Enclosure: Codable, Hashable, Identifiable, Sendable {
    public var id: Int { index }
    public var index: Int
    public var model: String
    /// Inter-element (splay) angle between this box and the one above it, degrees.
    /// For box 1 this is the angle to the frame (usually 0).
    public var splay: Double
    /// Rigging setting as printed, when it differs from the bare angle
    /// (e.g. a pin hole label or "tension"/"compression" mode).
    public var pin: String?

    public init(index: Int, model: String, splay: Double, pin: String? = nil) {
        self.index = index
        self.model = model
        self.splay = splay
        self.pin = pin
    }

    /// What the rigger sets on the box: the pin label if known, else the angle.
    public var pinLabel: String { pin ?? Self.formatAngle(splay) }

    public static func formatAngle(_ value: Double) -> String {
        let s = value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%g", value)
        return s + "°"
    }
}

public extension LineArray {
    /// Absolute aim angle of each box (site angle minus cumulative splay), degrees.
    var absoluteAngles: [Double] {
        var current = siteAngle ?? 0
        return elements.map { box in
            current -= box.splay
            return current
        }
    }

    var totalSplay: Double { elements.dropFirst().reduce(0) { $0 + $1.splay } }

    /// e.g. "12 × K2" or "9 × K2 + 3 × K3".
    var compositionSummary: String {
        var groups: [(String, Int)] = []
        for box in elements {
            if let last = groups.last, last.0 == box.model { groups[groups.count - 1].1 += 1 }
            else { groups.append((box.model, 1)) }
        }
        return groups.map { "\($0.1) × \($0.0)" }.joined(separator: " + ")
    }
}
