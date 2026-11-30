# Vellum — Product Requirements

A native macOS PDF studio for reading, editing, annotating, converting, signing and protecting PDF documents. The app follows Apple's Human Interface Guidelines and has a calm, editorial look.

---

## 1. General requirements

| Area | Requirement |
|---|---|
| **Purpose** | One app that covers the full life of a PDF: read, mark up, edit, organise pages, convert, recognise text, fill and build forms, sign, protect, check and share. |
| **Platforms** | macOS 15 Sequoia or later on Apple silicon and Intel. Apple Intelligence features need macOS 26 or later on a supported Mac. |
| **File formats: open** | PDF 1.0–2.0, including encrypted PDFs. |
| **File formats: import → PDF** | PNG, JPEG, HEIC, TIFF, GIF, BMP, DOCX, RTF, RTFD, HTML, TXT. |
| **File formats: export** | PDF, DOCX, RTF, TXT, HTML, CSV (for XLSX/Numbers), PNG, JPEG, TIFF. |
| **Performance** | Opens a 500-page text PDF in under 1.5 s. Scrolling stays at 60 fps. First thumbnails appear within 300 ms. Undo/redo responds in under 200 ms on documents up to 50 MB. |
| **Privacy** | All processing (OCR, AI, conversion) runs on the device. No telemetry. |

## 2. PDF viewer
Page navigation, zoom (fit, actual size, presets, pinch), full-text search with highlighted results, page thumbnails, bookmarks/outline, single, continuous, two-up and book layouts, and a go-to-page control.

## 3. PDF editing
Replace existing text with matched font and size, add text boxes with font, size and colour, place images, draw shapes (rectangle, oval, line, arrow), add web and in-document links, and edit document properties.

## 4. Page management
Insert blank pages or pages from files, delete, duplicate, rotate, reorder by drag and drop, extract to a new file, merge several PDFs, and split by page, by every N pages or by custom ranges.

## 5. Annotations
Highlight, underline, strikethrough, sticky notes, free-hand drawing, shapes, stamps (Approved, Draft, Confidential…), text comments. Each annotation records its author and time and can be recoloured, edited, moved and deleted.

## 6. Document conversion
PDF ↔ DOCX, RTF, TXT, HTML, CSV, PNG, JPEG, TIFF. Images and office/rich-text documents can be combined into a new PDF.

## 7. OCR
On-device text recognition (Vision) for scans and photos. Produces searchable PDFs by laying an invisible text layer exactly over the image. Accurate and fast modes; automatic language detection; option to skip pages that already have text.

## 8. Forms
Fill interactive AcroForm fields. Create text fields and checkboxes. Named fields are kept when saving.

