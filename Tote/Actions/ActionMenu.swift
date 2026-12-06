import AppKit

/// 暫存框項目的右鍵選單：列出適用的動作，加上通用項目
@MainActor
enum ActionMenu {
    static func make(for urls: [URL], run: @escaping (any ToteAction, ActionChoice?) -> Void) -> NSMenu? {
        guard !urls.isEmpty else { return nil }
        let menu = NSMenu()
        var previousGroup: ActionGroup?
        for action in ActionRegistry.actions(for: urls) {
            // 處理類和傳送類之間加分隔線
            if let previousGroup, previousGroup != action.group { menu.addItem(.separator()) }
            previousGroup = action.group
            let item = ClosureMenuItem(title: action.name) { run(action, nil) }
            item.image = NSImage(systemSymbolName: action.icon, accessibilityDescription: nil)
            let choices = action.choices(for: urls)
            if !choices.isEmpty {
                // 有選項的動作：本身只是子選單的標題
                item.action = nil
                item.submenu = NSMenu()
                for choice in choices {
                    item.submenu?.addItem(ClosureMenuItem(title: choice.title) { run(action, choice) })
                }
            }
            menu.addItem(item)
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        menu.addItem(ClosureMenuItem(title: "在 Finder 中顯示") {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        })
        return menu
    }
}

extension ActionMenu {
    /// 只列指定動作的選單（拖到圖塊上時用）。只有一個動作時，直接列出它的選項。
    static func make(actions: [any ToteAction], for urls: [URL],
                     run: @escaping (any ToteAction, ActionChoice?) -> Void) -> NSMenu {
        let menu = NSMenu()
        if actions.count == 1, let action = actions.first {
            let header = NSMenuItem(title: action.name, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for choice in action.choices(for: urls) {
                menu.addItem(ClosureMenuItem(title: choice.title) { run(action, choice) })
            }
            return menu
        }
        for action in actions {
            let item = ClosureMenuItem(title: action.name) { run(action, nil) }
            item.image = NSImage(systemSymbolName: action.icon, accessibilityDescription: nil)
            let choices = action.choices(for: urls)
            if !choices.isEmpty {
                item.action = nil
                item.submenu = NSMenu()
                for choice in choices {
                    item.submenu?.addItem(ClosureMenuItem(title: choice.title) { run(action, choice) })
                }
            }
            menu.addItem(item)
        }
        return menu
    }
}

/// 用閉包當動作的選單項目
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(invoke), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func invoke() { handler() }
}
