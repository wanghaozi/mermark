import AppKit
import SwiftUI

extension FocusedValues {
    private struct EditorCommandsAvailable: FocusedValueKey {
        typealias Value = Bool
    }

    var editorCommandsAvailable: Bool? {
        get { self[EditorCommandsAvailable.self] }
        set { self[EditorCommandsAvailable.self] = newValue }
    }
}

struct EditorCommands: Commands {
    @ObservedObject var layoutStore: WindowLayoutStore
    @FocusedValue(\.editorCommandsAvailable) private var editorCommandsAvailable

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button(layoutStore.showSidebar ? "隐藏侧栏" : "显示侧栏") {
                layoutStore.showSidebar.toggle()
            }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(editorCommandsAvailable != true)

            Button("显示大纲") {
                layoutStore.selectSidebarSection(.outline)
            }
            .keyboardShortcut("1", modifiers: .command)
            .disabled(editorCommandsAvailable != true || !layoutStore.showSidebar)

            Button("显示文档信息") {
                layoutStore.selectSidebarSection(.document)
            }
            .keyboardShortcut("2", modifiers: .command)
            .disabled(editorCommandsAvailable != true || !layoutStore.showSidebar)

            Button("切换编辑器视图") {
                layoutStore.cycleViewMode()
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(editorCommandsAvailable != true)
        }

        CommandGroup(after: .windowArrangement) {
            Button("上一个文档") {
                switchDocument(offset: -1)
            }
            .keyboardShortcut(.leftArrow, modifiers: .command)
            .disabled(editorCommandsAvailable != true)

            Button("下一个文档") {
                switchDocument(offset: 1)
            }
            .keyboardShortcut(.rightArrow, modifiers: .command)
            .disabled(editorCommandsAvailable != true)
        }
    }

    static func performKeyEquivalentBeforePreview(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard modifiers == .command else { return false }

        switch event.charactersIgnoringModifiers?.lowercased() {
        case "l", "1", "2", "d", String(KeyEquivalent.leftArrow.character), String(KeyEquivalent.rightArrow.character):
            return NSApp.mainMenu?.performKeyEquivalent(with: event) == true
        default:
            return false
        }
    }

    private func switchDocument(offset: Int) {
        guard let currentWindow = NSApp.keyWindow else { return }
        let documents = NSDocumentController.shared.documents
        guard let currentIndex = documents.firstIndex(where: { document in
            document.windowControllers.contains { $0.window === currentWindow }
        }) else { return }

        let nextIndex = currentIndex + offset
        guard documents.indices.contains(nextIndex),
              let window = documents[nextIndex].windowControllers.compactMap(\.window).first else { return }

        window.tabGroup?.selectedWindow = window
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }
}
