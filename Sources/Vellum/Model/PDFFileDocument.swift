import SwiftUI
import PDFKit
import AppKit
import UniformTypeIdentifiers

/// Password and permission settings applied every time the document is written.
struct SecuritySettings: Equatable {
    var userPassword = ""
    var ownerPassword = ""
    var allowPrinting = true
    var allowCopying = true
    var allowEditing = true

    var isProtected: Bool {
        !userPassword.isEmpty || !ownerPassword.isEmpty || !allowPrinting || !allowCopying || !allowEditing
    }

    var writeOptions: [PDFDocumentWriteOption: Any] {
        guard isProtected else { return [:] }
        var options: [PDFDocumentWriteOption: Any] = [:]
        if !userPassword.isEmpty { options[.userPasswordOption] = userPassword }
        // Permissions only mean something with an owner password; generate one if none was given.
        options[.ownerPasswordOption] = ownerPassword.isEmpty ? UUID().uuidString : ownerPassword

        // PDFAccessPermissions is imported as a plain enum of bit flags, so combine the raw values.
        func bits(_ flags: [PDFAccessPermissions]) -> UInt {
            flags.reduce(0) { $0 | UInt($1.rawValue) }
        }
        var permissions = bits([.allowsContentAccessibility])
        if allowPrinting { permissions |= bits([.allowsLowQualityPrinting, .allowsHighQualityPrinting]) }
        if allowCopying { permissions |= bits([.allowsContentCopying]) }
        if allowEditing {
            permissions |= bits([.allowsDocumentChanges, .allowsDocumentAssembly, .allowsCommenting, .allowsFormFieldEntry])
        }
        options[.accessPermissionsOption] = NSNumber(value: permissions)
        return options
    }
}

/// The SwiftUI document. Undo is snapshot-based: every edit registers the previous
/// bytes with the window's UndoManager, which also marks the document as edited.
final class PDFFileDocument: ReferenceFileDocument {
    typealias Snapshot = Data

    static var readableContentTypes: [UTType] { [.pdf] }
    static var writableContentTypes: [UTType] { [.pdf] }

    @Published var pdf: PDFDocument
    @Published private(set) var revision = 0
    @Published private(set) var security = SecuritySettings()

    /// Rich text being typed in a brand-new document. While this is non-nil the window shows the
    /// writer; it is turned into real PDF pages on save or when the user taps "Finish Writing".
    @Published var draft: NSAttributedString?

    static let defaultWritingFont = NSFont(name: "Helvetica", size: 12) ?? NSFont.systemFont(ofSize: 12)

    init() {
        pdf = Self.blankPDF()
        draft = NSAttributedString(string: "", attributes: [
            .font: Self.defaultWritingFont,
            .foregroundColor: NSColor.black,
        ])
    }

    static func blankPDF() -> PDFDocument {
        let doc = PDFDocument()
        let page = PDFPage()
        page.setBounds(CGRect(x: 0, y: 0, width: 612, height: 792), for: .mediaBox)
        doc.insert(page, at: 0)
        return doc
    }

    /// Typeset the draft onto US Letter pages.
    private func typesetDraft() -> PDFDocument {
        guard let draft, draft.length > 0,
              let data = ConversionService.pdfData(from: draft),
              let doc = PDFDocument(data: data), doc.pageCount > 0 else {
            return Self.blankPDF()
        }
        return doc
    }

    /// Converts the typed text into PDF pages so it can be annotated, reordered and so on.
    func finishWriting(undoManager: UndoManager?) {
        guard draft != nil else { return }
        let typeset = typesetDraft()
        draft = nil
        replaceContents(with: typeset, actionName: "Finish Writing", undoManager: undoManager)
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let doc = PDFDocument(data: data) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        pdf = doc
    }

    func snapshot(contentType: UTType) throws -> Data {
        if draft != nil {
            guard let data = typesetDraft().dataRepresentation() else { throw CocoaError(.fileWriteUnknown) }
            return data
        }
        let options = security.writeOptions
        let data = options.isEmpty ? pdf.dataRepresentation() : pdf.dataRepresentation(options: options)
        guard let data else { throw CocoaError(.fileWriteUnknown) }
        return data
    }

    func fileWrapper(snapshot: Data, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: snapshot)
    }

    // MARK: Editing

    func touch() { revision += 1 }

    func apply(_ actionName: String, undoManager: UndoManager?, _ change: (PDFDocument) -> Void) {
        let before = pdf.dataRepresentation()
        change(pdf)
        if let before { registerRestore(before, actionName: actionName, undoManager: undoManager) }
        touch()
    }

    func replaceContents(with newDocument: PDFDocument, actionName: String, undoManager: UndoManager?) {
        if let before = pdf.dataRepresentation() {
            registerRestore(before, actionName: actionName, undoManager: undoManager)
        }
        pdf = newDocument
        touch()
    }

    private func registerRestore(_ data: Data, actionName: String, undoManager: UndoManager?) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { doc in
            let current = doc.pdf.dataRepresentation()
            if let restored = PDFDocument(data: data) {
                doc.pdf = restored
                doc.touch()
            }
            if let current { doc.registerRestore(current, actionName: actionName, undoManager: undoManager) }
        }
        undoManager.setActionName(actionName)
    }

    func changeSecurity(_ new: SecuritySettings, undoManager: UndoManager?) {
        let old = security
        security = new
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.changeSecurity(old, undoManager: undoManager)
        }
        undoManager?.setActionName("Change Security")
        touch()
    }

    /// Unlocks an encrypted file. The password is kept so the file stays protected when saved.
    func unlock(with password: String) -> Bool {
        guard pdf.unlock(withPassword: password) else { return false }
        security.userPassword = password
        touch()
        return true
    }
}
