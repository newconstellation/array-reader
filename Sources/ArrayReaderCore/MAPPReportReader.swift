import Foundation

/// Reads the text of a MAPP 3D Loudspeaker System Report PDF. Unlike the project
/// file, the report carries rear/front pick-up loads and the total weight.
///
///     Loudspeaker System Name:      MAIN L PAN
///                  Rear Point (ft)                    Front Point (ft)
///        X       Y       Z        X       Y       Z
///      0.93  -24.00  25.31      4.50  -24.00  25.00
///               Rear Load: 732.22 lb           Front Load: 677.78 lb
///        x (Roll)  y (Tilt)  z (Pan)         Total Weight:
///          0.00     5.00     0.00              1410.00 lb
///     Distance to Base (Lowest point):          14.20 ft
///                  Grid tilt: 5.00 Down          Total splay: 13.50
///      ID      Model           Splay Angle   Element Tilt   Element Face
///           MG-PANTHER-Forward     0.00          5.00
///       1      PANTHER-L          0.00          5.00          Front
///
/// Single loudspeakers have "Position (ft) / Rotation (°)" and no element table;
/// their model comes from the Processing Patch table.
public enum MAPPReportReader: DesignTextReader {
    public static func confidence(for text: String) -> Double {
        var score = 0.0
        if text.contains("Loudspeaker System Name:") { score += 0.6 }
        if text.contains("MAPP 3D") { score += 0.2 }
        if text.contains("Processing Patch") { score += 0.2 }
        return score
    }

    private enum Expect { case pointsHeader, points, rotation, reference }
    private enum Table { case elements, patch }

    public static func read(_ text: String, name: String) throws -> SystemDesign {
        var design = SystemDesign(name: name, vendor: "MAPP 3D report", arrays: [])
        var current: LineArray?
        var patchModels: [String] = []
        var patchOutputs: [String?] = []      // processor · output channel, per patch row
        var distanceToBase: Double?
        var expect: Expect?
        var table: Table?

        func flush() {
            guard var a = current else { return }
            if a.elements.isEmpty {
                let site = a.siteAngle
                a.elements = patchModels.enumerated().map { Enclosure(label: "#\($0.offset + 1)", model: $0.element, site: site) }
            }
            if patchOutputs.count == a.elements.count {
                for i in a.elements.indices { a.elements[i].amp = patchOutputs[i] }
            }
            if let d = distanceToBase {
                a.bottomElevation = String(format: "%.2f", d)
                // A grid sitting within a foot / 0.3 m of the floor is a ground stack.
                let groundLimit = design.distanceUnit == "ft" ? 1.0 : 0.3
                if d < groundLimit && a.frame != nil { a.deployment = .stacked; a.configuration = "ground stack" }
            }
            if !a.elements.isEmpty {
                a.id = design.arrays.count
                design.arrays.append(a)
            }
            current = nil
            patchModels = []
            patchOutputs = []
            distanceToBase = nil
            expect = nil
            table = nil
        }

        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if let g = TextMatch.groups(line, #"^Loudspeaker System Name:\s*(.+)$"#) {
                flush()
                current = LineArray(name: g[1], elements: [])
                continue
            }
            guard current != nil else { continue }
            let cells = TextMatch.split(line, #"\s{2,}"#)

            switch expect {
            case .pointsHeader?:
                expect = .points
                continue
            case .points?:
                let n = numbers(line)
                if n.count == 6 {
                    current?.rearPickPoint = "rear (\(xyz(n[0..<3])))"
                    current?.pickPoint = "front (\(xyz(n[3..<6])))"
                    current?.configuration = "flown, front and rear pick-up"
                }
                expect = nil
                continue
            case .rotation?:
                let n = numbers(line)
                if n.count >= 6 {            // single loudspeaker: X Y Z roll tilt pan
                    current?.siteAngle = -n[4]; current?.azimuth = n[5]
                } else if n.count >= 3 {     // array: roll tilt pan [weight]
                    current?.siteAngle = -n[1]; current?.azimuth = n[2]
                }
                if let w = cells.last, w.hasSuffix("lb") || w.hasSuffix("kg") { current?.totalWeight = w }
                expect = nil
                continue
            case .reference?:
                if let first = cells.first, cells.count > 1 {
                    current?.configuration = "single loudspeaker, reference: \(first)"
                    current?.totalWeight = cells.last
                }
                expect = nil
                continue
            case nil:
                break
            }

            if let g = TextMatch.groups(line, #"(?:Rear Point|Position) \((\w+)\)"#) {
                design.distanceUnit = g[1]
                if line.contains("Rear Point") { expect = .pointsHeader; continue }
            }
            if line.contains("x (Roll)") { expect = .rotation; continue }
            if line.hasPrefix("Reference point:") { expect = .reference; continue }
            if let g = TextMatch.groups(line, #"Rear Load:\s*([\d.,]+\s*\w+)\s+Front Load:\s*([\d.,]+\s*\w+)"#) {
                current?.rearMotorLoad = g[1]
                current?.frontMotorLoad = g[2]
                if let unit = g[2].split(separator: " ").last { design.weightUnit = String(unit) }
                continue
            }
            if let g = TextMatch.groups(line, #"^Distance to Base[^:]*:\s*(-?[\d.,]+)"#) {
                distanceToBase = TextMatch.number(g[1]); continue
            }
            if let g = TextMatch.groups(line, #"^Grid tilt:\s*(-?[\d.,]+)\s*(Down|Up)?"#), let v = TextMatch.number(g[1]) {
                current?.siteAngle = g[2] == "Up" ? v : -v; continue
            }
            if line.hasPrefix("ID"), line.contains("Splay Angle") { table = .elements; continue }
            if line.hasPrefix("ID"), line.contains("Processor Name") { table = .patch; continue }
            if line.hasPrefix("Processing Patch") || line.hasPrefix("Array Elements") || line == "Notes"
                || line.hasPrefix("Array Dimensions") || line.hasPrefix("Position and weight") {
                table = nil; continue
            }

            switch table {
            case .elements?:
                if let id = cells.first, Int(id) != nil, cells.count >= 4 {
                    let tilt = TextMatch.number(cells[3])
                    current?.elements.append(Enclosure(label: "#\(id)", model: cells[1],
                                                       splay: TextMatch.number(cells[2]),
                                                       site: tilt.map { -$0 }))
                } else if cells.count == 3 {
                    current?.frame = cells[0]      // grid row has no ID
                }
            case .patch?:
                if let id = cells.first, Int(id) != nil, cells.count >= 3 {
                    patchModels.append(cells[1])
                    patchOutputs.append(output(cells.dropFirst(2)))
                } else if cells.count == 3 {
                    patchModels.append(cells[0])
                    patchOutputs.append(output(cells.dropFirst(1)))
                }
            case nil:
                break
            }
        }
        flush()

        guard !design.arrays.isEmpty else { throw ImportError.noArraysFound }
        return design
    }

    /// "GALAXY 816 1 · PAN 1-2" from the Processor Name and Output Channel cells.
    static func output(_ cells: ArraySlice<String>) -> String? {
        let parts = cells.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func numbers(_ s: String) -> [Double] {
        guard let re = try? NSRegularExpression(pattern: #"-?\d+(?:\.\d+)?"#) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap {
            Range($0.range, in: s).flatMap { Double(s[$0]) }
        }
    }

    static func xyz(_ n: ArraySlice<Double>) -> String {
        n.map { String(format: "%.2f", $0) }.joined(separator: ", ")
    }
}
