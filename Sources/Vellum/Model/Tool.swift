import SwiftUI
import PDFKit

enum ToolGroup: String, CaseIterable, Identifiable {
    case pointer, markup, draw, insert, forms, protect
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pointer: return "Select"
        case .markup: return "Markup"
        case .draw: return "Draw"
        case .insert: return "Insert"
        case .forms: return "Forms"
        case .protect: return "Protect"
        }
    }
    var tools: [Tool] { Tool.allCases.filter { $0.group == self } }
}

enum Tool: String, CaseIterable, Identifiable, Hashable {
    case select, editText
    case highlight, underline, strikeOut, note, freeText
    case ink, rectangle, oval, line, arrow
    case stamp, signature, image, link
    case textField, checkbox
    case redact

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: return "Select"
        case .editText: return "Edit Text"
        case .highlight: return "Highlight"
        case .underline: return "Underline"
        case .strikeOut: return "Strikethrough"
        case .note: return "Note"
        case .freeText: return "Text Box"
        case .ink: return "Draw"
        case .rectangle: return "Rectangle"
        case .oval: return "Oval"
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .stamp: return "Stamp"
        case .signature: return "Signature"
        case .image: return "Image"
        case .link: return "Link"
        case .textField: return "Text Field"
        case .checkbox: return "Checkbox"
        case .redact: return "Redact"
        }
    }

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .editText: return "character.cursor.ibeam"
        case .highlight: return "highlighter"
        case .underline: return "underline"
        case .strikeOut: return "strikethrough"
        case .note: return "note.text"
        case .freeText: return "textformat"
        case .ink: return "scribble.variable"
        case .rectangle: return "rectangle"
        case .oval: return "circle"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .stamp: return "seal"
        case .signature: return "signature"
        case .image: return "photo"
        case .link: return "link"
        case .textField: return "character.textbox"
        case .checkbox: return "checkmark.square"
        case .redact: return "eye.slash"
        }
    }

    var hint: String {
        switch self {
        case .select: return "Select text, follow links, fill forms. Drag annotations to move them."
        case .editText: return "Click a line of text to rewrite it."
        case .highlight, .underline, .strikeOut: return "Drag across text to mark it up."
        case .note: return "Click anywhere to pin a note."
        case .freeText: return "Drag to place a text box."
        case .ink: return "Draw freely on the page."
        case .rectangle, .oval: return "Drag to draw a shape."
        case .line, .arrow: return "Drag from start to end."
        case .stamp: return "Drag to place a stamp."
        case .signature: return "Drag where your signature should go."
        case .image: return "Drag a frame, then choose an image."
        case .link: return "Drag over the area that should become a link."
        case .textField: return "Drag to add a fillable text field."
        case .checkbox: return "Click to add a checkbox."
        case .redact: return "Mark areas, then choose Apply Redactions."
        }
    }

    var group: ToolGroup {
        switch self {
        case .select, .editText: return .pointer
        case .highlight, .underline, .strikeOut, .note, .freeText: return .markup
        case .ink, .rectangle, .oval, .line, .arrow: return .draw
        case .stamp, .signature, .image, .link: return .insert
        case .textField, .checkbox: return .forms
        case .redact: return .protect
        }
    }

    var isMarkup: Bool { self == .highlight || self == .underline || self == .strikeOut }

    /// Tools that are placed by dragging a rectangle on the page.
    var isDragShape: Bool {
        switch self {
        case .freeText, .rectangle, .oval, .line, .arrow, .stamp, .signature, .image, .link, .textField, .checkbox, .redact:
            return true
        default:
            return false
        }
    }

    var usesStroke: Bool { [.ink, .rectangle, .oval, .line, .arrow].contains(self) }
    var usesFont: Bool { [.freeText, .editText].contains(self) }

    /// Size used when the user clicks instead of dragging.
    var defaultSize: CGSize {
        switch self {
        case .freeText: return CGSize(width: 180, height: 36)
        case .rectangle: return CGSize(width: 120, height: 80)
        case .oval: return CGSize(width: 100, height: 100)
        case .line, .arrow: return CGSize(width: 120, height: 0)
        case .stamp: return CGSize(width: 160, height: 50)
        case .signature: return CGSize(width: 180, height: 64)
        case .image: return CGSize(width: 200, height: 150)
        case .link: return CGSize(width: 120, height: 20)
        case .textField: return CGSize(width: 180, height: 24)
        case .checkbox: return CGSize(width: 16, height: 16)
        case .redact: return CGSize(width: 120, height: 18)
        default: return CGSize(width: 100, height: 40)
        }
    }
}

