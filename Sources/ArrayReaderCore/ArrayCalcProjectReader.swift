import Foundation
#if canImport(SQLite3)
import SQLite3
#endif

/// Reads d&b ArrayCalc project (.dbpr) and ArrayCalc Viewer (.dbev) files.
/// Both are plain SQLite databases with the same schema (checked against
/// ArrayCalc 12.0.5 and 12.2.1). Values are stored in metres, kilograms and degrees.
///
/// - SourceGroups: one per array. Type 1 = line array, 2 = point sources,
///   3 = subwoofer array, 5 = unused channels. Mounting 1 = on the ground.
///   A left/right pair is two rows: the first points at its mirror with NextSourceGroupId.
/// - FlyingFrames: frame per array (Type 2 = flying frame, 4 = pullback or compression frame) with
///   front/rear/single pick-point holes (stored 0-based) and loads.
/// - Cabinets + CabinetsAdditionalData: per box, PositionIndex order, SplayAngle,
///   VerticalAngle (absolute aim, negative = down), HorizontalAngle.
/// - Cabinets.DeviceId + AmplifierChannel → Devices (amp name, model): boxes on the same
///   channel are jumpered together.
/// - Link mode is per array: SourceGroupsAdditionalData.CompressionModeEnable 1 = compression
///   mode, else tension. The per-box CompressionState isn't what ArrayCalc shows (a pullback
///   array in tension mode still has boxes at 1), so it is ignored.
public enum ArrayCalcProjectReader {
    public static func read(fileAt url: URL, name: String) throws -> SystemDesign {
        #if canImport(SQLite3)
        let db = try SQLiteDB(url: url)
        var design = SystemDesign(name: name, vendor: "ArrayCalc project", distanceUnit: "m", weightUnit: "kg", arrays: [])
        if let project = try db.rows("SELECT ProjectName FROM ProjectInformation LIMIT 1").first?["ProjectName"]?.text,
           !project.isEmpty {
            design.name = project
        }

        let groups = try db.rows("""
            SELECT s.SourceGroupId AS id, s.Type AS type, s.Name AS name, s.OrderIndex AS ord,
                   s.NextSourceGroupId AS next, s.Mounting AS mounting,
                   a.System AS system, a.HorizontalAiming AS pan, a.HeightLowestEdge AS lowest,
                   a.CompressionModeEnable AS compression, a.CompressionForce AS compressionForce
            FROM SourceGroups s LEFT JOIN SourceGroupsAdditionalData a USING (SourceGroupId)
            """)
        let frames = try db.rows("""
            SELECT SourceGroupId AS gid, Type AS type, DisplayName AS name, FrameAngle AS angle,
                   FrontPickPointHole AS fh, RearPickPointHole AS rh, SinglePickPointHole AS sh,
                   TotalWeight AS total, FrontPickPointWeight AS fw, RearPickPointWeight AS rw
            FROM FlyingFrames ORDER BY PositionIndex
            """)
        let cabinets = try db.rows("""
            SELECT c.SourceGroupId AS gid, c.PositionIndex AS pos, c.OrderIndex AS ord,
                   c.HorizontalAngle AS h, c.VerticalAngle AS v, a.Name AS model, a.SplayAngle AS splay,
                   c.AmplifierChannel AS channel, d.Name AS ampName, d.Model AS ampModel
            FROM Cabinets c LEFT JOIN CabinetsAdditionalData a USING (CabinetId)
                 LEFT JOIN Devices d ON d.DeviceId = c.DeviceId
            ORDER BY c.SourceGroupId, c.PositionIndex, c.OrderIndex
            """)

        // Primary groups in their display order, each followed by its mirrored partner.
        let byID = Dictionary(groups.compactMap { g in g["id"]?.int.map { ($0, g) } }, uniquingKeysWith: { a, _ in a })
        var ordered: [(row: SQLiteDB.Row, mirror: Bool)] = []
        for g in groups.filter({ ($0["ord"]?.int ?? -1) >= 0 }).sorted(by: { ($0["ord"]?.int ?? 0) < ($1["ord"]?.int ?? 0) }) {
            ordered.append((g, false))
            if let next = g["next"]?.int, next != 0, let m = byID[next] { ordered.append((m, true)) }
        }

        for (g, mirror) in ordered {
            guard let gid = g["id"]?.int, let type = g["type"]?.int, type != 5 else { continue }
            let baseName = g["name"]?.text?.trimmingCharacters(in: .whitespaces) ?? "Array"
            let boxes = cabinets.filter { $0["gid"]?.int == gid }
            guard !boxes.isEmpty else { continue }

            var array = LineArray(name: mirror ? "\(baseName) (mirror)" : baseName, elements: [])
            array.azimuth = g["pan"]?.double
            let onGround = g["mounting"]?.int == 1
            array.deployment = onGround ? .stacked : .flown
            let system = g["system"]?.text ?? ""
            let myFrames = frames.filter { $0["gid"]?.int == gid }
            let lowerFrame = myFrames.first(where: { $0["type"]?.int == 4 })

            switch type {
            case 1:
                array.group = "Line arrays"
                array.configuration = (onGround ? "ground-stacked" : "flown") + (system.isEmpty ? "" : " \(system) array")
                // Only systems with a compression mode (SL-Series) carry a compression force.
                if (g["compressionForce"]?.double ?? -1) > 0 {
                    array.linkMode = g["compression"]?.int == 1 ? "compression" : "tension"
                }
                array.elements = boxes.enumerated().map { i, c in
                    Enclosure(label: "#\(i + 1)", model: c["model"]?.text ?? "?",
                              splay: c["splay"]?.double, site: c["v"]?.double.map(round1), amp: amp(c))
                }
                array.siteAngle = array.elements.first?.site ?? nil
                if let lowest = g["lowest"]?.double, !onGround { array.bottomElevation = String(format: "%.2f", lowest) }
            case 3:
                array.group = "Subwoofer arrays"
                array.configuration = "sub array" + (onGround ? " on the ground" : "")
                array.elements = boxes.map { c in
                    let pos = c["pos"]?.int ?? 0, ord = c["ord"]?.int ?? 1
                    return Enclosure(label: "P\(pos).\(ord)", model: c["model"]?.text ?? "?",
                                     pin: "pan \(Enclosure.formatAngle(round1(c["h"]?.double ?? 0)))", amp: amp(c))
                }
            default:
                array.group = "Point sources"
                array.configuration = "point sources" + (onGround ? " on the ground" : "")
                array.elements = boxes.enumerated().map { i, c in
                    Enclosure(label: "#\(i + 1)", model: c["model"]?.text ?? "?",
                              pin: "tilt \(Enclosure.formatAngle(round1(c["v"]?.double ?? 0))), pan \(Enclosure.formatAngle(round1(c["h"]?.double ?? 0)))",
                              amp: amp(c))
                }
            }

            // Frame, pick points and loads.
            if let f = myFrames.first(where: { $0["type"]?.int == 2 }) ?? myFrames.first {
                var parts = [f["name"]?.text ?? "Frame"]
                if let a = f["angle"]?.double { parts.append("angle \(Enclosure.formatAngle(round1(a)))") }
                if let lf = lowerFrame, lf["name"]?.text != f["name"]?.text {
                    parts.append("with \(lf["name"]?.text ?? "pullback")")
                }
                array.frame = parts.joined(separator: ", ")
                let fh = f["fh"]?.double ?? -1, rh = f["rh"]?.double ?? -1, sh = f["sh"]?.double ?? -1
                if fh >= 0 { array.pickPoint = "front hole \(hole(fh))" + (sh >= 0 ? " · single-point hole \(hole(sh))" : "") }
                if rh >= 0 { array.rearPickPoint = "rear hole \(hole(rh))" }
                if let w = f["total"]?.double, w > 0 { array.totalWeight = String(format: "%.1f kg", w) }
                if let w = f["fw"]?.double, w > 0 { array.frontMotorLoad = String(format: "%.1f kg", w) }
                if let w = f["rw"]?.double, w > 0 { array.rearMotorLoad = String(format: "%.1f kg", w) }
                if array.siteAngle == nil { array.siteAngle = f["angle"]?.double.map(round1) }
            }

            array.id = design.arrays.count
            design.arrays.append(array)
        }

        guard !design.arrays.isEmpty else { throw ImportError.noArraysFound }
        return design
        #else
        throw ImportError.unsupportedFile("dbpr (SQLite not available)")
        #endif
    }

