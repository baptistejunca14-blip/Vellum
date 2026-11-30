import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            AppearanceSettings()
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
            AssistantSettings()
                .tabItem { Label("Assistant", systemImage: "sparkles") }
            ShortcutSettings()
                .tabItem { Label("Shortcuts", systemImage: "command") }
        }
        .frame(width: 520, height: 400)
    }
}

private struct GeneralSettings: View {
    @AppStorage(Prefs.author) private var author = NSFullUserName()
    @AppStorage(Prefs.defaultDisplay) private var display = DisplayModeOption.continuous.rawValue
    @AppStorage(Prefs.ocrAccurate) private var accurate = true

    var body: some View {
        Form {
            Section {
                TextField("Author name", text: $author)
                Text("Shown on your notes, highlights and signatures so collaborators know who wrote what.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker("Open documents in", selection: $display) {
                    ForEach(DisplayModeOption.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker("Text recognition", selection: $accurate) {
                    Text("Accurate").tag(true)
                    Text("Fast").tag(false)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AppearanceSettings: View {
    @AppStorage(Prefs.appearance) private var appearance: Appearance = .system
    @AppStorage(Prefs.canvas) private var canvas: CanvasStyle = .studio
    @AppStorage(Prefs.showPalette) private var showPalette = true

    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance) {
                ForEach(Appearance.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            LabeledContent("Canvas") {
                HStack(spacing: 14) {
                    ForEach(CanvasStyle.allCases) { style in
                        Button { withAnimation(Motion.spring) { canvas = style } } label: {
                            VStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(style.swatch)
                                    .frame(width: 54, height: 38)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(.white)
                                            .frame(width: 18, height: 24)
                                            .shadow(radius: 1)
                                    }
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(canvas == style ? Color.accentColor : Color.primary.opacity(0.1),
                                                      lineWidth: canvas == style ? 2.5 : 1))
                                    .scaleEffect(canvas == style ? 1.06 : 1)
                                Text(style.title).font(.caption)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Toggle("Show floating tool palette", isOn: $showPalette)
        }
        .formStyle(.grouped)
    }
}

private struct AssistantSettings: View {
    var body: some View {
        Form {
            LabeledContent("Engine", value: AIService.engineName)
            Text(AIService.hasLanguageModel
                 ? "Vellum uses Apple’s on-device foundation model. Your documents never leave this Mac."
                 : "Summaries, answers and key-fact extraction use on-device language analysis. Turn on Apple Intelligence (macOS 26 or later) for richer answers and rewriting.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

private struct ShortcutSettings: View {
    private let rows: [(String, String)] = [
        ("Find", "⌘F"), ("Find next / previous", "⌘G / ⇧⌘G"),
        ("Zoom in / out / actual size", "⌘+ / ⌘− / ⌘0"),
        ("Page layouts", "⌘1 – ⌘4"), ("Next / previous page", "⌥⌘↓ / ⌥⌘↑"),
        ("Tools", "⌃⌘1 – ⌃⌘9"), ("Back to Select", "Esc"),
        ("Rotate left / right", "⌘L / ⌘R"), ("Bookmark page", "⌘D"),
        ("Delete selected annotation", "⌫"), ("Export", "⇧⌘E"),
        ("Create PDF from files", "⌥⌘N"), ("Toggle sidebar / inspector", "⌃⌘S / ⌥⌘I"),
    ]

    var body: some View {
        Form {
            ForEach(rows, id: \.0) { row in
                LabeledContent(row.0) {
                    Text(row.1).font(.body.monospaced()).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}
