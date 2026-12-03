import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Reads a MAPP 3D project (.mapp): a ZIP holding XML files. The systems live in
/// loudspeaker.xml, units in project.xml. Checked against a project saved in 2026.
///
///     <FlownLSArray>
///       <Name>MAIN L PAN</Name> <TiltAngle>5</TiltAngle> <ToeAngle>0</ToeAngle> <LayerName>…</LayerName>
///       <FlownLSElement><Name>MG-PANTHER-Forward</Name><SplayAngle>0</SplayAngle>…   (grid)
///       <FlownLSElement><Name>PANTHER-L</Name><SplayAngle>1</SplayAngle>…
///
/// TiltAngle is degrees down; each element's tilt is the grid tilt plus the splays so far.
/// Point-source arrays and single loudspeakers use PointSourceLS*/IndividualLS*.
public enum MAPPProjectReader {
    public static func read(projectFile data: Data, name: String) throws -> SystemDesign {
        let speakers = try ZipReader.extract("loudspeaker.xml", from: data)
        let project = try? ZipReader.extract("project.xml", from: data)
        return try read(loudspeakerXML: speakers, projectXML: project, name: name)
    }

    public static func read(loudspeakerXML: Data, projectXML: Data?, name: String) throws -> SystemDesign {
        let root = try XMLTree.parse(loudspeakerXML)
        var design = SystemDesign(name: name, vendor: "MAPP 3D project", arrays: [])

        if let projectXML, let project = try? XMLTree.parse(projectXML) {
            switch project.first("distanceUnit")?.text.lowercased() {
            case "feet"?: design.distanceUnit = "ft"
            case "meters"?, "metres"?: design.distanceUnit = "m"
            default: break
            }
            switch project.first("weightUnit")?.text.lowercased() {
            case "pounds"?: design.weightUnit = "lb"
            case "kilograms"?: design.weightUnit = "kg"
            default: break
            }
        }

        for node in root.children {
            switch node.tag {
            case "FlownLSArray": design.arrays.append(flown(node))
            case "PointSourceLSArray": design.arrays.append(pointSource(node))
            case "IndividualLS": design.arrays.append(individual(node))
            default: continue
            }
        }
        design.arrays.removeAll { $0.elements.isEmpty }
        guard !design.arrays.isEmpty else { throw ImportError.noArraysFound }

        // File order is arbitrary; sort by layer, then name, so L/R pairs sit together.
        design.arrays.sort { a, b in
            if (a.group ?? "") != (b.group ?? "") { return (a.group ?? "") < (b.group ?? "") }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        for i in design.arrays.indices { design.arrays[i].id = i }
        return design
    }

    static func base(_ node: XMLTree.Node, configuration: String) -> LineArray {
        let tilt = node.double("TiltAngle") ?? 0
        return LineArray(name: node.first("Name")?.text ?? "Unnamed",
                         group: node.first("LayerName")?.text.nonEmpty,
                         configuration: configuration,
                         siteAngle: -tilt,
                         azimuth: node.double("ToeAngle"),
                         elements: [])
    }

    static func flown(_ node: XMLTree.Node) -> LineArray {
        var array = base(node, configuration: "flown array")
        var elements = node.children.filter { $0.tag == "FlownLSElement" }
        if let first = elements.first, isGrid(first.first("Name")?.text ?? "") {
            array.frame = first.first("Name")?.text
            elements.removeFirst()
        }
        var tilt = node.double("TiltAngle") ?? 0
        array.elements = elements.enumerated().map { i, e in
            let splay = e.double("SplayAngle") ?? 0
            tilt += splay
            return Enclosure(label: "#\(i + 1)", model: e.first("Name")?.text ?? "?", splay: splay, site: -tilt,
                             amp: output(e))
        }
        return array
    }

    /// Point-source arrays fan out around a centre; per-box aim isn't a simple
    /// downward chain, so only the splays are shown.
    static func pointSource(_ node: XMLTree.Node) -> LineArray {
        var array = base(node, configuration: "point-source array")
        array.elements = node.children.filter { $0.tag == "PointSourceLSElement" }.enumerated().map { i, e in
            Enclosure(label: "#\(i + 1)", model: e.first("Name")?.text ?? "?", splay: e.double("SplayAngle"),
                      amp: output(e))
        }
        return array
    }

    static func individual(_ node: XMLTree.Node) -> LineArray {
        let inverted = node.first("Inverted")?.text == "true"
        var array = base(node, configuration: inverted ? "single loudspeaker, inverted" : "single loudspeaker")
        let site = array.siteAngle
        array.elements = node.children.filter { $0.tag == "IndividualLSElement" }.enumerated().map { i, e in
            Enclosure(label: "#\(i + 1)", model: e.first("Name")?.text ?? "?", site: site, amp: output(e))
        }
        return array
    }

    /// "GALAXY 816 1 · Delays 1-2 LYON": the processor output feeding this element.
    static func output(_ e: XMLTree.Node) -> String? {
        let processor = e.first("ProcessorName")?.text.nonEmpty
        let channel = e.first("OutputChannelName")?.text.nonEmpty
        switch (processor, channel) {
        case let (p?, c?): return "\(p) · \(c)"
        case let (p?, nil): return p
        case let (nil, c?): return c
        default: return nil
        }
    }

    /// Rigging grids are listed as the first element (MTG-…, MG-…).
    static func isGrid(_ name: String) -> Bool {
        name.hasPrefix("MTG") || name.hasPrefix("MG-") || name.localizedCaseInsensitiveContains("grid")
    }
}

/// Tiny DOM built with XMLParser: enough for flat vendor XML.
enum XMLTree {
    final class Node {
        let tag: String
        var text = ""
        var children: [Node] = []
        init(tag: String) { self.tag = tag }

        func first(_ tag: String) -> Node? {
            for c in children {
                if c.tag == tag { return c }
                if let hit = c.first(tag) { return hit }
            }
            return nil
        }

        /// Direct child value as a number.
        func double(_ tag: String) -> Double? {
            children.first { $0.tag == tag }.flatMap { Double($0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
    }

    static func parse(_ data: Data) throws -> Node {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        guard parser.parse(), let root = builder.root else {
            throw ImportError.unreadable(parser.parserError?.localizedDescription ?? "bad XML")
        }
        return root
    }

    final class Builder: NSObject, XMLParserDelegate {
        var root: Node?
        var stack: [Node] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let node = Node(tag: elementName)
            stack.last?.children.append(node)
            if root == nil { root = node }
            stack.append(node)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            stack.last?.text += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            if let node = stack.popLast() { node.text = node.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
