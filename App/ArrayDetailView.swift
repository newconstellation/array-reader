import SwiftUI
import ArrayReaderCore

struct ArrayDetailView: View {
    let array: LineArray
    let design: SystemDesign
    @AppStorage("unitSystem") private var units: UnitSystem = .preferred
    @State private var checked: Set<String> = []

    var body: some View {
        let runs = array.linkRuns
        List {
            if (array.elements.count > 1 || array.frame != nil) && array.elements.allSatisfy({ $0.site != nil }) {
                Section {
                    ArrayDiagram(array: array)
                        .frame(height: ArrayDiagram.height(for: array))
                        .listRowInsets(EdgeInsets())
                }
            }
            Section("Rigging") {
                row("Configuration", array.configuration)
                row("Link mode", array.linkMode.map { "\($0.capitalized) mode" })
                row("Frame", array.frame)
                if let position = HangGeometry.barPosition(frame: array.frame) {
                    row("Pickup bar", position == .forward ? "forward (overhangs the rear)" : "rearward (maximum up-tilt)")
                }
                row("Front pick point", Units.coordinates(array.pickPoint, unit: design.distanceUnit, in: units))
                row("Rear pick point", Units.coordinates(array.rearPickPoint, unit: design.distanceUnit, in: units))
                row("Fixations", array.fixations.isEmpty ? nil : array.fixations.joined(separator: ", "))
                row("Motors", array.motors.map(String.init))
                row("Site angle", array.siteAngle.map(Enclosure.formatAngle))
                row("Azimuth", array.azimuth.map(Enclosure.formatAngle))
                if array.elements.count > 1 { row("Top to bottom", Enclosure.formatAngle(array.totalSplay)) }
                row("Bottom elevation", Units.length(array.bottomElevation, unit: design.distanceUnit, in: units))
                row("Total weight", Units.weight(array.totalWeight, in: units))
                row("Front motor load", Units.weight(array.frontMotorLoad, in: units))
                row("Rear motor load", Units.weight(array.rearMotorLoad, in: units))
            }
            if !array.warnings.isEmpty {
                Section("Mechanical warnings") {
                    ForEach(array.warnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
            }
            Section {
                ForEach(Array(array.elements.enumerated()), id: \.element.id) { index, box in
                    Button { toggle(box.label) } label: {
                        HStack(alignment: .center) {
                            Image(systemName: checked.contains(box.label) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(checked.contains(box.label) ? .green : .secondary)
                            Text(box.label).monospacedDigit().frame(minWidth: 32, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(box.model)
                                if let p = box.panflex { Text("Panflex \(p)").font(.caption).foregroundStyle(.secondary) }
                                if let amp = box.amp {
                                    Label(amp, systemImage: "bolt.horizontal")
                                        .font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
                                }
                                if let run = runs.firstIndex(where: { $0.contains(index) }) {
                                    Text(jumperText(index: index, run: runs[run], number: run + 1))
                                        .font(.caption.weight(.semibold)).foregroundStyle(.purple)
                                }
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                if array.hasAngles {
                                    Text(box.pinLabel)
                                        .font(box.pin == nil ? .title3.weight(.semibold) : .subheadline.weight(.semibold))
                                        .monospacedDigit()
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
            } header: {
                Text(array.elements.contains { $0.splay != nil } ? "Boxes, top to bottom: set angle" : "Boxes")
            } footer: {
                if !array.hasAmpData {
                    Text("This file doesn't list amp channels or box links.")
                }
            }
        }
        .navigationTitle(array.name)
    }

    /// "Link 2: jumper to #4" for the top box of a run, "Link 2: from #3" for the others.
    private func jumperText(index: Int, run: ClosedRange<Int>, number: Int) -> String {
        let labels = array.elements.map(\.label)
        if index == run.lowerBound {
            return "Link \(number): jumper to \(labels[index + 1])"
        }
        return "Link \(number): from \(labels[index - 1])" + (index < run.upperBound ? ", jumper to \(labels[index + 1])" : "")
    }

    private func toggle(_ id: String) {
        if checked.contains(id) { checked.remove(id) } else { checked.insert(id) }
    }

    @ViewBuilder private func row(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty { LabeledContent(label, value: value) }
    }
}

/// Side view of the hang in the style of a mechanics view: frame and pickup bar on top,
/// pick line(s), each box at its aim, rear links marked with the angle set on them,
/// jumpered boxes bracketed in front, and the load arrow. Front of the boxes faces right.
struct ArrayDiagram: View {
    let array: LineArray

    /// Taller for long arrays so each box keeps room for its label.
    static func height(for array: LineArray) -> CGFloat {
        min(max(340, CGFloat(array.elements.count) * 34 + 90), 900)
    }

    var body: some View {
        let geo = HangGeometry(array: array)
        Canvas { ctx, size in
            // Fit unit-space geometry into the canvas, leaving room for labels.
            let pts = geo.allPoints
            guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(),
                  let minY = pts.map(\.y).min(), let maxY = pts.map(\.y).max() else { return }
            let pad = EdgeInsets(top: 30, leading: 48, bottom: 30, trailing: 28)
            let scale = min((size.width - pad.leading - pad.trailing) / max(maxX - minX, 0.01),
                            (size.height - pad.top - pad.bottom) / max(maxY - minY, 0.01))
            let drawW = (maxX - minX) * scale
            let offset = CGPoint(x: pad.leading + (size.width - pad.leading - pad.trailing - drawW) / 2 - minX * scale,
                                 y: pad.top - minY * scale)
            func p(_ u: CGPoint) -> CGPoint { CGPoint(x: offset.x + u.x * scale, y: offset.y + u.y * scale) }
            func poly(_ c: [CGPoint]) -> Path {
                var path = Path(); path.addLines(c.map(p)); path.closeSubpath(); return path
            }
            // Text scales with the drawing, within readable limits; box numbers hide when boxes get tiny.
            let boxPixels = HangGeometry.boxHeight * scale
            let labelSize = min(max(boxPixels * 0.42, 9), 12)
            let showBoxLabels = boxPixels >= 16

            let flown = array.deployment == .flown

            // Pick line(s) from the top edge down to the pick point(s).
            func pickLine(_ u: CGPoint, label: String?) {
                let pick = p(u)
                var line = Path(); line.move(to: CGPoint(x: pick.x, y: 0)); line.addLine(to: pick)
                ctx.stroke(line, with: .color(.primary), lineWidth: 1.5)
                ctx.fill(Path(ellipseIn: CGRect(x: pick.x - 4, y: pick.y - 4, width: 8, height: 8)), with: .color(.primary))
                if let label {
                    ctx.draw(ctx.resolve(Text(label).font(.caption2.weight(.semibold))),
                             at: CGPoint(x: pick.x + 6, y: 10), anchor: .leading)
                }
            }
            if flown {
                if let front = geo.frontPick, let rear = geo.rearPick {
                    pickLine(front, label: "front")
                    pickLine(rear, label: "rear")
                } else {
                    let hole = array.pickPoint.flatMap { $0.count <= 8 ? "pick \($0)" : nil }
                    pickLine(geo.pickPoint, label: hole)
                }
            }

            if let frame = geo.frame {
                let path = poly(frame)
                ctx.fill(path, with: .color(.secondary.opacity(0.35)))
                ctx.stroke(path, with: .color(.secondary), lineWidth: 1)
            }
            if let bar = geo.bar {
                let path = poly(bar)
                ctx.fill(path, with: .color(.primary.opacity(0.7)))
                // Hole marks along the bar.
                let a = bar[3], b = bar[2]
                for i in 1..<12 {
                    let t = CGFloat(i) / 12
                    let q = p(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t - 0.03))   // middle of the bar
                    ctx.fill(Path(ellipseIn: CGRect(x: q.x - 1.2, y: q.y - 1.2, width: 2.4, height: 2.4)), with: .color(Color(uiColor: .systemBackground)))
                }
            }

            for box in geo.boxes {
                let path = poly(box.corners)
                ctx.fill(path, with: .color(.accentColor.opacity(0.12)))
                ctx.stroke(path, with: .color(.accentColor), lineWidth: 1)
                if showBoxLabels {
                    ctx.draw(ctx.resolve(Text(box.label).font(.system(size: labelSize - 1)).foregroundStyle(.secondary)), at: p(box.center))
                }

                // Rear link + the angle set on it.
                if let text = box.angleText {
                    let link = p(box.rearLink)
                    let r = min(3.5, max(2, boxPixels * 0.1))
                    ctx.fill(Path(ellipseIn: CGRect(x: link.x - r, y: link.y - r, width: r * 2, height: r * 2)), with: .color(.orange))
                    let rearEdge = p(box.corners[1])
                    ctx.draw(ctx.resolve(Text(text).font(.system(size: labelSize, weight: .bold)).foregroundStyle(.orange)),
                             at: CGPoint(x: min(rearEdge.x, link.x) - 5, y: link.y), anchor: .trailing)
                }
            }

            // Jumpered boxes: a bracket in front, numbered like the box list.
            for link in geo.links {
                let top = p(link.top), bottom = p(link.bottom)
                var bracket = Path()
                bracket.move(to: CGPoint(x: top.x - 5, y: top.y)); bracket.addLine(to: top)
                bracket.addLine(to: bottom); bracket.addLine(to: CGPoint(x: bottom.x - 5, y: bottom.y))
                ctx.stroke(bracket, with: .color(.purple), lineWidth: 1.5)
                ctx.draw(ctx.resolve(Text("\(link.number)").font(.system(size: labelSize - 1, weight: .bold)).foregroundStyle(.purple)),
                         at: CGPoint(x: top.x + 4, y: (top.y + bottom.y) / 2), anchor: .leading)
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