    /// "MAINS L 01-02 (D90) ch A": the amplifier's name and model and its output channel
    /// (d&b amps label channels A–D). nil when the box isn't patched to an amp.
    static func amp(_ c: SQLiteDB.Row) -> String? {
        guard let channel = c["channel"]?.int, channel > 0, let model = c["ampModel"]?.text else { return nil }
        let name = c["ampName"]?.text?.trimmingCharacters(in: .whitespaces) ?? ""
        let letter = channel <= 26 ? String(UnicodeScalar(UInt8(64 + channel))) : String(channel)
        return (name.isEmpty ? model : "\(name) (\(model))") + " ch \(letter)"
    }

    static func round1(_ v: Double) -> Double { (v * 10).rounded() / 10 }
    /// Holes are stored from 0; ArrayCalc shows them from 1 (confirmed in the ArrayCalc app:
    /// stored front 0 / rear 25 / single 18 displays as 1 / 26 / 19).
    static func hole(_ stored: Double) -> String {
        let v = stored + 1
        return v.rounded() == v ? String(Int(v)) : String(format: "%g", v)
    }
}

#if canImport(SQLite3)
/// Read-only SQLite access, just enough for vendor project files.
final class SQLiteDB {
    enum Value {
        case int(Int), double(Double), text(String), null
        var int: Int? { switch self { case .int(let i): return i; case .double(let d): return Int(d); default: return nil } }
        var double: Double? { switch self { case .int(let i): return Double(i); case .double(let d): return d; default: return nil } }
        var text: String? { switch self { case .text(let s): return s; case .int(let i): return String(i); case .double(let d): return String(d); case .null: return nil } }
    }
    typealias Row = [String: Value]

    private var handle: OpaquePointer?

    init(url: URL) throws {
        // immutable=1: never write or create journal files next to the user's document.
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = "file"
        components?.queryItems = [URLQueryItem(name: "mode", value: "ro"), URLQueryItem(name: "immutable", value: "1")]
        let uri = components?.string ?? url.path
        guard sqlite3_open_v2(uri, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open"
            sqlite3_close(handle)
            throw ImportError.unreadable(message)
        }
    }

    deinit { sqlite3_close(handle) }

    func rows(_ sql: String) throws -> [Row] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw ImportError.unreadable(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(stmt) }
        var out: [Row] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            var row: Row = [:]
            for i in 0..<sqlite3_column_count(stmt) {
                let name = String(cString: sqlite3_column_name(stmt, i))
                switch sqlite3_column_type(stmt, i) {
                case SQLITE_INTEGER: row[name] = .int(Int(sqlite3_column_int64(stmt, i)))
                case SQLITE_FLOAT: row[name] = .double(sqlite3_column_double(stmt, i))
                case SQLITE_TEXT: row[name] = .text(String(cString: sqlite3_column_text(stmt, i)))
                default: row[name] = .null
                }
            }
            out.append(row)
        }
        return out
    }
}
#endif