enum StampKind: String, CaseIterable, Identifiable {
    case approved, reviewed, draft, confidential, final, void

    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
    var nsColor: NSColor {
        switch self {
        case .approved: return NSColor(srgbRed: 0.18, green: 0.55, blue: 0.34, alpha: 1)
        case .reviewed: return NSColor(srgbRed: 0.20, green: 0.42, blue: 0.78, alpha: 1)
        case .draft: return NSColor(srgbRed: 0.45, green: 0.45, blue: 0.50, alpha: 1)
        case .confidential: return NSColor(srgbRed: 0.78, green: 0.20, blue: 0.24, alpha: 1)
        case .final: return NSColor(srgbRed: 0.42, green: 0.30, blue: 0.75, alpha: 1)
        case .void: return NSColor(srgbRed: 0.70, green: 0.28, blue: 0.10, alpha: 1)
        }
    }
}

enum DisplayModeOption: Int, CaseIterable, Identifiable {
    case single, continuous, twoUp, twoUpContinuous

    var id: Int { rawValue }
    var mode: PDFDisplayMode {
        switch self {
        case .single: return .singlePage
        case .continuous: return .singlePageContinuous
        case .twoUp: return .twoUp
        case .twoUpContinuous: return .twoUpContinuous
        }
    }
    var title: String {
        switch self {
        case .single: return "Single Page"
        case .continuous: return "Continuous Scroll"
        case .twoUp: return "Two Pages"
        case .twoUpContinuous: return "Two Pages, Continuous"
        }
    }
    var symbol: String {
        switch self {
        case .single: return "doc"
        case .continuous: return "scroll"
        case .twoUp: return "book"
        case .twoUpContinuous: return "rectangle.split.2x1"
        }
    }
    static func from(_ mode: PDFDisplayMode) -> DisplayModeOption {
        allCases.first { $0.mode == mode } ?? .continuous
    }
}

enum SidebarMode: String, CaseIterable, Identifiable {
    case thumbnails, outline, annotations, search
    var id: String { rawValue }
    var title: String {
        switch self {
        case .thumbnails: return "Pages"
        case .outline: return "Bookmarks"
        case .annotations: return "Annotations"
        case .search: return "Search Results"
        }
    }
    var symbol: String {
        switch self {
        case .thumbnails: return "square.grid.2x2"
        case .outline: return "list.bullet.indent"
        case .annotations: return "text.bubble"
        case .search: return "magnifyingglass"
        }
    }
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case style, info, assistant
    var id: String { rawValue }
    var title: String {
        switch self {
        case .style: return "Style"
        case .info: return "Document"
        case .assistant: return "Assistant"
        }
    }
}

struct TextEditRequest: Identifiable {
    let id = UUID()
    let pageIndex: Int
    let bounds: CGRect
    let original: String
    let fontName: String
    let fontSize: CGFloat
}

struct LinkRequest: Identifiable {
    let id = UUID()
    let pageIndex: Int
    let rect: CGRect
}

enum SheetKind: Identifiable {
    case signature, security, export, compress, ocr, compare, preflight, split, snapshots
    case textEdit(TextEditRequest)
    case link(LinkRequest)

    var id: String {
        switch self {
        case .signature: return "signature"
        case .security: return "security"
        case .export: return "export"
        case .compress: return "compress"
        case .ocr: return "ocr"
        case .compare: return "compare"
        case .preflight: return "preflight"
        case .split: return "split"
        case .snapshots: return "snapshots"
        case .textEdit(let r): return "text-\(r.id)"
        case .link(let r): return "link-\(r.id)"
        }
    }
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let symbol: String
}

struct ChatMessage: Identifiable, Equatable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    let text: String
}
