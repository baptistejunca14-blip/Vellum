import SwiftUI
import AppKit

@main
struct VellumApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(Prefs.appearance) private var appearance: Appearance = .system

    var body: some Scene {
        // The welcome window is listed first so it greets you at launch.
        Window("Welcome to Vellum", id: SceneID.welcome) {
            WelcomeView()
                .preferredColorScheme(appearance.colorScheme)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        // Document windows: open, save, autosave, Versions and Recents come from the system.
        DocumentGroup(newDocument: { PDFFileDocument() }) { file in
            EditorView(document: file.document, fileURL: file.fileURL)
                .preferredColorScheme(appearance.colorScheme)
        }
        .windowToolbarStyle(.unified)
        .commands { VellumCommands() }

        Settings {
            SettingsView()
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Show the welcome window instead of an empty untitled document at launch.
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            Prefs.author: NSFullUserName(),
            Prefs.showPalette: true,
            Prefs.defaultDisplay: DisplayModeOption.continuous.rawValue,
        ])
    }
}

enum Prefs {
    static let appearance = "appearance"
    static let canvas = "canvasStyle"
    static let author = "authorName"
    static let defaultDisplay = "defaultDisplayMode"
    static let showPalette = "showToolPalette"
    static let ocrAccurate = "ocrAccurate"
}

enum SceneID {
    static let welcome = "welcome"
}

// MARK: - Focused editor, so menu commands act on the frontmost document

struct FocusedEditorKey: FocusedValueKey {
    typealias Value = EditorState
}

extension FocusedValues {
    var editor: EditorState? {
        get { self[FocusedEditorKey.self] }
        set { self[FocusedEditorKey.self] = newValue }
    }
}
