import SwiftUI
import AppKit
import Observation

/// Drives the NSTextView and mirrors the formatting at the cursor into observable state for the bar.
@Observable
final class WriterController {
    var family = "Helvetica"
    var size: CGFloat = 12
    var isBold = false
    var isItalic = false
    var isUnderlined = false
    var color: Color = .black

    @ObservationIgnored weak var textView: NSTextView?
    @ObservationIgnored private var refreshing = false

    private var fm: NSFontManager { .shared }
    private var base: NSFont { PDFFileDocument.defaultWritingFont }

    // MARK: Reading state

    func refresh() {
        guard let tv = textView else { return }
        refreshing = true
        defer { refreshing = false }
        var attrs = tv.typingAttributes
        let range = tv.selectedRange()
        if range.length > 0, let storage = tv.textStorage, range.location < storage.length {
            attrs = storage.attributes(at: range.location, effectiveRange: nil)
        }
        let font = (attrs[.font] as? NSFont) ?? base
        family = font.familyName ?? family
        size = font.pointSize
        let traits = fm.traits(of: font)
        isBold = traits.contains(.boldFontMask)
        isItalic = traits.contains(.italicFontMask)
        isUnderlined = ((attrs[.underlineStyle] as? Int) ?? 0) != 0
        if let c = attrs[.foregroundColor] as? NSColor { color = Color(nsColor: c) }
    }

    // MARK: Applying formatting

    private func modifyFont(_ transform: (NSFont) -> NSFont) {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let range = tv.selectedRange()
        if range.length == 0 {
            var attrs = tv.typingAttributes
            attrs[.font] = transform((attrs[.font] as? NSFont) ?? base)
            tv.typingAttributes = attrs
        } else if tv.shouldChangeText(in: range, replacementString: nil) {
            storage.beginEditing()
            storage.enumerateAttribute(.font, in: range) { value, sub, _ in
                storage.addAttribute(.font, value: transform((value as? NSFont) ?? base), range: sub)
            }
            storage.endEditing()
            tv.didChangeText()
        }
        refresh()
    }

    private func setAttribute(_ key: NSAttributedString.Key, _ value: Any?) {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let range = tv.selectedRange()
        if range.length == 0 {
            var attrs = tv.typingAttributes
            attrs[key] = value
            if value == nil { attrs.removeValue(forKey: key) }
            tv.typingAttributes = attrs
        } else if tv.shouldChangeText(in: range, replacementString: nil) {
            storage.beginEditing()
            if let value { storage.addAttribute(key, value: value, range: range) }
            else { storage.removeAttribute(key, range: range) }
            storage.endEditing()
            tv.didChangeText()
        }
        refresh()
    }

    func setFamily(_ name: String) {
        guard !refreshing else { return }
        modifyFont { NSFontManager.shared.convert($0, toFamily: name) }
    }

    func setSize(_ value: CGFloat) {
        guard !refreshing else { return }
        modifyFont { NSFontManager.shared.convert($0, toSize: value) }
    }

    func toggleBold() {
        let on = !isBold
        modifyFont { on ? NSFontManager.shared.convert($0, toHaveTrait: .boldFontMask) : NSFontManager.shared.convert($0, toNotHaveTrait: .boldFontMask) }
    }

    func toggleItalic() {
        let on = !isItalic
        modifyFont { on ? NSFontManager.shared.convert($0, toHaveTrait: .italicFontMask) : NSFontManager.shared.convert($0, toNotHaveTrait: .italicFontMask) }
    }

    func toggleUnderline() {
        setAttribute(.underlineStyle, isUnderlined ? nil : NSUnderlineStyle.single.rawValue)
    }

    func setColor(_ new: Color) {
        guard !refreshing else { return }
        setAttribute(.foregroundColor, NSColor(new))
    }

    func align(_ alignment: NSTextAlignment) {
        guard let tv = textView else { return }
        switch alignment {
        case .center: tv.alignCenter(nil)
        case .right: tv.alignRight(nil)
        case .justified: tv.alignJustified(nil)
        default: tv.alignLeft(nil)
        }
    }

    func bulletList() {
        guard let tv = textView else { return }
        let ns = tv.string as NSString
        let selection = tv.selectedRange()
        let lines = ns.lineRange(for: selection)
        let block = ns.substring(with: lines)
        let rewritten = block.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                if line.isEmpty { return "" }
                return line.hasPrefix("•\t") ? String(line.dropFirst(2)) : "•\t" + line
            }
            .joined(separator: "\n")
        if tv.shouldChangeText(in: lines, replacementString: rewritten) {
            tv.replaceCharacters(in: lines, with: rewritten)
            tv.didChangeText()
        }
    }
}

