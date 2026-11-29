import ArrayReaderCore

/// Made-up demo data so the app has something to show before a file is imported.
enum SampleDesign {
    static let demo = SystemDesign(name: "Demo show", source: "Demo (not a real design)", arrays: [
        LineArray(name: "Main L", frame: "Frame A", pickPoint: "Hole 7", siteAngle: -1,
                  trimHeight: 9.5, totalWeight: 812,
                  elements: [0, 0.25, 0.5, 1, 1, 2, 3, 4, 5, 7, 10, 10].enumerated().map {
                      Enclosure(index: $0.offset + 1, model: "Box 12", splay: $0.element)
                  }),
        LineArray(name: "Out L", frame: "Frame B", pickPoint: "Hole 4", siteAngle: -3,
                  elements: [0, 1, 2, 3, 5, 7, 10, 10].enumerated().map {
                      Enclosure(index: $0.offset + 1, model: "Box 10", splay: $0.element)
                  }),
    ])
}
