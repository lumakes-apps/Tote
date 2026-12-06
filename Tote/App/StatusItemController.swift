import AppKit
import os

/// 選單列上常駐的手提袋圖示。直接用 AppKit 的 NSStatusItem（不用 SwiftUI 的 MenuBarExtra），
/// 才能明確設定：一定顯示、不允許被拖出選單列移除、記住使用者排的位置。
@MainActor
final class StatusItemController {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let logger = Logger(subsystem: "com.lumakes.tote", category: "StatusItem")

    init(shelves: ShelfManager, openSettings: @escaping () -> Void) {
        item.autosaveName = "ToteStatusItem"
        item.behavior = []
        item.isVisible = true

        if let button = item.button {
            let image = NSImage(systemSymbolName: "handbag", accessibilityDescription: "Tote")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Tote"
        }

        let menu = NSMenu()
        menu.addItem(ClosureMenuItem(title: "新增暫存框") { shelves.newShelf(at: NSEvent.mouseLocation) })
        menu.addItem(ClosureMenuItem(title: "全部關閉") { shelves.closeAll() })
        menu.addItem(.separator())
        let settings = ClosureMenuItem(title: "設定…", handler: openSettings)
        settings.keyEquivalent = ","
        menu.addItem(settings)
        menu.addItem(.separator())
        let quit = ClosureMenuItem(title: "結束 Tote") { NSApp.terminate(nil) }
        quit.keyEquivalent = "q"
        menu.addItem(quit)
        item.menu = menu
    }

    /// 圖示目前在螢幕上的位置（除錯用：確認真的有顯示出來）
    func logPlacement() {
        guard let window = item.button?.window else {
            logger.notice("status item: no window")
            return
        }
        let visible = window.occlusionState.contains(.visible)
        let line = "frame=\(NSStringFromRect(window.frame)) visible=\(visible) isVisible=\(item.isVisible) screen=\(window.screen.map { NSStringFromRect($0.frame) } ?? "nil")"
        logger.notice("status item \(line, privacy: .public)")
    }
}
