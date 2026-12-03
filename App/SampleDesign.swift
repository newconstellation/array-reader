import ArrayReaderCore

/// Made-up demo data so the app has something to show before a file is imported.
enum SampleDesign {
    static let demo: SystemDesign = {
        func hang(_ id: Int, _ name: String, _ model: String, site: Double, splays: [Double?]) -> LineArray {
            var aim = site
            let boxes = splays.enumerated().map { i, s -> Enclosure in
                if i > 0 { aim -= s ?? 0 }
                return Enclosure(label: "#\(i + 1)", model: model, splay: s, site: aim,
                                 amp: "Amp \(id + 1) ch \(["A", "B", "C", "D"][(i / 2) % 4])")   // boxes in pairs
            }
            return LineArray(id: id, name: name, group: "Demo", configuration: "vertical, flown array",
                             frame: "Frame A with pickup bar", pickPoint: "6", motors: 1, siteAngle: site,
                             linkMode: "tension", elements: boxes)
        }
        return SystemDesign(name: "Demo (not a real design)", arrays: [
            hang(0, "Main L", "Box 12", site: -2, splays: [0, 0.5, 1, 2, 3, 5, 7.5, 10]),
            hang(1, "Delay L", "Box 8", site: -10, splays: [nil, 2, 5, 10]),
        ])
    }()
}
