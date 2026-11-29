import SwiftUI
import ArrayReaderCore

struct ArrayDetailView: View {
    let array: LineArray
    @State private var checked: Set<Int> = []

    var body: some View {
        List {
            Section {
                ArrayDiagram(array: array)
                    .frame(height: 260)
                    .listRowInsets(EdgeInsets())
            }
            Section("Rigging") {
                row("Frame", array.frame)
                row("Pick point", array.pickPoint)
                row("Site angle", array.siteAngle.map(Enclosure.formatAngle))
                row("Total splay", Enclosure.formatAngle(array.totalSplay))
                row("Trim", array.trimHeight.map { String(format: "%.2f m", $0) })
                row("Weight", array.totalWeight.map { String(format: "%.0f kg", $0) })
            }
            Section("Boxes, top to bottom") {
                let absolute = array.absoluteAngles
                ForEach(Array(array.elements.enumerated()), id: \.element.id) { i, box in
                    Button { toggle(box.index) } label: {
                        HStack {
                            Image(systemName: checked.contains(box.index) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(checked.contains(box.index) ? .green : .secondary)
                            Text("\(box.index)").monospacedDigit().frame(width: 28, alignment: .leading)
                            Text(box.model)
                            Spacer()
                            VStack(alignment: .trailing) {
                                Text(box.pinLabel).font(.title3.weight(.semibold)).monospacedDigit()
                                Text("aim \(Enclosure.formatAngle(absolute[i]))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle(array.name)
    }

    private func toggle(_ i: Int) {
        if checked.contains(i) { checked.remove(i) } else { checked.insert(i) }
    }

    @ViewBuilder private func row(_ label: String, _ value: String?) -> some View {
        if let value { LabeledContent(label, value: value) }
    }
}

/// Side view of the hang: each box drawn at its absolute aim angle.
struct ArrayDiagram: View {
    let array: LineArray

    var body: some View {
        Canvas { ctx, size in
            let n = max(array.elements.count, 1)
            let boxH = min(size.height * 0.85 / CGFloat(n), 28)
            let boxW = boxH * 3
            var pivot = CGPoint(x: size.width * 0.4, y: 16)
            ctx.fill(Path(CGRect(x: pivot.x - 4, y: pivot.y - 10, width: boxW + 8, height: 6)), with: .color(.secondary))

            for (box, angle) in zip(array.elements, array.absoluteAngles) {
                let rad = angle * .pi / 180     // negative = aimed down (front is x = 0, on the left)
                let t = CGAffineTransform(translationX: pivot.x, y: pivot.y).rotated(by: rad)
                let rect = CGRect(x: 0, y: 0, width: boxW, height: boxH)
                let path = Path(rect).applying(t)
                ctx.fill(path, with: .color(.accentColor.opacity(0.25)))
                ctx.stroke(path, with: .color(.accentColor), lineWidth: 1)
                let label = ctx.resolve(Text("\(box.index)").font(.caption2))
                ctx.draw(label, at: CGPoint(x: boxW / 2, y: boxH / 2).applying(t))
                // next box hangs from the front-bottom corner
                pivot = CGPoint(x: 0, y: boxH).applying(t)
            }
        }
        .padding(.vertical, 8)
    }
}
