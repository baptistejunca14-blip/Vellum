import SwiftUI
import AppKit

struct WelcomeView: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var appeared = false
    @State private var recents: [URL] = []
    @State private var dropTargeted = false

    var body: some View {
        ZStack {
            AuroraBackground()
            HStack(spacing: 0) {
                hero
                    .frame(width: 410)
                recentsPanel
                    .frame(width: 350)
                    .background(.ultraThinMaterial)
            }
        }
        .frame(width: 760, height: 500)
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .padding(10)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            open(urls.filter { $0.pathExtension.lowercased() == "pdf" })
            return true
        } isTargeted: { targeted in
            withAnimation(Motion.quick) { dropTargeted = targeted }
        }
        .onAppear {
            recents = NSDocumentController.shared.recentDocumentURLs
            withAnimation(.spring(response: 0.9, dampingFraction: 0.86).delay(0.08)) { appeared = true }
        }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: 26) {
            Spacer(minLength: 0)
            PaperFan(open: appeared)
                .frame(width: 92, height: 92)

            VStack(alignment: .leading, spacing: 6) {
                Text("Vellum")
                    .font(Typography.display(54))
                    .tracking(-0.5)
                Text("A quiet studio for your documents.")
                    .font(.system(.title3, design: .serif).italic())
                    .foregroundStyle(.secondary)
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 14)

            VStack(alignment: .leading, spacing: 6) {
                WelcomeAction(symbol: "doc.badge.plus", title: "New Document", detail: "Start from a blank page", shortcut: "⌘N") {
                    NSDocumentController.shared.newDocument(nil)
                    dismissWindow(id: SceneID.welcome)
                }
                WelcomeAction(symbol: "folder", title: "Open…", detail: "Browse for a PDF", shortcut: "⌘O") {
                    NSDocumentController.shared.openDocument(nil)
                }
                WelcomeAction(symbol: "wand.and.stars", title: "Create from Files…", detail: "Images, Word, RTF, HTML or text", shortcut: "⌥⌘N") {
                    ConversionService.createPDFFromFiles()
                }
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 22)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 44)
    }

    // MARK: Recents

    private var recentsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("RECENT")
                .font(Typography.eyebrow)
                .tracking(1.2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
                .padding(.top, 52)

            if recents.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.tertiary)
                        .symbolEffect(.pulse, options: .repeating, isActive: dropTargeted)
                    Text("Drop a PDF here to open it")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(recents.enumerated()), id: \.element) { index, url in
                            RecentRow(url: url) { open([url]) }
                                .opacity(appeared ? 1 : 0)
                                .offset(x: appeared ? 0 : 16)
                                .animation(Motion.spring.delay(0.15 + Double(index) * 0.04), value: appeared)
                        }
                    }
                    .padding(.horizontal, 10)
                }
            }
        }
    }

    private func open(_ urls: [URL]) {
        for url in urls {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
        }
        if !urls.isEmpty { dismissWindow(id: SceneID.welcome) }
    }
}

/// Three sheets of paper that fan out when the window appears.
private struct PaperFan: View {
    let open: Bool

    var body: some View {
        ZStack {
            sheet(colors: [Color(red: 0.62, green: 0.55, blue: 0.95), Color(red: 0.45, green: 0.66, blue: 0.98)])
                .rotationEffect(.degrees(open ? -16 : 0), anchor: .bottom)
                .offset(x: open ? -12 : 0)
            sheet(colors: [Color(red: 0.98, green: 0.62, blue: 0.55), Color(red: 0.96, green: 0.45, blue: 0.62)])
                .rotationEffect(.degrees(open ? 14 : 0), anchor: .bottom)
                .offset(x: open ? 12 : 0)
            sheet(colors: [Color(white: 1), Color(white: 0.93)])
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(0..<5, id: \.self) { i in
                            Capsule().fill(Color.black.opacity(0.12))
                                .frame(width: i == 0 ? 26 : (i == 4 ? 22 : 38), height: i == 0 ? 5 : 3)
                        }
                    }
                    .padding(11)
                }
        }
        .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
    }

    private func sheet(colors: [Color]) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 60, height: 78)
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.5), lineWidth: 0.5))
    }
}

private struct WelcomeAction: View {
    let symbol: String
    let title: String
    let detail: String
    let shortcut: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 34, height: 34)
                    .background(Color.accentColor.opacity(hovering ? 0.2 : 0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .symbolEffect(.bounce, value: hovering)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(shortcut)
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
                    .opacity(hovering ? 1 : 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(hovering ? Color.primary.opacity(0.05) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.quick) { hovering = h } }
    }
}

private struct RecentRow: View {
    let url: URL
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(url.deletingPathExtension().lastPathComponent)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            .padding(8)
            .background(hovering ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.quick) { hovering = h } }
    }
}
