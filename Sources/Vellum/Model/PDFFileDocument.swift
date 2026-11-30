import SwiftUI
import PDFKit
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

        // PDFAccessPermissions bit values, spelled out because newer SDKs don't import
        // the type as an OptionSet.
        let lowQualityPrinting = 1 << 0
        let highQualityPrinting = 1 << 1
        let documentChanges = 1 << 2
        let documentAssembly = 1 << 3
        let contentCopying = 1 << 4
        let contentAccessibility = 1 << 5
        let commenting = 1 << 6
        let formFieldEntry = 1 << 7

        var permissions = contentAccessibility
        if allowPrinting { permissions |= lowQualityPrinting | highQualityPrinting }
        if allowCopying { permissions |= contentCopying }
        if allowEditing {
            permissions |= documentChanges | documentAssembly | commenting | formFieldEntry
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

    init() {
        let doc = PDFDocument()
        let page = PDFPage()
        page.setBounds(CGRect(x: 0, y: 0, width: 612, height: 792), for: .mediaBox)
        doc.insert(page, at: 0)
        pdf = doc
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let doc = PDFDocument(data: data) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        pdf = doc
    }

    func snapshot(contentType: UTType) throws -> Data {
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
