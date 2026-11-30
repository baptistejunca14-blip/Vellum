# Vellum

*A quiet studio for your documents.* Vellum is a native macOS PDF app written in SwiftUI and PDFKit. It follows Apple's design language: SF Pro and New York type, SF Symbols, translucent materials (Liquid Glass on macOS 26), a sidebar and inspector layout, and gentle spring animations.

See **[REQUIREMENTS.md](REQUIREMENTS.md)** for the full specification and the feature-by-feature table.

## Build and run

You need a Mac with **macOS 14 Sonoma or later** and **Xcode 15.3 or later**.

```bash
cd Vellum
./scripts/build-app.sh          # builds build/Vellum.app, draws the icon, signs it ad hoc
open build/Vellum.app
```

To work on it in Xcode, either:
- open `Package.swift` directly in Xcode (fastest, good for editing). The app needs its Info.plist to open documents, so run it with the script above, or
- generate a full app project: `brew install xcodegen && xcodegen`, then open `Vellum.xcodeproj` and press ⌘R.

## What's inside

| Area | Where |
|---|---|
| App, scenes, menu commands | `Sources/Vellum/App` |
| Look and feel (motion, type, palette, glass, aurora) | `Sources/Vellum/Design/Theme.swift` |
| Document model and undo | `Model/PDFFileDocument.swift` |
| Editor state and actions (annotations, pages, files) | `Model/EditorState*.swift` |
| PDF view with drawing tools | `PDF/EditorPDFView.swift` |
| Rendering, flattening, redaction | `PDF/PageRenderer.swift` |
| OCR · AI · conversion · compare · preflight · snapshots | `Services/` |
| Welcome, editor, palette, sidebar, inspector, sheets, settings | `Views/` |

## Feature status (v1)

Built: viewer (navigation, zoom, search, thumbnails, bookmarks, layouts) · text replacement, text boxes, images, shapes, links, metadata · insert, delete, duplicate, rotate, reorder, extract, merge, split · highlights, underline, strikethrough, notes, ink, stamps, annotation list · export to DOCX, RTF, TXT, HTML, CSV, PNG, JPEG, TIFF · create PDFs from images, DOCX, RTF, HTML and TXT · on-device OCR with searchable output · fill and create form fields · handwritten signatures · passwords, permissions, unlocking and true redaction · compare, compress, preflight · on-device AI summarise, ask, extract and rewrite · share, Versions and named snapshots · Settings, themes and shortcuts.

Planned: certificate signatures, native XLSX and PPTX, full PDF/A and PDF/X conversion, live co-editing.

## Notes
- **AI** uses Apple's on-device foundation model on macOS 26 with Apple Intelligence turned on. On older systems it falls back to on-device language analysis (summaries, passages, entities). Nothing is sent to a server.
- **Editing existing text** works the way most PDF editors do it: the original line is covered and new text is set in a matching font.
- **Redaction** rasterises affected pages so the hidden content is really gone. Run OCR afterwards to make those pages searchable again.
