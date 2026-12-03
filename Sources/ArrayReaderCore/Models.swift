import Foundation

/// A whole system design: every hang/stack in one show file.
public struct SystemDesign: Codable, Hashable, Sendable {
    public var name: String
    public var source: String?          // file name it was imported from
    public var vendor: String?          // plain text, e.g. "Soundvision report"
    public var distanceUnit: String     // as printed by the report: "m" or "ft.in"
    public var weightUnit: String       // "kg" or "lb"
    public var comments: String?
    public var arrays: [LineArray]

    public init(name: String, source: String? = nil, vendor: String? = nil,
                distanceUnit: String = "m", weightUnit: String = "kg",
                comments: String? = nil, arrays: [LineArray]) {
        self.name = name
        self.source = source
        self.vendor = vendor
        self.distanceUnit = distanceUnit
        self.weightUnit = weightUnit
        self.comments = comments
        self.arrays = arrays
    }

    /// Arrays grouped by their group path, in file order.
    public var groups: [ArrayGroup] {
        var out: [ArrayGroup] = []
        for a in arrays {
            let g = a.group ?? ""
            if let i = out.firstIndex(where: { $0.name == g }) { out[i].arrays.append(a) }
            else { out.append(ArrayGroup(id: out.count, name: g, arrays: [a])) }
        }
        return out
    }
}

public struct ArrayGroup: Identifiable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var arrays: [LineArray]
}

public enum Deployment: String, Codable, Sendable {
    case flown, stacked
}

/// One array/source (e.g. "KARA L"), top box first.
public struct LineArray: Codable, Hashable, Identifiable, Sendable {
    /// Position in the file; names can repeat, so this keeps rows unique.
    public var id: Int
    public var name: String
    /// Group path, e.g. "Outfill / Flown Down C".
    public var group: String?
    public var configuration: String?   // e.g. "vertical, flown array"
    public var deployment: Deployment
    /// Rigging frame / bumper and its setting, as printed (e.g. "M-BUMP+MBAR hole B").
    public var frame: String?
    /// Front pick-up hole / position label.
    public var pickPoint: String?
    public var rearPickPoint: String?
    /// Ground-stack fixation points (Fr, Fl, Rr, Rl...).
    public var fixations: [String]
    public var motors: Int?
    /// Site angle of the array, degrees. Negative = down tilt.
    public var siteAngle: Double?
    public var azimuth: Double?
    /// Bottom elevation as printed, in the design's distance unit.
    public var bottomElevation: String?
    public var totalWeight: String?
    public var frontMotorLoad: String?
    public var rearMotorLoad: String?
    public var warnings: [String]
    public var elements: [Enclosure]

    public init(id: Int = 0, name: String, group: String? = nil, configuration: String? = nil,
                deployment: Deployment = .flown, frame: String? = nil, pickPoint: String? = nil,
                rearPickPoint: String? = nil, fixations: [String] = [], motors: Int? = nil,
                siteAngle: Double? = nil, azimuth: Double? = nil, bottomElevation: String? = nil,
                totalWeight: String? = nil, frontMotorLoad: String? = nil, rearMotorLoad: String? = nil,
                warnings: [String] = [], elements: [Enclosure]) {
        self.id = id
        self.name = name
        self.group = group
        self.configuration = configuration
        self.deployment = deployment
        self.frame = frame
        self.pickPoint = pickPoint
        self.rearPickPoint = rearPickPoint
        self.fixations = fixations
        self.motors = motors
        self.siteAngle = siteAngle
        self.azimuth = azimuth
        self.bottomElevation = bottomElevation
        self.totalWeight = totalWeight
        self.frontMotorLoad = frontMotorLoad
        self.rearMotorLoad = rearMotorLoad
        self.warnings = warnings
        self.elements = elements
    }
}

/// One box in the array, top to bottom.
public struct Enclosure: Codable, Hashable, Identifiable, Sendable {
    public var id: String { label }
    /// Row label as printed: "#1", or "C2 #1" for a box in column 2 of a sub block.
    public var label: String
    public var model: String
    /// Angle set on this box's rigging (to the box or frame above), degrees. nil when the report leaves it blank.
    public var splay: Double?
    /// Absolute aim (site) of this box, degrees, when the report prints it.
    public var site: Double?
    public var topZ: String?
    public var bottomZ: String?
    /// Horizontal directivity setting, e.g. "55/55".
    public var panflex: String?
    /// Rigging setting as printed, when it is not a plain angle.
    public var pin: String?
    /// Rigging link mode, e.g. "compression" or "tension", when the design file sets it per box.
    public var link: String?

    public init(label: String, model: String, splay: Double? = nil, site: Double? = nil,
                topZ: String? = nil, bottomZ: String? = nil, panflex: String? = nil, pin: String? = nil,
                link: String? = nil) {
        self.label = label
        self.model = model
        self.splay = splay
        self.site = site
        self.topZ = topZ
        self.bottomZ = bottomZ
        self.panflex = panflex
        self.pin = pin
        self.link = link
    }

    /// What the rigger sets on the box: the pin label if known, else the angle, else a dash.
    public var pinLabel: String { pin ?? splay.map(Self.formatAngle) ?? "–" }

    public static func formatAngle(_ value: Double) -> String {
        (value.rounded() == value ? String(format: "%.0f", value) : String(format: "%g", value)) + "°"
    }
}

public extension LineArray {
    /// Absolute aim of each box. Uses the printed site per box where present,
    /// otherwise walks down from the array site by the splay angles.
    var absoluteAngles: [Double] {
        var current = siteAngle ?? 0
        return elements.enumerated().map { i, box in
            if let s = box.site { current = s; return s }
            if i > 0 { current -= box.splay ?? 0 }
            return current
        }
    }

    /// Spread from top box to bottom box, degrees.
    var totalSplay: Double {
        let a = absoluteAngles
        guard let first = a.first, let last = a.last else { return 0 }
        return abs(first - last)
    }

    /// e.g. "7 × KARA II" or "9 × K2 + 3 × K3".
    var compositionSummary: String {
        var groups: [(String, Int)] = []
        for box in elements {
            if let last = groups.last, last.0 == box.model { groups[groups.count - 1].1 += 1 }
            else { groups.append((box.model, 1)) }
        }
        return groups.map { "\($0.1) × \($0.0)" }.joined(separator: " + ")
    }

    var hasAngles: Bool { elements.contains { $0.splay != nil || $0.pin != nil } }
}

public enum Units {
    /// "19.07" in ft.in means 19 ft 7 in. Metres pass through with "m".
    public static func length(_ raw: String?, unit: String) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        let value = raw.components(separatedBy: " ").first ?? raw
        guard unit == "ft.in" else { return "\(value) \(unit)" }
        let parts = value.split(separator: ".", maxSplits: 1).map(String.init)
        guard let feet = parts.first else { return raw }
        let inches = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
        return "\(feet)′ \(inches)″"
    }
}