## 9. Digital signatures
Draw a handwritten signature once, store it on the Mac, place it anywhere as a vector ink annotation stamped with signer and date. *Certificate-based (PKCS#7) signing and verification is planned — see §16.*

## 10. Security
AES encryption with an open password, permission controls (printing, copying, editing/commenting/forms) with an owner password, unlocking protected files, and true redaction that permanently removes content under marked areas.

## 11. Advanced tools
Word-level document comparison, compression (three levels, optional flattening), and a preflight report covering metadata, page sizes, text layers, encryption, annotations, outline and PDF/A / PDF/X prerequisites.

## 12. AI integration
Summarise, ask questions, extract key facts (people, organisations, places, dates, links, phone numbers, addresses) and rewrite passages in four tones. Uses Apple's on-device foundation model when available, with on-device NaturalLanguage fallbacks otherwise. The scope can be the whole document, the current page or the selection.

## 13. Cloud and collaboration
Native share sheet (Mail, Messages, AirDrop, Notes…), iCloud Drive storage through standard save/open, automatic versions with File ▸ Revert To ▸ Browse All Versions, named snapshots, and author attribution on every annotation.

## 14. Interface and UX
Sidebar (pages, bookmarks, annotations, search results), inspector (style, document, assistant), unified toolbar, floating glass tool palette, full menu bar with keyboard shortcuts, Settings window, light/dark/system appearance, four canvas styles, SF Pro and New York typography, SF Symbols, and subtle spring animations that respect Reduce Motion.

## 15. Technical architecture
| Layer | Choice |
|---|---|
| UI | SwiftUI (NavigationSplitView, inspector, searchable, Form, Commands) with AppKit where needed |
| Documents | `DocumentGroup` + `ReferenceFileDocument` → open/save/autosave/Versions/Recents handled by the system |
| Rendering | PDFKit `PDFView` subclass; Core Graphics for rasterising, flattening and searchable-page generation |
| OCR | Vision `VNRecognizeTextRequest` |
| AI | FoundationModels (`LanguageModelSession`) on macOS 26+, NaturalLanguage + NSDataDetector fallback |
| Conversion | NSAttributedString (DOCX/RTF/HTML in), NSPrintOperation pagination, Core Text |
| Undo | Snapshot-based undo registered with the window's UndoManager |
| Storage | The PDF file itself (annotations, outline, metadata, forms); UserDefaults for preferences and signature; Application Support for snapshots |

## 16. Non-functional requirements
| Category | Requirement |
|---|---|
| Reliability | Every edit is undoable. Autosave and Versions prevent data loss. A failed operation never corrupts the open document. |
| Security | Redaction removes content irreversibly (rasterised). Passwords are never stored by the app. Signatures stay on the device. |
| Accessibility | All controls have VoiceOver labels; full keyboard operation; Dynamic Type-friendly system fonts; Reduce Motion disables decorative animation; contrast meets WCAG AA. |
| Speed | See §1 performance targets. Long tasks (OCR) report progress and never block the UI. |
| Scalability | Lazy thumbnail rendering; documents of 2,000+ pages remain navigable. |
| Localisation | All UI strings ready for `String(localized:)` extraction. |

---

## Feature-by-feature requirements

Priority: **Essential** (must ship) · **Important** (should ship) · **Optional** (nice to have)

| # | Feature name | Detailed description | Expected behaviour | Priority | Acceptance criteria |
|---|---|---|---|---|---|
| V1 | Page navigation | Move through pages by scrolling, toolbar arrows, menu, keyboard or page badge. | Current page number updates live in the badge, window subtitle and sidebar. | Essential | ⌥⌘↓/↑ move one page; typing a number in the page badge jumps to it; subtitle reads "Page n of N". |
| V2 | Zoom | Zoom in/out, actual size, zoom to fit and presets 50–400 %. | Zoom is smooth; the percentage in the toolbar animates to the new value. | Essential | ⌘+, ⌘−, ⌘0 and ⌘9 work; preset menu sets the exact factor. |
| V3 | Search | Full-text search, case- and diacritic-insensitive. | All matches are highlighted; results list shows page and context with the match in bold. | Essential | ⌘F focuses search; Return runs it; ⌘G/⇧⌘G cycle results; "No matches" toast when none. |
| V4 | Thumbnails | Sidebar of page thumbnails. | Current page has an accent ring; the list follows the reader. | Essential | Thumbnails render lazily; clicking one navigates; refresh after edits. |
| V5 | Bookmarks | Outline view and user bookmarks stored in the PDF. | Nested outline is browsable; ⌘D adds a bookmark named after the page's first line. | Important | Bookmarks survive save/reopen; can be renamed and deleted. |
| V6 | Display modes | Single, continuous, two-up, two-up continuous, book layout. | Layout switches with an animated segmented control. | Important | ⌘1–⌘4 switch layouts; default layout configurable in Settings. |
| E1 | Edit existing text | Click a line, rewrite it. | Original line is covered and replaced with text in a matching font and size. | Important | Replacement visible in Preview/Acrobat after save; undoable. |
| E2 | Text boxes | Free text with font size and colour. | Dragging places a box; content edited in the inspector. | Essential | Text persists after save and remains editable. |
| E3 | Images | Place an image inside a dragged frame. | Image keeps its aspect ratio and is written into the page content. | Important | Other annotations on the page stay editable; undoable. |
| E4 | Shapes | Rectangle, oval, line, arrow with stroke and optional fill. | Live dashed preview while dragging. | Important | Stroke width 0.5–12 pt; colour from the palette. |
| E5 | Links | Web or in-document links over a dragged area. | Clicking the area in Select mode follows the link. | Optional | URL links open in the browser; page links jump to the page. |
| E6 | Properties | Title, author, subject, keywords. | Edited in the Document inspector. | Important | Values readable by Finder Get Info / Spotlight after save. |
| P1 | Insert pages | Blank pages or pages from PDFs/images. | Inserted after the current page by default. | Essential | Blank page matches the size of its neighbour. |
| P2 | Delete pages | Remove one or many pages. | Confirmation toast; the last page can't be deleted. | Essential | Undo restores pages in the original order. |
| P3 | Reorder pages | Drag thumbnails to reorder. | Rows animate into place. | Essential | Multi-page moves preserve relative order. |
| P4 | Rotate pages | 90° left/right for selected pages. | Thumbnails refresh with the new orientation. | Essential | ⌘L/⌘R; rotation is saved in the file. |
| P5 | Extract | Save selected pages as a new PDF. | Save panel proposes "Name (pages a-b).pdf". | Important | Output contains exactly the chosen pages. |
| P6 | Merge | Append several PDFs; or drop files onto the window. | Pages appear at the end; toast reports the count. | Essential | Annotations of merged files are kept. |
| P7 | Split | Every page, every N pages or custom ranges. | Files written to a chosen folder, which opens in Finder. | Important | Range syntax "1-3, 7" validated; invalid ranges show a message. |
| A1 | Highlight / underline / strikethrough | Text markup in seven colours. | Drag across text; the markup appears when the mouse is released. | Essential | Multi-line selections create one annotation per line. |
| A2 | Notes | Sticky notes pinned anywhere. | Inspector opens to write the note. | Essential | Notes show author and time; visible in Preview. |
| A3 | Drawing | Free-hand ink. | Smooth live stroke following the pointer. | Important | Stroke saved as a standard ink annotation. |
| A4 | Stamps | Approved, Reviewed, Draft, Confidential, Final, Void. | Coloured bordered label placed by drag or click. | Optional | Stamps readable in other PDF viewers. |
| A5 | Manage annotations | List, select, move, recolour, edit, delete. | Annotation list grouped by page; Delete key removes the selected one. | Essential | Moving an annotation is a single undo step. |
| C1 | PDF → Word | DOCX export with text and styling. | Opens in Word and Pages. | Essential | Text order matches reading order on simple layouts. |
| C2 | PDF → text/RTF/HTML | Text, rich text, web page (optionally with page images). | HTML uses system fonts and adapts to dark mode. | Important | Characters, including accents and emoji, round-trip correctly. |
| C3 | PDF → spreadsheet | CSV of tabular lines for Excel/Numbers. | Columns detected from tabs or runs of spaces. | Optional | Quoted cells for commas/quotes per RFC 4180. *(Native XLSX: planned.)* |
| C4 | PDF → images | PNG, JPEG (quality), TIFF at 72–600 dpi. | One file per page in the chosen folder. | Important | Output pixel size = page size × dpi ÷ 72. |
| C5 | Files → PDF | Images, DOCX, RTF, HTML, TXT into one PDF. | Letter-size pagination with margins; result opens in a new window. | Essential | Multi-file selection becomes one ordered PDF. *(PPTX import: planned.)* |
| O1 | Text recognition | OCR scanned pages on the device. | Progress bar; result announced with page count. | Essential | Recognised words are findable with ⌘F and copyable. |
| O2 | Searchable PDF | Invisible text layer aligned to the scan. | The page looks unchanged. | Essential | Selecting a word highlights it in the right place. |
| F1 | Fill forms | Type into fields, tick checkboxes. | Works in Select mode. | Essential | Values saved and visible in other viewers. |
| F2 | Create forms | Add text fields and checkboxes. | Auto-named "Field n" / "Checkbox n". | Important | Fields are interactive after save and reopen. |
| S1 | Handwritten signature | Draw, save and place a signature. | Signature fits the dragged frame and keeps its proportions. | Essential | Saved signature is reused across documents; can be removed. |
| S2 | Certificate signatures | Sign with an X.509 identity and verify existing signatures. | Signature panel shows validity. | Optional | *Planned for v1.1.* |
| X1 | Password protection | Open password + permissions. | Applied on next save; undoable. | Essential | Preview asks for the password; restricted actions are blocked. |
| X2 | Unlock | Open encrypted files. | Lock screen with password field; wrong password shakes. | Essential | Document stays protected with the same password when re-saved. |
| X3 | Redaction | Mark areas, then apply. | Applying rasterises the affected pages and removes the hidden content. | Essential | Redacted text can't be found by search or copied; annotations over redacted areas are removed. |
| T1 | Compare | Word-level diff against another PDF. | Changed pages listed with counts; removed words struck through in red, added in green. | Important | Identical documents report no changes. |
| T2 | Compress | Light, balanced, strong; optional flattening. | Animated before/after size bars. | Important | Original is never overwritten. |
| T3 | Preflight / PDF/A / PDF/X | Checklist of standards prerequisites. | Pass / warning / info items animate in. | Optional | Flags encryption, missing metadata, textless pages, pending redactions. *(Full validation & conversion: planned.)* |
| I1 | Summarise | Bullet summary of document, page or selection. | Assistant panel shows a "Reading…" state with a glowing edge. | Important | Works offline; long documents are summarised in chunks. |
| I2 | Ask questions | Questions answered from the document. | Answers cite only document content. | Important | Says so when the answer isn't in the text. |
| I3 | Extract | People, organisations, places, dates, links, phones, addresses. | Grouped bullet lists. | Important | Works without Apple Intelligence. |
| I4 | Rewrite | Concise, formal, friendly, plain language. | Copyable result. | Optional | Requires Apple Intelligence; otherwise explains why. |
| K1 | Share | System share sheet. | Toolbar share button for saved documents. | Essential | AirDrop, Mail and Messages available. |
| K2 | Sync | iCloud Drive via standard file panels. | Documents in iCloud Drive open on any Mac. | Important | No custom sync service required. |
| K3 | Version history | System Versions + named snapshots. | Snapshots list with date and size; restore is undoable. | Important | File ▸ Revert To ▸ Browse All Versions works. |
| U1 | Toolbar and palette | Unified toolbar and floating glass palette. | Palette collapses to grouped menus in narrow windows; selection pill slides between tools. | Essential | Every tool reachable by mouse, menu and keyboard. |
| U2 | Panels | Sidebar and inspector. | Both toggle with standard shortcuts and animate. | Essential | ⌃⌘S and ⌥⌘I work. |
| U3 | Themes | Light, dark, system; four canvas styles. | Changes apply instantly to open windows. | Important | Choices persist across launches. |
| U4 | Shortcuts | Menu-bar commands with key equivalents. | Shortcuts listed in Settings. | Essential | No shortcut steals keys from text fields. |
| N1 | Undo / redo | Every document change is undoable. | Edit menu shows the action name. | Essential | Undo after save marks the document as edited again. |
| N2 | Accessibility | VoiceOver, keyboard, Reduce Motion. | Decorative animation pauses with Reduce Motion. | Essential | All buttons have labels; thumbnails announce "Page n". |

---

### Out of scope for v1 (tracked)
Certificate-based digital signatures and verification · native XLSX and PPTX export · PPTX import · full PDF/A and PDF/X conversion and validation · real-time multi-user co-editing · reflowing paragraph editing of existing text.