struct WriterView: View {
    @ObservedObject var document: PDFFileDocument
    let undoManager: UndoManager?
    @State private var controller = WriterController()

    var body: some View {
        VStack(spacing: 0) {
            WriterBar(controller: controller) {
                document.finishWriting(undoManager: undoManager)
            }
            Divider()
            ZStack {
                Color(nsColor: .underPageBackgroundColor)
                WriterTextView(document: document, controller: controller)
                    .frame(maxWidth: 612)
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 2)
                    .padding(.vertical, 20)
            }
        }
    }
}

struct WriterBar: View {
    @Bindable var controller: WriterController
    var finish: () -> Void

    private static let families = NSFontManager.shared.availableFontFamilies
    private static let sizes: [CGFloat] = [8, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 32, 36, 48, 72]

    var body: some View {
        HStack(spacing: 10) {
            Picker("Font", selection: Binding(get: { controller.family }, set: { controller.setFamily($0) })) {
                if !Self.families.contains(controller.family) { Text(controller.family).tag(controller.family) }
                ForEach(Self.families, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .frame(width: 170)
            .help("Font")

            Picker("Size", selection: Binding(get: { controller.size }, set: { controller.setSize($0) })) {
                if !Self.sizes.contains(controller.size) { Text("\(Int(controller.size))").tag(controller.size) }
                ForEach(Self.sizes, id: \.self) { Text("\(Int($0))").tag($0) }
            }
            .labelsHidden()
            .frame(width: 64)
            .help("Font size")

            Divider().frame(height: 18)

            Toggle(isOn: Binding(get: { controller.isBold }, set: { _ in controller.toggleBold() })) {
                Image(systemName: "bold")
            }.help("Bold")
            Toggle(isOn: Binding(get: { controller.isItalic }, set: { _ in controller.toggleItalic() })) {
                Image(systemName: "italic")
            }.help("Italic")
            Toggle(isOn: Binding(get: { controller.isUnderlined }, set: { _ in controller.toggleUnderline() })) {
                Image(systemName: "underline")
            }.help("Underline")

            ColorPicker("Text color", selection: Binding(get: { controller.color }, set: { controller.setColor($0) }),
                        supportsOpacity: false)
                .labelsHidden()
                .help("Text color")

            Divider().frame(height: 18)

            Button { controller.align(.left) } label: { Image(systemName: "text.alignleft") }.help("Align left")
            Button { controller.align(.center) } label: { Image(systemName: "text.aligncenter") }.help("Center")
            Button { controller.align(.right) } label: { Image(systemName: "text.alignright") }.help("Align right")
            Button { controller.align(.justified) } label: { Image(systemName: "text.justify") }.help("Justify")
            Button { controller.bulletList() } label: { Image(systemName: "list.bullet") }.help("Bulleted list")

            Spacer()

            Button("Finish Writing", systemImage: "checkmark.circle", action: finish)
                .help("Turn this into PDF pages you can annotate, reorder and sign")
        }
        .toggleStyle(.button)
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

struct WriterTextView: NSViewRepresentable {
    @ObservedObject var document: PDFFileDocument
    let controller: WriterController

    func makeCoordinator() -> Coordinator { Coordinator(document: document, controller: controller) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .white
        scroll.appearance = NSAppearance(named: .aqua)

        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 612, height: 792))
        text.minSize = NSSize(width: 0, height: 792)
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textContainer?.containerSize = NSSize(width: 492, height: CGFloat.greatestFiniteMagnitude)
        // Same margins as the PDF typesetting, so what you see is how the pages will break.
        text.textContainerInset = NSSize(width: 60, height: 54)
        text.textContainer?.lineFragmentPadding = 0
        text.isRichText = true
        text.importsGraphics = false
        text.allowsUndo = true
        text.usesFontPanel = true
        text.usesRuler = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.drawsBackground = true
        text.backgroundColor = .white
        text.insertionPointColor = .black
        text.appearance = NSAppearance(named: .aqua)
        text.delegate = context.coordinator

        let start = document.draft ?? NSAttributedString()
        text.textStorage?.setAttributedString(start)
        text.typingAttributes = [
            .font: PDFFileDocument.defaultWritingFont,
            .foregroundColor: NSColor.black,
        ]

        scroll.documentView = text
        controller.textView = text
        controller.refresh()
        DispatchQueue.main.async { text.window?.makeFirstResponder(text) }
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}

    final class Coordinator: NSObject, NSTextViewDelegate {
        let document: PDFFileDocument
        let controller: WriterController

        init(document: PDFFileDocument, controller: WriterController) {
            self.document = document
            self.controller = controller
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            document.draft = NSAttributedString(attributedString: tv.attributedString())
            controller.refresh()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            controller.refresh()
        }
    }
}
