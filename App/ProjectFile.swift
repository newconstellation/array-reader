import SwiftUI
import UniformTypeIdentifiers
import ArrayReaderCore

extension UTType {
    /// A project as Array Reader saves it, with any links, amp channels and angles set on the phone.
    /// Declared in Info.plist, so AirDrop and Messages open it in the app on the other phone.
    static let arrayReaderProject = UTType(exportedAs: "com.newconstellation.arrayreader.project")
}

/// A project to send to another phone through the share sheet (AirDrop, Messages, Mail, Files).
struct ProjectFile: Transferable {
    var design: SystemDesign

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .arrayReaderProject) { file in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(file.fileName).appendingPathExtension("arrayreader")
            try JSONDesignReader.write(file.design).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }

    /// The project name, made safe for a file name.
    var fileName: String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let name = design.name.components(separatedBy: bad).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Array Reader project" : name
    }
}
