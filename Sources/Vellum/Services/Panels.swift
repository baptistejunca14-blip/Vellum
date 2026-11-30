import AppKit
import UniformTypeIdentifiers

/// Thin wrappers around the standard open and save panels.
@MainActor
enum Panels {
    static func open(types: [UTType], multiple: Bool, message: String? = nil) -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = multiple
        panel.canChooseDirectories = false
        if let message { panel.message = message }
        return panel.runModal() == .OK ? panel.urls : []
    }

    static func save(name: String, types: [UTType]) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = types
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseFolder(prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = prompt
        return panel.runModal() == .OK ? panel.url : nil
    }
}

extension UTType {
    static let docx = UTType(filenameExtension: "docx") ?? .data
}
