import SwiftUI
import ArrayReaderCore

@main
struct ArrayReaderApp: App {
    @StateObject private var store = ProjectStore()

    var body: some Scene {
        WindowGroup {
            ProjectsView()
                .environmentObject(store)
        }
    }
}

/// Home screen: every imported project, newest first. Import, settings, and swipe to delete.
struct ProjectsView: View {
    @EnvironmentObject private var store: ProjectStore
    @State private var path = NavigationPath()   // projects, then arrays
    @State private var importing = false
    @State private var showingSettings = false
    @State private var error: String?
    @State private var showingDemo = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.entries.isEmpty {
                    ContentUnavailableView {
                        Label("No projects yet", systemImage: "speaker.wave.2")
                    } description: {
                        Text("Import an ArrayCalc project (.dbpr, .dbev), a MAPP 3D project (.mapp), a report PDF from Soundvision, MAPP 3D, Clair Bros Canvas or Martin Audio DISPLAY, or a project shared from another phone.")
                    } actions: {
                        Button("Import a file") { importing = true }.buttonStyle(.borderedProminent)
                        Button("Look at the demo") { showingDemo = true }
                    }
                } else {
                    List {
                        ForEach(store.entries) { entry in
                            NavigationLink(value: entry) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name).font(.headline)
                                    Text(subtitle(entry)).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { store.delete(at: $0) }
                    }
                }
            }
            .navigationTitle("Projects")
            .navigationDestination(for: ProjectStore.Entry.self) { entry in
                if let design = store.design(for: entry) {
                    DesignView(design: design, entry: entry)
                } else {
                    ContentUnavailableView("Couldn't open this project", systemImage: "exclamationmark.triangle",
                                           description: Text("Delete it and import the file again."))
                }
            }
            .navigationDestination(isPresented: $showingDemo) { DesignView(design: SampleDesign.demo, entry: nil) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Import", systemImage: "square.and.arrow.down") { importing = true }
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .fileImporter(isPresented: $importing, allowedContentTypes: DesignImporter.readableTypes) { result in
                do { open(try DesignImporter.load(from: result.get())) }
                catch { self.error = error.localizedDescription }
            }
            .onOpenURL { url in
                do { open(try DesignImporter.load(from: url)) }
                catch { self.error = error.localizedDescription }
            }
            .alert("Couldn't open file", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }
    }

    private func open(_ design: SystemDesign) {
        let entry = store.add(design)
        path = NavigationPath()
        path.append(entry)
    }

    private func subtitle(_ e: ProjectStore.Entry) -> String {
        var parts: [String] = []
        if let vendor = e.vendor { parts.append(vendor) }
        parts.append("\(e.arrayCount) \(e.arrayCount == 1 ? "array" : "arrays")")
        parts.append(e.importedAt.formatted(date: .abbreviated, time: .omitted))
        return parts.joined(separator: " · ")
    }
}

/// One project: its arrays, grouped as the design file groups them.
/// Links and amp channels set by hand are saved back to the project (not for the demo).
struct DesignView: View {
    @EnvironmentObject private var store: ProjectStore
    @State private var design: SystemDesign
    let entry: ProjectStore.Entry?

    init(design: SystemDesign, entry: ProjectStore.Entry?) {
        _design = State(initialValue: design)
        self.entry = entry
    }

    var body: some View {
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
        .navigationDestination(for: LineArray.self) { array in
            ArrayDetailView(arrayID: array.id, design: $design) { changed in
                if let entry { store.update(changed, for: entry) }
            }
        }
        .navigationTitle(design.name)
        .toolbar {
            ShareLink(item: ProjectFile(design: design),
                      preview: SharePreview(design.name, image: Image(systemName: "speaker.wave.2"))) {
                Label("Share project", systemImage: "square.and.arrow.up")
            }
        }
    }

    private func subtitle(_ a: LineArray) -> String {
        var parts = [a.compositionSummary]
        if let site = a.siteAngle { parts.append("site \(Enclosure.formatAngle(site))") }
        if let mode = a.linkMode { parts.append(mode) }
        if !a.warnings.isEmpty { parts.append("⚠︎") }
        return parts.joined(separator: " · ")
    }
}

/// App-wide settings, opened from the project list.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("unitSystem") private var units: UnitSystem = .preferred

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Units", selection: $units) {
                        Text("Metric").tag(UnitSystem.metric)
                        Text("Imperial").tag(UnitSystem.imperial)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Units")
                } footer: {
                    Text("Heights and weights are converted from the units in the design file. Angles never change.")
                }
                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
