import SwiftUI
import PDFKit

struct EditorView: View {
    @ObservedObject var document: PDFFileDocument
    let fileURL: URL?

    @State private var editor = EditorState()
    @Environment(\.undoManager) private var undoManager
    @State private var columns: NavigationSplitViewVisibility = .all
    @AppStorage(Prefs.showPalette) private var showPalette = true
    @AppStorage(Prefs.canvas) private var canvas: CanvasStyle = .studio

    var body: some View {
        Group {
            if document.pdf.isLocked {
                UnlockView(document: document)
            } else if document.draft != nil {
                WriterView(document: document, undoManager: undoManager)
            } else {
                workspace
            }
        }
        .frame(minWidth: 820, minHeight: 560)
        .onAppear { editor.bind(document: document, undoManager: undoManager, fileURL: fileURL) }
        .onChange(of: undoManager, initial: true) { _, manager in
            editor.bind(document: document, undoManager: manager, fileURL: fileURL)
        }
        .onChange(of: fileURL) { _, url in editor.fileURL = url }
        .onChange(of: document.revision) { _, _ in
            if let selected = editor.selectedAnnotation, selected.page?.document !== document.pdf {
                editor.select(nil)
            }
        }
        .focusedSceneValue(\.editor, editor)
    }

    private var workspace: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(editor: editor, document: document)
                .navigationSplitViewColumnWidth(min: 190, ideal: 230, max: 340)
        } detail: {
            ZStack {
                PDFCanvas(document: document, editor: editor,
                          displayMode: editor.displayMode,
                          displaysAsBook: editor.displaysAsBook,
                          canvas: canvas)

                VStack(spacing: 12) {
                    if let toast = editor.toast {
                        ToastView(toast: toast)
                            .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9)))
                            .id(toast.id)
                    }
                    Spacer()
                    HStack(alignment: .bottom) {
                        Spacer()
                        if showPalette {
                            ToolPalette(editor: editor)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        Spacer()
                    }
                    .overlay(alignment: .bottomTrailing) {
                        PageBadge(editor: editor, pageCount: document.pdf.pageCount)
                    }
                }
                .padding(16)
                .animation(Motion.spring, value: showPalette)
            }
            .inspector(isPresented: $editor.inspectorShown) {
                InspectorView(editor: editor, document: document)
                    .inspectorColumnWidth(min: 260, ideal: 300, max: 400)
            }
        }
        .navigationSubtitle("Page \(editor.currentPageIndex + 1) of \(document.pdf.pageCount)")
        .toolbar { EditorToolbar(editor: editor, fileURL: fileURL) }
        .searchable(text: $editor.searchText, placement: .toolbar, prompt: "Search document")
        .onSubmit(of: .search) { editor.runSearch() }
        .onChange(of: editor.searchText) { _, text in
            if text.isEmpty { editor.clearSearch() }
        }
        .sheet(item: $editor.activeSheet) { sheet in
            SheetRouter(sheet: sheet, editor: editor, document: document)
        }
        .dropDestination(for: URL.self) { urls, _ in
            editor.insertPages(from: urls, at: editor.pageCount)
        }
    }
}

// MARK: - Toolbar

