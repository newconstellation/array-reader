import Foundation

/// Reads the text of a Soundvision report PDF (checked against a 2026.4 report).
///
/// Layout, per source:
///     1. Group: Mains
///     1. Source: KARA L
///     Configuration: vertical, flown array
///     Bumper: M-BUMP+MBAR hole B
///     Front pickup position (X; Y; Z, ft.in): 6 (57.00; 6.11; 19.07)
///     Site: -7 °
///       #   Type     Angles (°)   Site (°)   Top Z (ft.in)   Bottom Z (ft.in)   Panflex
///     #1    KARA II          5         -7           19.00              18.02     55/55
/// Columns vary by source (no Angles for single boxes, no Panflex for some models),
/// tables can continue across pages, and groups can nest.
public enum SoundvisionReportReader: DesignTextReader {
    public static func confidence(for text: String) -> Double {
        var score = 0.0
        if text.contains("Soundvision") { score += 0.4 }
        if text.contains("Source:") { score += 0.3 }
        if text.contains("Physical configuration") { score += 0.3 }
        return score
    }

    /// Tracks nested numbered groups: each container remembers how many children it has seen.
    private struct Container { var name: String?; var count: Int }

    public static func read(_ text: String, name: String) throws -> SystemDesign {
        var design = SystemDesign(name: name, vendor: "Soundvision report", arrays: [])
        var stack: [Container] = [Container(name: nil, count: 0)]
        var current: LineArray?
        var header: [String]?
        var inWarnings = false

        func flush() {
            if var a = current, !a.elements.isEmpty {
                a.id = design.arrays.count
                design.arrays.append(a)
            }
            current = nil
            header = nil
            inWarnings = false
        }

        /// Places item number `n` (items are numbered within their parent group).
        /// A group goes to the shallowest container expecting `n`, a source to the
        /// deepest, which resolves "2. Group" after a group's single source.
        func place(_ n: Int, isGroup: Bool) {
            let order = isGroup ? Array(stack.indices) : Array(stack.indices.reversed())
            if let i = order.first(where: { stack[$0].count + 1 == n }) {
                stack.removeSubrange((i + 1)...)
            } else if isGroup {
                stack.removeSubrange(1...)
            }
            stack[stack.count - 1].count += 1
        }

        func groupPath() -> String? {
            let names = stack.compactMap(\.name)
            return names.isEmpty ? nil : names.joined(separator: " / ")
        }

        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || TextMatch.groups(line, #"^Page \d+ of \d+$"#) != nil { continue }

            if current == nil {
                if let g = TextMatch.groups(line, #"^File name:\s*(.+)$"#) {
                    design.name = (g[1] as NSString).deletingPathExtension; continue
                }
                if let g = TextMatch.groups(line, #"^Comments:\s*(.+)$"#) { design.comments = g[1]; continue }
            }
            if let g = TextMatch.groups(line, #"^Distance unit:\s*(\S+)"#) { design.distanceUnit = g[1]; continue }
            if let g = TextMatch.groups(line, #"^Weight unit:\s*(\S+)"#) { design.weightUnit = g[1]; continue }

            if let g = TextMatch.groups(line, #"^(\d+)\.\s*Group:\s*(.+)$"#), let n = Int(g[1]) {
                flush()
                place(n, isGroup: true)
                stack.append(Container(name: g[2], count: 0))
                continue
            }
            if let g = TextMatch.groups(line, #"^(\d+)\.\s*Source:\s*(.+)$"#), let n = Int(g[1]) {
                flush()
                place(n, isGroup: false)
                current = LineArray(name: g[2], group: groupPath(), elements: [])
                continue
            }
            guard current != nil else { continue }

            // "1. 2. Acoustic configuration" ends the physical part of a source.
            if TextMatch.groups(line, #"^\d+\.\s*\d+\.\s*Acoustic configuration"#) != nil {
                header = nil; inWarnings = false; continue
            }
            if TextMatch.groups(line, #"^\d+\.\s*\d+\.\s*Physical configuration"#) != nil { continue }

            let cells = TextMatch.split(line, #"\s{2,}"#)

            // Table header (repeats when a table continues on the next page).
            if cells.contains("Type"), cells.contains(where: { $0.hasPrefix("Site") }) {
                header = cells; inWarnings = false; continue
            }
            // Table row: "#3" or "C2 #1".
            if let header, let first = cells.first, TextMatch.groups(first, #"^(C\d+\s+)?#\d+$"#) != nil {
                current?.elements.append(row(cells, header: header))
                continue
            }

            if line == "Mechanical warnings:" { inWarnings = true; continue }
            if inWarnings {
                if line == "WARNING" || line == "CAUTION" { current?.warnings.append(line) }
                else if let last = current?.warnings.indices.last { current?.warnings[last] += " – " + line }
                continue
            }

            guard let kv = TextMatch.groups(line, #"^([^:]+):\s*(.*)$"#) else { continue }
            let key = kv[1].trimmingCharacters(in: .whitespaces), value = kv[2]
            switch key {
            case "Configuration":
                current?.configuration = value
                current?.deployment = value.contains("stacked") ? .stacked : .flown
            case "Bumper": current?.frame = value
            case "# motors": current?.motors = Int(value)
            case "Site": current?.siteAngle = TextMatch.leadingNumber(value)
            case "Azimuth": current?.azimuth = TextMatch.leadingNumber(value)
            case "Bottom elevation": current?.bottomElevation = value.components(separatedBy: " ").first
            case "Front motor load": current?.frontMotorLoad = value
            case "Rear motor load": current?.rearMotorLoad = value
            default:
                if key.hasPrefix("Front pickup position") { current?.pickPoint = TextMatch.label(beforeParen: value) }
                else if key.hasPrefix("Rear pickup position") { current?.rearPickPoint = TextMatch.label(beforeParen: value) }
                else if key.hasPrefix("Total weight") { current?.totalWeight = value }
                else if key.range(of: #"^(Front|Rear) (right|left) fixation"#, options: .regularExpression) != nil {
                    current?.fixations.append(TextMatch.label(beforeParen: value))
                }
            }
        }
        flush()

        guard !design.arrays.isEmpty else { throw ImportError.noArraysFound }
        return design
    }

    /// Maps cells to columns. Only the Angles cell can be blank (top box), so a
    /// row one cell short drops that column.
    static func row(_ cells: [String], header: [String]) -> Enclosure {
        var cols = header
        if cells.count < cols.count, let i = cols.firstIndex(where: { $0.hasPrefix("Angles") }) {
            cols.remove(at: i)
        }
        var box = Enclosure(label: cells[0], model: "")
        for (col, value) in zip(cols, cells) {
            if col == "Type" { box.model = value }
            else if col.hasPrefix("Angles") { box.splay = TextMatch.number(value) }
            else if col.hasPrefix("Site") { box.site = TextMatch.number(value) }
            else if col.hasPrefix("Top Z") { box.topZ = value }
            else if col.hasPrefix("Bottom Z") { box.bottomZ = value }
            else if col == "Panflex" { box.panflex = value }
        }
        return box
    }
}
