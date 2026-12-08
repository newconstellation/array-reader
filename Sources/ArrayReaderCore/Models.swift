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
    /// Rigging link mode for systems that have one, "tension" or "compression" (Clair also prints "hard pin").
    public var linkMode: String?
    /// Height of the top of the array, as printed in the design's distance unit (Clair "Trim (T)").
    public var topTrim: String?
    /// Height of the pick / lift point, as printed in the design's distance unit (Martin "Height").
    public var pickHeight: String?
    /// Bottom box angle as the report prints it, when the report gives one separately.
    public var bottomAngle: Double?
    public var warnings: [String]
    public var elements: [Enclosure]

    public init(id: Int = 0, name: String, group: String? = nil, configuration: String? = nil,
                deployment: Deployment = .flown, frame: String? = nil, pickPoint: String? = nil,
                rearPickPoint: String? = nil, fixations: [String] = [], motors: Int? = nil,
                siteAngle: Double? = nil, azimuth: Double? = nil, bottomElevation: String? = nil,
                totalWeight: String? = nil, frontMotorLoad: String? = nil, rearMotorLoad: String? = nil,
                linkMode: String? = nil, warnings: [String] = [], elements: [Enclosure]) {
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
        self.linkMode = linkMode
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
    /// Amplifier (or processor) output driving this box, as the design file names it.
    /// Neighbouring boxes with the same value share the channel: they are jumpered together.
    public var amp: String?
    /// True when the amp channel was typed in on the phone rather than read from the file.
    public var ampSetByHand: Bool?
    /// Jumper group set by hand on the phone. When present it decides the linking:
    /// neighbouring boxes with the same number are jumpered, whatever the amp channel says.
    public var link: Int?
    /// True when the angle was picked on the phone; `fileSplay` keeps the file's own angle for reset.
    public var splaySetByHand: Bool?
    public var fileSplay: Double?

    public init(label: String, model: String, splay: Double? = nil, site: Double? = nil,
                topZ: String? = nil, bottomZ: String? = nil, panflex: String? = nil, pin: String? = nil,
                amp: String? = nil) {
        self.label = label
        self.model = model
        self.splay = splay
        self.site = site
        self.topZ = topZ
        self.bottomZ = bottomZ
        self.panflex = panflex
        self.pin = pin
        self.amp = amp
    }

    /// Subwoofers, drawn as plain rectangles rather than line-array wedges.
    public var isSub: Bool { Self.isSub(model: model) }

    public static func isSub(model: String) -> Bool {
        let m = model.lowercased()
        if ["sub", "lfc", "infra", "usw"].contains(where: { m.contains($0) }) { return true }
        // L-Acoustics KS28 / KS21 / SB28 / SB18 / SB15 / SB10 / SB6, Meyer 600-HP / 700-HP / 900-HP,
        // Martin SXH / SXC.
        return m.range(of: #"^(ks|sb)\s?\d|^\d{3}-hp\b|^sx[hc]\d|^c[ps]\d{3}"#, options: .regularExpression) != nil
    }

    /// A Clair Bros PowerShell (PS8, PS10, PS12): amplifiers loaded into a cabinet that hangs
    /// in the array like a box.
    public var isAmpCabinet: Bool { Self.isAmpCabinet(model: model) }

    public static func isAmpCabinet(model: String) -> Bool {
        model.range(of: #"^PS\s?\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// What the rigger sets on the box: the pin label if known, else the angle, else a dash.
    public var pinLabel: String { pin ?? splay.map(Self.formatAngle) ?? "–" }

    public static func formatAngle(_ value: Double) -> String {
        let value = value == 0 ? 0 : value      // no "-0°"
        return (value.rounded() == value ? String(format: "%.0f", value) : String(format: "%g", value)) + "°"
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

    /// Runs of neighbouring boxes on the same amp channel, or put in the same jumper
    /// group by hand (two or more boxes each): the boxes in a run are jumpered together.
    var linkRuns: [ClosedRange<Int>] {
        func key(_ i: Int) -> String? {
            let box = elements[i]
            if let link = box.link { return "link \(link)" }
            return box.amp.map { "amp \($0)" }
        }
        var runs: [ClosedRange<Int>] = []
        var start = 0
        for i in elements.indices {
            let next = i + 1
            if next < elements.count, let k = key(i), key(next) == k { continue }
            if i > start { runs.append(start...i) }
            start = next
        }
        return runs
    }

    /// True when box `index` is jumpered to the box below it.
    func jumperedToNext(_ index: Int) -> Bool {
        linkRuns.contains { $0.contains(index) && $0.upperBound != index }
    }

    var hasAmpData: Bool { elements.contains { $0.amp != nil || $0.link != nil } }

    // MARK: Editing on the phone (Soundvision reports carry no amp or link data)

    /// True when the boxes are two or more neighbours, so they can be jumpered.
    static func canLink(_ indices: Set<Int>) -> Bool {
        guard indices.count >= 2, let lo = indices.min(), let hi = indices.max() else { return false }
        return hi - lo + 1 == indices.count
    }

    /// Jumpers neighbouring boxes together. Returns false (and changes nothing) unless they're neighbours.
    @discardableResult
    mutating func link(_ indices: Set<Int>) -> Bool {
        guard Self.canLink(indices) else { return false }
        let group = nextLinkGroup()
        for i in indices where elements.indices.contains(i) { elements[i].link = group }
        return true
    }

    /// Takes the boxes out of any run, including one implied by a shared amp channel.
    mutating func unlink(_ indices: Set<Int>) {
        for i in indices.sorted() where elements.indices.contains(i) { elements[i].link = nextLinkGroup() }
    }

    /// Sets (or with nil or blank text, clears) the amp channel typed in for the boxes.
    mutating func setAmp(_ amp: String?, for indices: Set<Int>) {
        let text = amp?.trimmingCharacters(in: .whitespacesAndNewlines)
        for i in indices where elements.indices.contains(i) {
            if let text, !text.isEmpty {
                elements[i].amp = text
                elements[i].ampSetByHand = true
            } else {
                elements[i].amp = nil
                elements[i].ampSetByHand = nil
            }
        }
    }

    /// Drops every link set by hand, going back to the file's own linking.
    mutating func clearHandLinks() {
        for i in elements.indices { elements[i].link = nil }
    }

    /// Sets the angle on the boxes' rigging (nil clears it). The aim of each box below moves with it.
    /// Setting the file's own angle again counts as no hand edit.
    mutating func setSplay(_ value: Double?, for indices: Set<Int>) {
        for i in indices.sorted() where elements.indices.contains(i) {
            let old = elements[i].splay
            if elements[i].splaySetByHand != true {
                elements[i].fileSplay = old
                elements[i].splaySetByHand = true
            }
            elements[i].splay = value
            if value == elements[i].fileSplay {
                elements[i].splaySetByHand = nil
                elements[i].fileSplay = nil
            }
            let delta = (value ?? 0) - (old ?? 0)
            if delta != 0 {
                for j in i..<elements.count { elements[j].site = elements[j].site.map { $0 - delta } }
            }
        }
    }

    /// Puts back the file's angle on every box whose angle was picked on the phone.
    mutating func clearHandSplays() {
        for i in elements.indices where elements[i].splaySetByHand == true {
            setSplay(elements[i].fileSplay, for: [i])
        }
    }

    var hasHandEdits: Bool {
        elements.contains { $0.link != nil || $0.ampSetByHand == true || $0.splaySetByHand == true }
    }

    private func nextLinkGroup() -> Int { (elements.compactMap(\.link).max() ?? 0) + 1 }
}

/// What the app shows lengths and weights in, whatever the design file used.
public enum UnitSystem: String, CaseIterable, Codable, Sendable {
    case metric, imperial

    /// The phone's own preference.
    public static var preferred: UnitSystem {
        Locale.current.measurementSystem == .metric ? .metric : .imperial
    }
}

public enum Units {
    static let metresPerFoot = 0.3048
    static let kilogramsPerPound = 0.45359237

    /// Metres from a length printed in the design's unit ("m", "ft", or Soundvision's
    /// "ft.in", where 19.07 means 19 ft 7 in).
    public static func metres(_ raw: String?, unit: String) -> Double? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        let value = raw.components(separatedBy: " ").first ?? raw
        switch unit {
        case "ft.in":
            let negative = value.hasPrefix("-")
            let parts = value.trimmingCharacters(in: CharacterSet(charactersIn: "-")).split(separator: ".", maxSplits: 1)
            guard let feet = parts.first.flatMap({ Double($0) }) else { return nil }
            let inches = parts.count > 1 ? (Double(parts[1]) ?? 0) : 0
            let m = (feet + inches / 12) * metresPerFoot
            return negative ? -m : m
        case "ft":
            return Double(value).map { $0 * metresPerFoot }
        default:
            return Double(value)
        }
    }

    public static func format(metres: Double, in system: UnitSystem) -> String {
        switch system {
        case .metric:
            return String(format: "%.2f m", metres)
        case .imperial:
            let totalInches = Int((abs(metres) / metresPerFoot * 12).rounded())
            return (metres < 0 ? "-" : "") + "\(totalInches / 12)′ \(totalInches % 12)″"
        }
    }

    /// A printed length shown in the chosen system.
    public static func length(_ raw: String?, unit: String, in system: UnitSystem) -> String? {
        metres(raw, unit: unit).map { format(metres: $0, in: system) }
    }

    /// Kilograms from a printed weight with its unit, e.g. "462.64 lb" or "969.9 kg".
    public static func kilograms(_ raw: String?) -> Double? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        let parts = raw.split(separator: " ")
        guard let value = parts.first.flatMap({ Double($0.replacingOccurrences(of: ",", with: "")) }) else { return nil }
        let unit = parts.count > 1 ? parts[1].lowercased() : "kg"
        return unit.hasPrefix("lb") ? value * kilogramsPerPound : value
    }

    /// A printed weight shown in the chosen system. A weight already in that system keeps its printed value.
    public static func weight(_ raw: String?, in system: UnitSystem) -> String? {
        guard let raw, let kg = kilograms(raw) else { return raw }
        let printedInPounds = raw.lowercased().contains("lb")
        switch system {
        case .metric: return printedInPounds ? String(format: "%.1f kg", kg) : raw
        case .imperial: return printedInPounds ? raw : String(format: "%.1f lb", kg / kilogramsPerPound)
        }
    }

    /// Converts the coordinates inside "(x, y, z)" in a label like "front (4.50, -24.00, 25.00)"
    /// and names the unit after them.
    public static func coordinates(_ text: String?, unit: String, in system: UnitSystem) -> String? {
        guard let text, let open = text.firstIndex(of: "("), let close = text.lastIndex(of: ")"), open < close else { return text }
        let inner = text[text.index(after: open)..<close]
        let values = inner.split(separator: ",").map { metres(String($0).trimmingCharacters(in: .whitespaces), unit: unit == "ft.in" ? "ft" : unit) }
        guard !values.isEmpty, values.allSatisfy({ $0 != nil }) else { return text }
        let converted = values.map { m -> String in
            system == .metric ? String(format: "%.2f", m!) : String(format: "%.2f", m! / metresPerFoot)
        }
        return String(text[..<open]) + "(" + converted.joined(separator: ", ") + (system == .metric ? " m)" : " ft)")
            + String(text[text.index(after: close)...])
    }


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
