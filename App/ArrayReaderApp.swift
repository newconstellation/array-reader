import SwiftUI
import ArrayReaderCore

@main
struct ArrayReaderApp: App {
    var body: some Scene {
        WindowGroup {
            DesignListView()
        }
    }
}

struct DesignListView: View {
    @State private var design: SystemDesign = SampleDesign.demo
    @State private var importing = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if let source = design.source {
                    Section {
                        LabeledContent("File", value: source)
                        if let vendor = design.vendor { LabeledContent("Read from", value: vendor) }
                        if let comments = design.comments { LabeledContent("Comments", value: comments) }
                    }
                }
                ForEach(design.groups) { group in
                    Section(group.name.isEmpty ? "Arrays" : group.name) {
                        ForEach(group.arrays) { array in
                            NavigationLink(value: array) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(array.name).font(.headline)
                                    Text(subtitle(array))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationDestination(for: LineArray.self) { ArrayDetailView(array: $0, design: design) }
            .navigationTitle(design.name)
            .toolbar {
                Button("Import", systemImage: "square.and.arrow.down") { importing = true }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: DesignImporter.readableTypes) { result in
                do { design = try DesignImporter.load(from: result.get()) }
                catch { self.error = error.localizedDescription }
            }
            .alert("Couldn't open file", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }
    }

    private func subtitle(_ a: LineArray) -> String {
        var parts = [a.compositionSummary]
        if let site = a.siteAngle { parts.append("site \(Enclosure.formatAngle(site))") }
        if !a.warnings.isEmpty { parts.append("⚠︎") }
        return parts.joined(separator: " · ")
    }
}
