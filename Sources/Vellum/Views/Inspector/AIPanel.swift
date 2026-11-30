import SwiftUI

struct AIPanel: View {
    let editor: EditorState
    @State private var scope: AIScope = .document
    @State private var question = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .foregroundStyle(LinearGradient(colors: [.purple, .pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(AIService.engineName).font(.caption.weight(.semibold))
                Spacer()
                Text("Private · on-device").font(.caption2).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if editor.chat.isEmpty { intro }
                        ForEach(editor.chat) { message in
                            ChatBubble(message: message)
                                .id(message.id)
                                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                        }
                        if editor.aiBusy {
                            ThinkingRow().id("thinking").transition(.opacity)
                        }
                    }
                    .padding(14)
                }
                .onChange(of: editor.chat.count) { _, _ in
                    guard let last = editor.chat.last?.id else { return }
                    withAnimation(Motion.spring) { proxy.scrollTo(last, anchor: .bottom) }
                }
            }

            Divider()

            VStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Chip(title: "Summarise", symbol: "text.quote") { send(.summarize, "Summarise this") }
                        Chip(title: "Key facts", symbol: "list.bullet.rectangle") { send(.extract, "Pull out the key facts") }
                        Menu {
                            ForEach(RewriteTone.allCases) { tone in
                                Button(tone.title) { send(.rewrite(tone), "Rewrite in a \(tone.title.lowercased()) tone") }
                            }
                        } label: {
                            Label("Rewrite", systemImage: "pencil.and.outline").font(.caption.weight(.medium))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                }
                Picker("Scope", selection: $scope) {
                    ForEach(AIScope.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)

                HStack(spacing: 8) {
                    TextField("Ask about this document…", text: $question)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(ask)
                    Button(action: ask) {
                        Image(systemName: "arrow.up.circle.fill").font(.title2)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(question.isEmpty ? Color.secondary : Color.accentColor)
                    .disabled(question.isEmpty || editor.aiBusy)
                    .keyboardShortcut(.return, modifiers: .command)
                }
            }
            .padding(12)
        }
        .overlay {
            if editor.aiBusy { IntelligenceGlow().allowsHitTesting(false).transition(.opacity) }
        }
        .animation(Motion.gentle, value: editor.aiBusy)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ask your document")
                .font(Typography.display(22))
            Text("Summarise long reports, find answers, pull out names and dates, or rewrite a passage. Choose what to read with the scope control below.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color.purple.opacity(0.10), Color.orange.opacity(0.08)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func ask() {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        question = ""
        send(.ask(q), q)
    }

    private func send(_ task: AITask, _ prompt: String) {
        guard !editor.aiBusy else { return }
        let scope = self.scope
        Task { await editor.ask(task, scope: scope, prompt: prompt) }
    }
}

private struct Chip: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
        .hoverLift(1.05)
    }
}

private struct ChatBubble: View {
    let message: ChatMessage

    var body: some View {
        let isUser = message.role == .user
        HStack {
            if isUser { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 6) {
                Text(rendered)
                    .textSelection(.enabled)
                    .font(.callout)
                    .foregroundStyle(isUser ? Color.white : Color.primary)
                if !isUser {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(message.text, forType: .string)
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc").font(.caption2)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background {
                if isUser {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.accentColor.gradient)
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.regularMaterial)
                }
            }
            if !isUser { Spacer(minLength: 20) }
        }
    }

    private var rendered: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: message.text, options: options)) ?? AttributedString(message.text)
    }
}

private struct ThinkingRow: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .symbolEffect(.variableColor.iterative, options: .repeating)
                .foregroundStyle(LinearGradient(colors: [.purple, .pink, .orange], startPoint: .leading, endPoint: .trailing))
            Text("Reading…").font(.callout).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// A slowly turning rainbow edge while the assistant is working.
private struct IntelligenceGlow: View {
    @State private var spin = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        AngularGradient(colors: [.purple, .pink, .orange, .yellow, .mint, .blue, .purple], center: .center)
            .scaleEffect(2)
            .rotationEffect(.degrees(spin ? 360 : 0))
            .mask(Rectangle().strokeBorder(lineWidth: 3).blur(radius: 2))
            .opacity(0.8)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 4).repeatForever(autoreverses: false)) { spin = true }
            }
    }
}
