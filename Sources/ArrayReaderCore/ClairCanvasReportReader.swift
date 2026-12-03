import Foundation

/// Reads a Clair Bros Canvas speaker report PDF (checked against one printed from Canvas in 2026).
///
/// The page holds several arrays side by side, each a block like this:
///
///     1 CO10 Main L+R(Pair)
///         Compression
///     Cab Model()     Splay CKT NFC      Aim
///       1 CO10 H80    Frame             +/- 0°
///                           1
///       2 CO10 H80      2.0              Slider
///       3 CO10 H80      2.0              Rear
///                           2            Wt* (tot)
///      ...                               1784.2lbs  Trim (T)  36.12ft  Angle (T)  7.78°  ...
///
/// Columns only make sense by position, so this reader takes positioned text runs
/// rather than lines. A circuit number (CKT) sits level with the middle of the boxes
/// it drives, so each circuit is given the run of boxes centred on it; NFC values sit
/// beside their circuit.
public enum ClairCanvasReportReader: DesignLayoutReader {
    public typealias Run = PDFContentText.Run

    public static func confidence(for runs: [Run]) -> Double {
        let text = runs.map(\.text).joined(separator: "\n")
        var score = 0.0
        if text.contains("Model()") { score += 0.4 }
        if text.contains("CKT") && text.contains("NFC") { score += 0.3 }
        if text.contains("Trim (T)") || text.contains("Angle (B)") { score += 0.3 }
        return score
    }

    /// A run with its top-down position (PDF y grows upward).
    private struct Cell { var x: Double; var top: Double; var size: Double; var text: String }

    private struct Block {
        var left: Double, right: Double
        var headerTop: Double
        var splayX: Double, cktX: Double, nfcX: Double
    }

    private static let aimLabels: Set<String> = ["Slider", "Wt* (tot)", "Trim (T)", "Angle (T)", "Trim (B)",
                                                 "Angle (B)", "Pick (F)", "Wt (F)", "Pick (R)", "Wt (R)"]

