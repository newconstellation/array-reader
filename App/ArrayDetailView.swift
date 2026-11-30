import SwiftUI
import ArrayReaderCore

struct ArrayDetailView: View {
    let array: LineArray
    let design: SystemDesign
    @State private var checked: Set<String> = []

    var body: some View {
        List {
            if array.elements.count > 1 {
                Section {
                    ArrayDiagram(array: array)
                        .frame(height: 260)
                        .listRowInsets(EdgeInsets())
                }
            }
            Section("Rigging") {
                row("Configuration", array.configuration)
                row("Frame", array.frame)
                row("Front pick point", array.pickPoint)
                row("Rear pick point", array.rearPickPoint)
                row("Fixations", array.fixations.isEmpty ? nil : array.fixations.joined(separator: ", "))
                row("Motors", array.motors.map(String.init))
                row("Site angle", array.siteAngle.map(Enclosure.formatAngle))
                row("Azimuth", array.azimuth.map(Enclosure.formatAngle))
                if array.elements.count > 1 { row("Top to bottom", Enclosure.formatAngle(array.totalSplay)) }
                row("Bottom elevation", Units.length(array.bottomElevation, unit: design.distanceUnit))
                row("Total weight", array.totalWeight)
                row("Front motor load", array.frontMotorLoad)
                row("Rear motor load", array.rearMotorLoad)
            }
            if !array.warnings.isEmpty {
                Section("Mechanical warnings") {
                    ForEach(array.warnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
            }
            Section(array.hasAngles ? "Boxes, top to bottom: set angle" : "Boxes") {
                let absolute = array.absoluteAngles
                ForEach(Array(array.elements.enumerated()), id: \.element.id) { i, box in
                    Button { toggle(box.label) } label: {
                        HStack {
                            Image(systemName: checked.contains(box.label) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(checked.contains(box.label) ? .green : .secondary)
                            Text(box.label).monospacedDigit().frame(minWidth: 32, alignment: .leading)
                            VStack(alignment: .leading) {
                                Text(box.model)
                                if let p = box.panflex { Text("Panflex \(p)").font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                if array.hasAngles {
                                    Text(box.pinLabel).font(.title3.weight(.semibold)).monospacedDigit()
                                }
                                Text("aim \(Enclosure.formatAngle(absolute[i]))")
                                    .font(array.hasAngles ? .caption : .body)
                                    .foregroundStyle(array.hasAngles ? .secondary : .primary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle(array.name)
    }

    private func toggle(_ id: String) {
        if checked.contains(id) { checked.remove(id) } else { checked.insert(id) }
    }

    @ViewBuilder private func row(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty { LabeledContent(label, value: value) }
    }
}

/// Side view of the hang: each box drawn at its absolute aim angle, front on the left.
struct ArrayDiagram: View {
    let array: LineArray

    var body: some View {
        Canvas { ctx, size in
            let n = max(array.elements.count, 1)
            let boxH = min(size.height * 0.8 / CGFloat(n), 28)
            let boxW = boxH * 3
            var pivot = CGPoint(x: size.width * 0.35, y: 16)
            ctx.fill(Path(CGRect(x: pivot.x - 4, y: pivot.y - 10, width: boxW + 8, height: 6)), with: .color(.secondary))

            for (box, angle) in zip(array.elements, array.absoluteAngles) {
                let rad = angle * .pi / 180     // negative = aimed down
                let t = CGAffineTransform(translationX: pivot.x, y: pivot.y).rotated(by: rad)
                let path = Path(CGRect(x: 0, y: 0, width: boxW, height: boxH)).applying(t)
                ctx.fill(path, with: .color(.accentColor.opacity(0.25)))
                ctx.stroke(path, with: .color(.accentColor), lineWidth: 1)
                let label = ctx.resolve(Text(box.label).font(.caption2))
                ctx.draw(label, at: CGPoint(x: boxW / 2, y: boxH / 2).applying(t))
                // next box hangs from the front-bottom corner
                pivot = CGPoint(x: 0, y: boxH).applying(t)
            }
        }
        .padding(.vertical, 8)
    }
}
