import SwiftUI

struct VellumCommands: Commands {
    @FocusedValue(\.editor) private var editor

    var body: some Commands {
        SidebarCommands()
        InspectorCommands()

        CommandGroup(after: .newItem) {
            Button("Create PDF from Files…") { ConversionService.createPDFFromFiles() }
                .keyboardShortcut("n", modifiers: [.command, .option])
        }

        CommandGroup(replacing: .printItem) {
            Button("Print…") { editor?.printDocument() }
                .keyboardShortcut("p")
                .disabled(editor == nil)
        }

        CommandGroup(after: .importExport) {
            Group {
                Button("Export…") { editor?.activeSheet = .export }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                Button("Compress…") { editor?.activeSheet = .compress }
                Button("Protect with Password…") { editor?.activeSheet = .security }
                Divider()
                Button("Merge PDFs into Document…") { editor?.mergePDFs() }
                Button("Split Document…") { editor?.activeSheet = .split }
            }
            .disabled(editor == nil)
        }

        CommandGroup(after: .textEditing) {
            Group {
                Button("Find in Document") { editor?.focusSearch() }
                    .keyboardShortcut("f")
                Button("Find Next") { editor?.nextResult() }
                    .keyboardShortcut("g")
                Button("Find Previous") { editor?.previousResult() }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
            }
            .disabled(editor == nil)
        }

        CommandGroup(before: .toolbar) {
            Group {
                Button("Zoom In") { editor?.zoomIn() }.keyboardShortcut("+")
                Button("Zoom Out") { editor?.zoomOut() }.keyboardShortcut("-")
                Button("Actual Size") { editor?.actualSize() }.keyboardShortcut("0")
                Button("Zoom to Fit") { editor?.zoomToFit() }.keyboardShortcut("9")
                Divider()
                ForEach(DisplayModeOption.allCases) { option in
                    Button(option.title) { editor?.displayMode = option.mode }
                        .keyboardShortcut(KeyEquivalent(Character("\(option.rawValue + 1)")), modifiers: .command)
                }
                Toggle("Book Layout", isOn: Binding(
                    get: { editor?.displaysAsBook ?? false },
                    set: { editor?.displaysAsBook = $0 }))
                Divider()
            }
            .disabled(editor == nil)
        }

        CommandMenu("Go") {
            Group {
                Button("Previous Page") { editor?.previousPage() }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                Button("Next Page") { editor?.nextPage() }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                Button("First Page") { editor?.goToPage(0) }
                    .keyboardShortcut(.home, modifiers: .command)
                Button("Last Page") { editor?.goToPage((editor?.pageCount ?? 1) - 1) }
                    .keyboardShortcut(.end, modifiers: .command)
            }
            .disabled(editor == nil)
        }

        CommandMenu("Tools") {
            ForEach(Array(Tool.allCases.enumerated()), id: \.element) { offset, tool in
                let toggle = Toggle(tool.title, isOn: Binding(
                    get: { editor?.tool == tool },
                    set: { if $0 { editor?.choose(tool) } }))
                if offset < 9 {
                    toggle.keyboardShortcut(KeyEquivalent(Character("\(offset + 1)")), modifiers: [.command, .control])
                } else {
                    toggle
                }
            }
            .disabled(editor == nil)
            Divider()
            Button("Edit Signature…") { editor?.activeSheet = .signature }
                .disabled(editor == nil)
        }

        CommandMenu("Document") {
            Group {
                Button("Insert Blank Page") { editor?.insertBlankPage() }
                    .keyboardShortcut("n", modifiers: [.command, .shift, .option])
                Button("Insert Pages from File…") { editor?.insertPagesFromFile() }
                Button("Delete Page") { if let e = editor { e.deletePages(e.targetPages) } }
                    .keyboardShortcut(.delete, modifiers: [.command, .option])
                Button("Rotate Left") { if let e = editor { e.rotatePages(e.targetPages, by: -90) } }
                    .keyboardShortcut("l")
                Button("Rotate Right") { if let e = editor { e.rotatePages(e.targetPages, by: 90) } }
                    .keyboardShortcut("r")
                Button("Add Bookmark") { editor?.addBookmark() }
                    .keyboardShortcut("d")
                Divider()
                Button("Recognise Text (OCR)…") { editor?.activeSheet = .ocr }
                Button("Compare with Another PDF…") { editor?.activeSheet = .compare }
                Button("Preflight…") { editor?.activeSheet = .preflight }
                Button("Apply Redactions") { editor?.applyRedactions() }
                Divider()
                Button("Snapshots…") { editor?.activeSheet = .snapshots }
            }
            .disabled(editor == nil)
        }
    }
}
