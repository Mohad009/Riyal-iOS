import SwiftUI
import UniformTypeIdentifiers

/// A text file handed to the system's save sheet (`fileExporter`): a CSV export or a
/// backup. It is only written, never opened, so reading it back is all or nothing.
struct TextFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText, .plainText]

    var text: String

    init(_ text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
