import SwiftUI

/// The floating glass palette of annotation tools at the bottom of the page canvas.
struct ToolPalette: View {
    @Bindable var editor: EditorState
    @Namespace private var selection

    var body: some View {
        ViewThatFits(in: .horizontal) {
            full
            compact
        }
    }

    // Every tool visible.
    private var full: some View {
        HStack(spacing: 2) {
            ForEach(Array(ToolGroup.allCases.enumerated()), id: \.element) { index, group in
                if index > 0 { divider }
                ForEach(group.tools) { tool in
                    ToolButton(tool: tool, isOn: editor.tool == tool, namespace: selection) { editor.choose(tool) }
                }
            }
            divider
            InkWell(editor: editor)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .glassCapsule()
        .shadow(color: .black.opacity(0.14), radius: 20, y: 8)
    }

    // One button per group, for narrow windows.
    private var compact: some View {
        HStack(spacing: 2) {
            ForEach(ToolGroup.allCases) { group in
                let active = group.tools.first { $0 == editor.tool }
                Menu {
                    ForEach(group.tools) { tool in
                        Button(tool.title, systemImage: tool.symbol) { editor.choose(tool) }
                    }
                } label: {
                    Image(systemName: (active ?? group.tools[0]).symbol)
                        .frame(width: 30, height: 28)
                        .foregroundStyle(active != nil ? Color.white : Color.primary)
                        .background {
                            if active != nil {
                                Capsule().fill(Color.accentColor.gradient)
                                    .matchedGeometryEffect(id: "selected", in: selection)
                            }
                        }
                } primaryAction: {
                    editor.choose(active ?? group.tools[0])
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(group.title)
            }
            divider
            InkWell(editor: editor)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .glassCapsule()
        .shadow(color: .black.opacity(0.14), radius: 20, y: 8)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 1, height: 20)
            .padding(.horizontal, 4)
    }
}

private struct ToolButton: View {
    let tool: Tool
    let isOn: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: tool.symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 28)
                .foregroundStyle(isOn ? Color.white : Color.primary.opacity(hovering ? 1 : 0.75))
                .background {
                    if isOn {
                        Capsule()
                            .fill(Color.accentColor.gradient)
                            .matchedGeometryEffect(id: "selected", in: namespace)
                            .shadow(color: Color.accentColor.opacity(0.4), radius: 6, y: 2)
                    } else if hovering {
                        Capsule().fill(Color.primary.opacity(0.07))
                    }
                }
                .symbolEffect(.bounce, value: isOn)
                .scaleEffect(hovering && !isOn ? 1.08 : 1)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(tool.title)
        .accessibilityLabel(tool.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .onHover { h in withAnimation(Motion.quick) { hovering = h } }
    }
}

/// Shows the current ink and opens the colour palette.
private struct InkWell: View {
    @Bindable var editor: EditorState
    @State private var showing = false

    var body: some View {
        Button { showing.toggle() } label: {
            Circle()
                .fill(editor.ink.color.gradient)
                .frame(width: 18, height: 18)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1.5))
                .shadow(color: editor.ink.color.opacity(0.5), radius: 4)
                .frame(width: 30, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Ink colour")
        .popover(isPresented: $showing, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Ink").font(.headline)
                ColorSwatches(selected: editor.ink) { editor.ink = $0 }
                HStack {
                    Text("Stroke")
                    Slider(value: $editor.lineWidth, in: 0.5...12)
                    Text(String(format: "%.1f", Double(editor.lineWidth)))
                        .monospacedDigit()
                        .frame(width: 30)
                }
            }
            .padding(16)
            .frame(width: 280)
        }
    }
}