struct EditorToolbar: ToolbarContent {
    @Bindable var editor: EditorState
    let fileURL: URL?

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            ControlGroup {
                Button { editor.previousPage() } label: { Label("Previous Page", systemImage: "chevron.up") }
                Button { editor.nextPage() } label: { Label("Next Page", systemImage: "chevron.down") }
            }
            .help("Previous / next page")
        }

        ToolbarItem(placement: .principal) {
            Picker("Layout", selection: Binding(
                get: { DisplayModeOption.from(editor.displayMode) },
                set: { option in withAnimation(Motion.spring) { editor.displayMode = option.mode } })) {
                ForEach(DisplayModeOption.allCases) { option in
                    Image(systemName: option.symbol).help(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .help("Page layout")
        }

        ToolbarItem {
            Menu {
                Button("Zoom In") { editor.zoomIn() }
                Button("Zoom Out") { editor.zoomOut() }
                Divider()
                Button("Zoom to Fit") { editor.zoomToFit() }
                ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 4.0] as [CGFloat], id: \.self) { factor in
                    Button("\(Int(factor * 100))%") { editor.setZoom(factor) }
                }
            } label: {
                Text("\(Int((editor.scale * 100).rounded()))%")
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: 44, alignment: .trailing)
            }
            .menuIndicator(.visible)
            .fixedSize()
            .help("Zoom")
        }

        ToolbarItem {
            Menu {
                Button("Insert Blank Page", systemImage: "plus.rectangle") { editor.insertBlankPage() }
                Button("Insert from File…", systemImage: "doc.badge.plus") { editor.insertPagesFromFile() }
                Button("Merge PDFs…", systemImage: "square.stack.3d.up") { editor.mergePDFs() }
                Divider()
                Button("Rotate Left", systemImage: "rotate.left") { editor.rotatePages(editor.targetPages, by: -90) }
                Button("Rotate Right", systemImage: "rotate.right") { editor.rotatePages(editor.targetPages, by: 90) }
                Button("Duplicate", systemImage: "plus.square.on.square") { editor.duplicatePages(editor.targetPages) }
                Button("Extract…", systemImage: "arrow.up.doc") { editor.extractPages(editor.targetPages) }
                Button("Split Document…", systemImage: "scissors") { editor.activeSheet = .split }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) { editor.deletePages(editor.targetPages) }
            } label: {
                Label("Pages", systemImage: "doc.on.doc")
            }
            .help("Page management")
        }

        ToolbarItem {
            Menu {
                Button("Recognise Text (OCR)…", systemImage: "text.viewfinder") { editor.activeSheet = .ocr }
                Button("Compare…", systemImage: "arrow.left.arrow.right") { editor.activeSheet = .compare }
                Button("Compress…", systemImage: "arrow.down.right.and.arrow.up.left") { editor.activeSheet = .compress }
                Button("Preflight…", systemImage: "checklist") { editor.activeSheet = .preflight }
                Divider()
                Button("Protect…", systemImage: "lock.doc") { editor.activeSheet = .security }
                Button("Apply Redactions", systemImage: "checkmark.shield") { editor.applyRedactions() }
                Divider()
                Button("Export…", systemImage: "square.and.arrow.up.on.square") { editor.activeSheet = .export }
                Button("Snapshots…", systemImage: "clock.arrow.circlepath") { editor.activeSheet = .snapshots }
            } label: {
                Label("Tools", systemImage: "wand.and.stars")
            }
            .help("Document tools")
        }

        ToolbarItem {
            if let fileURL {
                ShareLink(item: fileURL)
                    .help("Share")
            }
        }

        ToolbarItem {
            Button {
                withAnimation(Motion.spring) { editor.inspectorShown.toggle() }
            } label: {
                Label("Inspector", systemImage: "sidebar.right")
            }
            .help("Show or hide the inspector")
        }
    }
}

// MARK: - Overlays

struct ToastView: View {
    let toast: Toast

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.symbol)
                .foregroundStyle(Color.accentColor)
                .symbolEffect(.bounce, value: toast.id)
            Text(toast.text)
                .font(.callout)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassCapsule()
        .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
    }
}

struct PageBadge: View {
    let editor: EditorState
    let pageCount: Int
    @State private var showJump = false
    @State private var target = ""

    var body: some View {
        Button { showJump = true } label: {
            HStack(spacing: 4) {
                Text("\(editor.currentPageIndex + 1)")
                    .contentTransition(.numericText(value: Double(editor.currentPageIndex)))
                Text("/ \(pageCount)").foregroundStyle(.secondary)
            }
            .font(.system(.callout, design: .rounded).weight(.medium).monospacedDigit())
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .glassCapsule()
            .animation(Motion.spring, value: editor.currentPageIndex)
        }
        .buttonStyle(.plain)
        .help("Go to page…")
        .popover(isPresented: $showJump, arrowEdge: .top) {
            HStack {
                Text("Go to page")
                TextField("1–\(pageCount)", text: $target)
                    .frame(width: 70)
                    .onSubmit {
                        if let n = Int(target) { editor.goToPage(n - 1) }
                        showJump = false
                        target = ""
                    }
            }
            .padding(14)
        }
    }
}

struct UnlockView: View {
    @ObservedObject var document: PDFFileDocument
    @State private var password = ""
    @State private var shake = 0
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            AuroraBackground()
            VStack(spacing: 18) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(.secondary)
                    .symbolEffect(.bounce, value: shake)
                Text("This document is protected")
                    .font(Typography.display(28))
                Text("Enter its password to open it.")
                    .foregroundStyle(.secondary)
                SecureField("Password", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
                    .focused($focused)
                    .onSubmit(unlock)
                    .offset(x: shake % 2 == 0 ? 0 : 8)
                    .animation(.spring(response: 0.15, dampingFraction: 0.2), value: shake)
                Button("Unlock", action: unlock)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(40)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .onAppear { focused = true }
    }

    private func unlock() {
        if !document.unlock(with: password) {
            shake += 1
            password = ""
        }
    }
}