    public static func read(_ runs: [Run], name: String) throws -> SystemDesign {
        let cells = runs.map { Cell(x: $0.x, top: -$0.y, size: $0.size, text: $0.text.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.text.isEmpty }
        var design = SystemDesign(name: name, vendor: "Clair Bros Canvas report", arrays: [])
        if let project = cells.first(where: { $0.text.hasPrefix("Project:") }) {
            let file = project.text.dropFirst("Project:".count).trimmingCharacters(in: .whitespaces)
            if !file.isEmpty { design.name = (file as NSString).deletingPathExtension }
        }
        let all = cells.map(\.text).joined(separator: " ")
        design.distanceUnit = all.range(of: #"\d(ft|')\b"#, options: .regularExpression) != nil ? "ft" : "m"
        design.weightUnit = all.contains("lbs") ? "lb" : "kg"

        // Column headers: every "Cab Model()" starts a block; its line gives the other columns.
        // "Cab" and "Model()" can come out as one run or two, depending on the PDF's spacing.
        let headers = cells.filter { c in
            (c.text.hasPrefix("Cab") && c.text.contains("Model")) ||
            (c.text == "Cab" && cells.contains { $0.text.hasPrefix("Model") && abs($0.top - c.top) < c.size * 0.5
                                                 && $0.x > c.x && $0.x < c.x + c.size * 6 })
        }.sorted { ($0.top, $0.x) < ($1.top, $1.x) }
        var blocks: [Block] = []
        for (i, h) in headers.enumerated() {
            let line = cells.filter { abs($0.top - h.top) < h.size * 0.5 && $0.x >= h.x }.sorted { $0.x < $1.x }
            let next = headers.dropFirst(i + 1).first { abs($0.top - h.top) < h.size * 0.5 }
            let right = next.map { $0.x - 3 } ?? .infinity
            func column(_ word: String) -> Double? {
                for run in line where run.x < right {
                    if let r = run.text.range(of: word) {
                        let offset = run.text.distance(from: run.text.startIndex, to: r.lowerBound)
                        let source = runs.first { $0.text.trimmingCharacters(in: .whitespaces) == run.text && abs(-$0.y - run.top) < 0.01 && $0.x == run.x }
                        return source?.x(ofCharacter: offset) ?? run.x + run.size * 0.5 * Double(offset)
                    }
                }
                return nil
            }
            guard let splay = column("Splay"), let ckt = column("CKT"), let nfc = column("NFC") else { continue }
            blocks.append(Block(left: h.x - 3, right: right, headerTop: h.top, splayX: splay, cktX: ckt, nfcX: nfc))
        }

        for block in blocks {
            // Rows of this block run from its header down to the next header line below it.
            let bottom = blocks.map(\.headerTop).filter { $0 > block.headerTop + 1 }.min() ?? .infinity
            let inBlock = cells.filter { $0.x >= block.left && $0.x < block.right }
            let body = inBlock.filter { $0.top > block.headerTop + 1 && $0.top < bottom - 1 }
            if var array = readBlock(block, body: body, above: inBlock.filter { $0.top < block.headerTop - 1 }) {
                array.id = design.arrays.count
                design.arrays.append(array)
            }
        }
        guard !design.arrays.isEmpty else { throw ImportError.noArraysFound }
        return design
    }

    private static func readBlock(_ block: Block, body: [Cell], above: [Cell]) -> LineArray? {
        // Title: the nearest "N Name" above the header; the line between them is the rigging mode.
        let titleCell = above.filter { TextMatch.groups($0.text, #"^\d+\s+\S"#) != nil }.max { $0.top < $1.top }
        let name = titleCell.flatMap { TextMatch.groups($0.text, #"^\d+\s+(.+)$"#)?[1] } ?? "Array"
        let mode = titleCell.flatMap { t in above.filter { $0.top > t.top + 1 }.min { $0.top < $1.top }?.text }

        func kind(_ c: Cell) -> String {
            if c.x < block.splayX - 4 { return "box" }
            if c.x < block.cktX - 4 { return "splay" }
            if c.x < block.nfcX - 4 { return "ckt" }
            if c.x < block.nfcX + 15 { return "nfc" }
            return "aim"
        }

        // Box rows: the number and model, sometimes one run, sometimes two.
        // Group by height first, then read each row left to right: the number and the model can sit
        // a fraction of a point apart vertically.
        let boxCells = body.filter { kind($0) == "box" }.sorted { $0.top < $1.top }
        var rowCells: [[Cell]] = []
        for c in boxCells {
            if let first = rowCells.last?.first, abs(first.top - c.top) < c.size * 0.5 { rowCells[rowCells.count - 1].append(c) }
            else { rowCells.append([c]) }
        }
        let rows: [(top: Double, size: Double, text: String)] = rowCells.map { cells in
            (cells[0].top, cells[0].size, cells.sorted { $0.x < $1.x }.map(\.text).joined(separator: " "))
        }
        var boxes: [(top: Double, box: Enclosure)] = []
        for row in rows {
            guard let g = TextMatch.groups(row.text, #"^(\d+)\s+(.+)$"#) else { continue }
            var box = Enclosure(label: "#\(g[1])", model: g[2].trimmingCharacters(in: .whitespaces))
            if let s = body.first(where: { kind($0) == "splay" && abs($0.top - row.top) < row.size * 0.5 }) {
                if let v = Double(s.text) { box.splay = v } else { box.pin = s.text }
            }
            boxes.append((row.top, box))
        }
        guard !boxes.isEmpty else { return nil }

        // Circuits: each takes the run of boxes centred on its number.
        let circuits = body.filter { kind($0) == "ckt" && Int($0.text) != nil }.sorted { $0.top < $1.top }
        let nfcs = body.filter { kind($0) == "nfc" && Double($0.text) != nil }
        var next = 0
        for ckt in circuits {
            // Skip boxes above this circuit that no circuit drives.
            while next < boxes.count, boxes[next].top < ckt.top,
                  abs(centre(boxes, next, bestEnd(boxes, from: next, centre: ckt.top)) - ckt.top) > ckt.size {
                next += 1
            }
            guard next < boxes.count else { break }
            let end = bestEnd(boxes, from: next, centre: ckt.top)
            var amp = "CKT \(ckt.text)"
            if let nfc = nfcs.first(where: { abs($0.top - ckt.top) < ckt.size * 0.5 }) { amp += " · NFC \(nfc.text)" }
            for i in next...end { boxes[i].box.amp = amp }
            next = end + 1
        }

        // Aim column: the pair's azimuth, then label / value pairs.
        let aim = body.filter { kind($0) == "aim" }.sorted { $0.top < $1.top }
        var values: [String: String] = [:]
        var azimuth: Double?
        var i = 0
        while i < aim.count {
            let t = aim[i].text
            if aimLabels.contains(t) {
                if i + 1 < aim.count, !aimLabels.contains(aim[i + 1].text) { values[t] = aim[i + 1].text; i += 2; continue }
            } else if azimuth == nil, t.contains("°"), values.isEmpty {
                azimuth = TextMatch.firstNumber(t)
            }
            i += 1
        }

        // A PowerShell (PS10) hung under the boxes is the system's amplifier, not a speaker.
        let amps = boxes.filter { isAmplifier($0.box.model) }.map(\.box.model)
        var array = LineArray(name: name, elements: boxes.map(\.box).filter { !isAmplifier($0.model) })
        let pair = name.contains("(Pair)") || name.contains("L+R")
        var config = pair ? "L+R pair" : nil
        if let azimuth, azimuth != 0 { config = (config.map { $0 + ", " } ?? "") + "±\(Enclosure.formatAngle(azimuth)) horizontal" }
        for amp in amps { config = (config.map { $0 + ", " } ?? "") + "\(amp) amplifier hung below" }
        array.configuration = config
        array.azimuth = azimuth
        if let mode, !mode.isEmpty { array.linkMode = mode.lowercased() }
        if array.elements.contains(where: { $0.pin == "Frame" }) {
            array.frame = "Frame" + (values["Slider"].map { ", slider \($0)" } ?? "")
        }
        array.siteAngle = values["Angle (T)"].flatMap(TextMatch.firstNumber)
        array.bottomAngle = values["Angle (B)"].flatMap(TextMatch.firstNumber)
        array.topTrim = values["Trim (T)"].map(stripUnit)
        array.bottomElevation = values["Trim (B)"].map(stripUnit)
        array.totalWeight = values["Wt* (tot)"].map(spacedWeight)
        array.pickPoint = values["Pick (F)"]
        array.frontMotorLoad = values["Wt (F)"].map(spacedWeight)
        if let rear = values["Wt (R)"], (Units.kilograms(spacedWeight(rear)) ?? 0) > 0 {
            array.rearMotorLoad = spacedWeight(rear)
            array.rearPickPoint = values["Pick (R)"].map { $0.replacingOccurrences(of: " ", with: "") }
            array.motors = 2
        } else if array.pickPoint != nil {
            array.motors = 1
        }

        // Aim per box, walking down from the top angle by the splays.
        if var current = array.siteAngle {
            for j in array.elements.indices {
                if j > 0 { current -= array.elements[j].splay ?? 0 }
                array.elements[j].site = current
            }
        }
        return array
    }

    /// Clair PowerShell amplifier racks (PS10…), listed in the box table but not speakers.
    static func isAmplifier(_ model: String) -> Bool {
        model.range(of: #"^PS\s?\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Vertical centre of boxes `a...b`.
    private static func centre(_ boxes: [(top: Double, box: Enclosure)], _ a: Int, _ b: Int) -> Double {
        (boxes[a].top + boxes[b].top) / 2
    }

    /// The last box of the run starting at `start` whose middle is closest to `centre`.
    private static func bestEnd(_ boxes: [(top: Double, box: Enclosure)], from start: Int, centre c: Double) -> Int {
        var best = start
        for end in start..<boxes.count {
            if abs(centre(boxes, start, end) - c) < abs(centre(boxes, start, best) - c) { best = end }
            if centre(boxes, start, end) > c + 20 { break }
        }
        return best
    }

    /// "36.12ft" → "36.12".
    private static func stripUnit(_ s: String) -> String {
        TextMatch.groups(s, #"^(-?[\d.]+)"#)?[1] ?? s
    }

    /// "1784.2lbs" → "1784.2 lbs".
    private static func spacedWeight(_ s: String) -> String {
        guard let g = TextMatch.groups(s, #"^(-?[\d.,]+)\s*([A-Za-z]+)$"#) else { return s }
        return "\(g[1]) \(g[2])"
    }
}
