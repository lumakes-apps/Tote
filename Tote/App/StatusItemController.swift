import AppKit
import os

/// 選單列上常駐的手提袋圖示。直接用 AppKit 的 NSStatusItem（不用 SwiftUI 的 MenuBarExtra），
/// 才能明確設定：一定顯示、不允許被拖出選單列移除、記住使用者排的位置。
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let logger = Logger(subsystem: "com.lumakes.tote", category: "StatusItem")
    private let shelves: ShelfManager
    private let openSettings: () -> Void

    init(shelves: ShelfManager, openSettings: @escaping () -> Void) {
        self.shelves = shelves
        self.openSettings = openSettings
        super.init()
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
        menu.delegate = self
        item.menu = menu
    }

    /// 每次打開選單時重建：「最近關閉」的內容會變
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let shelves = shelves
        menu.addItem(ClosureMenuItem(title: "新增暫存框") { shelves.newShelf(at: NSEvent.mouseLocation) })

        let recent = NSMenuItem(title: "最近關閉", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        let entries = shelves.history.entries
        if entries.isEmpty {
            let empty = NSMenuItem(title: "沒有最近關閉的暫存框", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
        } else {
            for entry in entries {
                submenu.addItem(ClosureMenuItem(title: entry.title) {
                    if !shelves.reopen(entry.id, at: NSEvent.mouseLocation) { NSSound.beep() }
                })
            }
            submenu.addItem(.separator())
            submenu.addItem(ClosureMenuItem(title: "清除記錄") { shelves.history.clear() })
        }
        recent.submenu = submenu
        menu.addItem(recent)

        let closeAll = ClosureMenuItem(title: "全部關閉") { shelves.closeAll() }
        closeAll.isEnabled = !shelves.controllers.isEmpty
        if !closeAll.isEnabled { closeAll.target = nil; closeAll.action = nil }
        menu.addItem(closeAll)
        menu.addItem(.separator())
        let settings = ClosureMenuItem(title: "設定…", handler: openSettings)
        settings.keyEquivalent = ","
        menu.addItem(settings)
        let update = ClosureMenuItem(title: "檢查更新…") { Updater.shared.checkForUpdates() }
        if !Updater.shared.canCheckForUpdates { update.target = nil; update.action = nil; update.isEnabled = false }
        menu.addItem(update)
        menu.addItem(.separator())
        let quit = ClosureMenuItem(title: "結束 Tote") { NSApp.terminate(nil) }
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    /// 圖示目前在螢幕上的位置（排查被選單列管理工具藏起來的情況）
    func logPlacement() {
        guard let window = item.button?.window else {
            logger.notice("status item: no window")
            return
        }
        let visible = window.occlusionState.contains(.visible)
        logger.notice("status item frame=\(NSStringFromRect(window.frame), privacy: .public) visible=\(visible, privacy: .public)")
    }
}
