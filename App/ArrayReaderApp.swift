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
    @State private var design: SystemDesign? = SampleDesign.demo
    @State private var importing = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if let design {
                    List {
                        Section {
                            ForEach(design.arrays) { array in
                                NavigationLink(value: array) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(array.name).font(.headline)
                                        Text(array.compositionSummary)
                                            .font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        } header: {
                            Text(design.source ?? design.name)
                        }
                    }
                    .navigationDestination(for: LineArray.self) { ArrayDetailView(array: $0) }
                } else {
                    ContentUnavailableView("No file open", systemImage: "speaker.wave.3",
                                           description: Text("Import a design report to see its arrays."))
                }
            }
            .navigationTitle(design?.name ?? "Array Reader")
            .toolbar {
                Button("Import", systemImage: "square.and.arrow.down") { importing = true }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: DesignImporter.readableTypes) { result in
                do { design = try DesignImporter.load(from: result.get()) }
                catch { self.error = error.localizedDescription }
            }
            .alert("Couldn't open file", isPresented: .constant(error != nil)) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }
    }
}
