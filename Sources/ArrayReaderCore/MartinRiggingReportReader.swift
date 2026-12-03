import Foundation

/// Reads a Martin Audio DISPLAY "Rigging Report for Array" (the HTML report printed to PDF;
/// checked against a WPL report). One array per report:
///
///     Rigging Report for Array : Main - 03-Jun-2025 10:52:54
///       Splay                                Properties
///       Type ang                             Value Unit
///     1    WPL Aim                           Aiming
///     2    WPL    0.5    Design Aim    -5.9    deg
///     3    WPL    1      Bottom Ang    -50.4   deg
///     ...                Method    flown
///     6    WPL    2    2                     <- the lift point number lands on a box row
///     Lift
///     Point
///                        Height    38.00    ft
///                        Total Mass    1856    lbs   Front Load  690  lbs   Read Load  1166  lbs
///
/// The properties column shares lines with the box table, so each line is split into
/// the box cells and the property cells after them.
public enum MartinRiggingReportReader: DesignTextReader {
    public static func confidence(for text: String) -> Double {
        var score = 0.0
        if text.contains("Rigging Report for Array") { score += 0.5 }
        if text.contains("Design Aim") { score += 0.2 }
        if text.contains("D2P file") || text.contains("BGVC1") { score += 0.3 }
        return score
    }

    private static let labels = ["Design Aim", "Bottom Ang", "Method", "Height", "X Dist", "Total Mass",
                                 "Front Load", "Rear Load", "Read Load"]

    public static func read(_ text: String, name: String) throws -> SystemDesign {
        var design = SystemDesign(name: name, vendor: "Martin Audio DISPLAY report", arrays: [])
        var array = LineArray(name: name, elements: [])
        var stream: [String] = []      // property cells in reading order
        var inTable = false

        for raw in text.components(separatedBy: .newlines) {
            // An embedded image's placeholder (U+FFFC) can sit between two cells with no space,
            // e.g. "12    WPL    7.5\u{FFFC}Read Load": treat it as a column break.
            let line = raw.replacingOccurrences(of: "\u{FFFC}", with: "    ").trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if let g = TextMatch.groups(line, #"Rigging Report for Array\s*:\s*(.+?)\s+-\s+\d{1,2}-\w{3}-\d{4}"#) {
                array.name = g[1]; continue
            }
            if let g = TextMatch.groups(line, #"^D2P file\s*:\s*(.+)$"#) {
                design.name = g[1].trimmingCharacters(in: .whitespaces); continue
            }
            if line.hasPrefix("Type") && line.contains("ang") { inTable = true; continue }
            guard inTable else { continue }

            var cells = TextMatch.split(line, #"\s{2,}"#)
            // Box row: number, type, splay ("Aim" on the top box). Type and splay may share a cell.
            if cells.count >= 2, cells[0].count <= 3, Int(cells[0]) != nil {
                var box = Enclosure(label: "#\(cells[0])", model: cells[1])
                var used = 2
                if let g = TextMatch.groups(cells[1], #"^(.+?)\s+Aim$"#) {
                    box.model = g[1]
                } else if let g = TextMatch.groups(cells[1], #"^(.+?)\s+(-?\d+(?:\.\d+)?)$"#) {
                    box.model = g[1]; box.splay = Double(g[2])
                } else if cells.count >= 3 {
                    if cells[2] == "Aim" { used = 3 }
                    else if let v = TextMatch.number(cells[2]) { box.splay = v; used = 3 }
                }
                array.elements.append(box)
                cells.removeFirst(used)
            }
            stream.append(contentsOf: cells)
        }

        // Properties: a label followed by its value (and unit).
        var values: [String: (String, String?)] = [:]
        for (i, cell) in stream.enumerated() {
            // The lift point number can land before "Lift Point", between the two words, or after them.
            if cell == "Lift", i + 1 < stream.count {
                if stream[i + 1] == "Point" {
                    if i > 0, Int(stream[i - 1]) != nil { values["Lift Point"] = (stream[i - 1], nil) }
                    else if i + 2 < stream.count, Int(stream[i + 2]) != nil { values["Lift Point"] = (stream[i + 2], nil) }
                } else if Int(stream[i + 1]) != nil, i + 2 < stream.count, stream[i + 2] == "Point" {
                    values["Lift Point"] = (stream[i + 1], nil)
                }
            }
            guard let label = labels.first(where: { cell == $0 }), i + 1 < stream.count else { continue }
            let value = stream[i + 1]
            let unit = i + 2 < stream.count && !labels.contains(stream[i + 2]) && stream[i + 2].count <= 4
                && TextMatch.number(stream[i + 2]) == nil ? stream[i + 2] : nil
            values[label] = (value, unit)
        }
        // Some layouts keep a label and value in one cell ("Method flown").
        for cell in stream {
            for label in labels where values[label] == nil && cell.hasPrefix(label + " ") {
                let rest = cell.dropFirst(label.count + 1).split(separator: " ").map(String.init)
                if let v = rest.first { values[label] = (v, rest.count > 1 ? rest[1] : nil) }
            }
        }

        guard !array.elements.isEmpty else { throw ImportError.noArraysFound }

        let lengthUnit = values["Height"]?.1 ?? values["X Dist"]?.1 ?? "m"
        design.distanceUnit = lengthUnit == "ft" ? "ft" : "m"
        let massUnit = values["Total Mass"]?.1 ?? "kg"
        design.weightUnit = massUnit.hasPrefix("lb") ? "lb" : "kg"
        func weight(_ key: String) -> String? { values[key].map { "\($0.0) \($0.1 ?? massUnit)" } }

        array.siteAngle = values["Design Aim"].flatMap { TextMatch.number($0.0) }
        array.bottomAngle = values["Bottom Ang"].flatMap { TextMatch.number($0.0) }
        if let method = values["Method"]?.0.lowercased() {
            array.deployment = method.contains("stack") || method.contains("ground") ? .stacked : .flown
            array.configuration = method
            // A flown array hangs from a grid. The report doesn't name it, so the drawing gets a
            // generic frame on top and the pick line comes from it.
            if array.deployment == .flown { array.frame = "Grid" }
        }
        array.pickPoint = values["Lift Point"]?.0
        array.pickHeight = values["Height"]?.0
        array.totalWeight = weight("Total Mass")
        array.frontMotorLoad = weight("Front Load")
        array.rearMotorLoad = weight("Rear Load") ?? weight("Read Load")   // DISPLAY prints "Read Load"

        // Aim per box, walking down from the design aim by the splays. DISPLAY's bottom angle
        // includes a little rigging slack per joint (its own maths), so spread the difference
        // evenly over the joints and land on the printed bottom angle.
        if var current = array.siteAngle {
            let joints = max(array.elements.count - 1, 1)
            let summed = current - array.elements.dropFirst().compactMap(\.splay).reduce(0, +)
            let slack = array.bottomAngle.map { ($0 - summed) / Double(joints) } ?? 0
            for j in array.elements.indices {
                if j > 0 { current -= array.elements[j].splay ?? 0; current += slack }
                array.elements[j].site = (current * 100).rounded() / 100
            }
        }
        array.id = 0
        design.arrays = [array]
        return design
    }
}
