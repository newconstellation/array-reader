import SwiftUI
import ArrayReaderCore

struct ArrayDetailView: View {
    let array: LineArray
    let design: SystemDesign
    @State private var checked: Set<String> = []

    var body: some View {
        List {
            if (array.elements.count > 1 || array.frame != nil) && array.elements.allSatisfy({ $0.site != nil }) {
                Section {
                    ArrayDiagram(array: array)
                        .frame(height: 340)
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
            Section(array.elements.contains { $0.splay != nil } ? "Boxes, top to bottom: set angle" : "Boxes") {
                ForEach(array.elements) { box in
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
                                    Text(box.pinLabel)
                                        .font(box.pin == nil ? .title3.weight(.semibold) : .subheadline.weight(.semibold))
                                        .monospacedDigit()
                                }
                                if let link = box.link {
                                    Text(link).font(.caption.weight(.medium))
                                        .foregroundStyle(link == "tension" ? .orange : .secondary)
                                }
                                if let site = box.site {
                                    Text("aim \(Enclosure.formatAngle(site))")
                                        .font(array.hasAngles ? .caption : .body)
                                        .foregroundStyle(array.hasAngles ? .secondary : .primary)
                                }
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

/// Side view of the hang in the style of a mechanics view: frame on top, pick line
/// above the centre of gravity, each box at its aim, rear links marked with the
/// angle set on them, and the load arrow. Front of the boxes faces right.
struct ArrayDiagram: View {
    let array: LineArray

    var body: some View {
        let geo = HangGeometry(array: array)
        Canvas { ctx, size in
            // Fit unit-space geometry into the canvas, leaving room for labels.
            let pts = geo.allPoints
            guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(),
                  let minY = pts.map(\.y).min(), let maxY = pts.map(\.y).max() else { return }
            let pad = EdgeInsets(top: 28, leading: 48, bottom: 30, trailing: 16)
            let scale = min((size.width - pad.leading - pad.trailing) / max(maxX - minX, 0.01),
                            (size.height - pad.top - pad.bottom) / max(maxY - minY, 0.01))
            let drawW = (maxX - minX) * scale
            let offset = CGPoint(x: pad.leading + (size.width - pad.leading - pad.trailing - drawW) / 2 - minX * scale,
                                 y: pad.top - minY * scale)
            func p(_ u: CGPoint) -> CGPoint { CGPoint(x: offset.x + u.x * scale, y: offset.y + u.y * scale) }
            func poly(_ c: [CGPoint]) -> Path {
                var path = Path(); path.addLines(c.map(p)); path.closeSubpath(); return path
            }

            let flown = array.deployment == .flown

            // Pick line from the top edge down to the pick point.
            if flown {
                let pick = p(geo.pickPoint)
                var line = Path(); line.move(to: CGPoint(x: pick.x, y: 0)); line.addLine(to: pick)
                ctx.stroke(line, with: .color(.primary), lineWidth: 1.5)
                ctx.fill(Path(ellipseIn: CGRect(x: pick.x - 4, y: pick.y - 4, width: 8, height: 8)), with: .color(.primary))
                if let hole = array.pickPoint, hole.count <= 8 {
                    ctx.draw(ctx.resolve(Text("pick \(hole)").font(.caption2.weight(.semibold))),
                             at: CGPoint(x: pick.x + 6, y: 10), anchor: .leading)
                }
            }

            if let frame = geo.frame {
                let path = poly(frame)
                ctx.fill(path, with: .color(.secondary.opacity(0.35)))
                ctx.stroke(path, with: .color(.secondary), lineWidth: 1)
            }

            for box in geo.boxes {
                let path = poly(box.corners)
                ctx.fill(path, with: .color(.accentColor.opacity(0.12)))
                ctx.stroke(path, with: .color(.accentColor), lineWidth: 1)
                ctx.draw(ctx.resolve(Text(box.label).font(.caption2).foregroundStyle(.secondary)), at: p(box.center))

                // Rear link + the angle set on it.
                if let text = box.angleText {
                    let link = p(box.rearLink)
                    ctx.fill(Path(ellipseIn: CGRect(x: link.x - 3.5, y: link.y - 3.5, width: 7, height: 7)), with: .color(.orange))
                    let rearEdge = p(box.corners[1])
                    ctx.draw(ctx.resolve(Text(text).font(.caption.weight(.bold)).foregroundStyle(.orange)),
                             at: CGPoint(x: min(rearEdge.x, link.x) - 6, y: link.y), anchor: .trailing)
                }
            }

            // Load arrow from the centre of gravity.
            if flown {
                let cog = p(geo.centreOfGravity)
                let tip = CGPoint(x: cog.x, y: min(cog.y + 60, size.height - 4))
                var shaft = Path(); shaft.move(to: cog); shaft.addLine(to: CGPoint(x: tip.x, y: tip.y - 10))
                ctx.stroke(shaft, with: .color(.green), lineWidth: 2)
                var head = Path()
                head.move(to: tip); head.addLine(to: CGPoint(x: tip.x - 7, y: tip.y - 12)); head.addLine(to: CGPoint(x: tip.x + 7, y: tip.y - 12)); head.closeSubpath()
                ctx.fill(head, with: .color(.green))
                ctx.fill(Path(ellipseIn: CGRect(x: cog.x - 3, y: cog.y - 3, width: 6, height: 6)), with: .color(.green))
            }
        }
        .padding(.vertical, 8)
        .accessibilityLabel("Side view of \(array.name), \(array.elements.count) boxes")
    }
}
