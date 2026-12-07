import SwiftUI

@main
struct ToteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // 選單列圖示由 AppDelegate 用 NSStatusItem 建立。
        // 設定視窗用 SwiftUI 標準的 Settings 場景：工具列、標題、捲動邊緣效果都由系統處理
        Settings {
            SettingsView(cleanInbox: { appDelegate.cleanInbox() })
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let shelves = ShelfManager()
    private var monitor: DragShakeMonitor?

    private var cleanupTimer: Timer?
    private var statusItem: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Preferences.registerDefaults()
        _ = Updater.shared
        shelves.showSettings = { [weak self] in self?.showSettings() }
        let statusItem = StatusItemController(shelves: shelves) { [weak self] in self?.showSettings() }
        self.statusItem = statusItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { statusItem.logPlacement() }
        cleanInbox()
        // 長時間開著也要定期清：每小時一次
        let timer = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.cleanInbox() }
        }
        RunLoop.main.add(timer, forMode: .common)
        cleanupTimer = timer

        #if DEBUG
        // -ToteDebugAppearance light|dark：截圖比較淺色／深色模式
        switch UserDefaults.standard.string(forKey: "ToteDebugAppearance") {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        // 開發用：啟動時直接開一個展開的暫存框，方便截圖檢查畫面
        // 用法：open Tote.app --args -ToteDebugShelf '("/path/a.png", "/path/b.pdf")'
        if let paths = UserDefaults.standard.stringArray(forKey: "ToteDebugShelf") {
            let shelf = shelves.openShelf(with: paths.map { URL(fileURLWithPath: $0) }, at: NSPoint(x: 400, y: 900), expanded: true)
            // -ToteDebugSelect YES：選取第一個檔案
            if UserDefaults.standard.bool(forKey: "ToteDebugSelect"), let first = shelf.items.first {
                shelf.select(first.id, extending: false)
            }
            // -ToteDebugDropTile image.compress：假裝檔案正拖在這個動作圖塊上
            if let tile = UserDefaults.standard.string(forKey: "ToteDebugDropTile") {
                shelf.dropTile = tile
            }
            // -ToteDebugCollapsed YES：收合（看數量徽章）
            if UserDefaults.standard.bool(forKey: "ToteDebugCollapsed") {
                shelf.isExpanded = false
            }
            // -ToteDebugKey YES：開成作用中的視窗
            if UserDefaults.standard.bool(forKey: "ToteDebugKey") {
                shelves.controllers.first { $0.shelf === shelf }?.focus()
            }
        }
        #endif

        let monitor = DragShakeMonitor(
            onShake: { [weak self] point in self?.shelves.newShelf(at: point) },
            onDragEnded: { [weak self] in self?.shelves.shakeDragEnded() }
        )
        monitor.start()
        self.monitor = monitor
    }

    /// App 已在執行時又被打開（Spotlight、Finder 雙擊）：Tote 沒有 Dock 圖示，
    /// 選單列圖示也可能被收起來，所以直接打開設定視窗當作入口
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    /// 依設定的保留天數清 Inbox，還在暫存框裡的檔案不刪
    @discardableResult
    func cleanInbox() -> Int {
        let days = UserDefaults.standard.integer(forKey: Preferences.inboxRetentionDays)
        // 還在暫存框裡、或還在「最近關閉」裡的檔案都不刪
        let inUse = shelves.controllers.flatMap { $0.shelf.items.map(\.url) } + shelves.history.referencedURLs
        return Inbox.cleanUp(olderThan: days, keeping: inUse)
    }

    // MARK: 設定視窗

    /// 打開 SwiftUI 的 Settings 場景。
    ///
    /// SwiftUI 只開放從 View 裡用 openSettings／SettingsLink 打開它，AppKit 這邊叫不到；
    /// 但 SwiftUI 會在 App 選單放一個「設定…」（⌘,）項目。Tote 沒有 Dock 圖示、選單看不到，
    /// 不過選單項目還在，觸發它就會走 SwiftUI 自己的流程打開設定視窗。
    func showSettings() {
        // 沒有 Dock 圖示的 App 要先叫到前面，視窗才不會開在其他視窗後面
        NSApp.activate()
        guard let item = Self.settingsMenuItem(in: NSApp.mainMenu),
              let menu = item.menu
        else {
            NSSound.beep()
            return
        }
        menu.performActionForItem(at: menu.index(of: item))
    }

    private static func settingsMenuItem(in menu: NSMenu?) -> NSMenuItem? {
        for item in menu?.items ?? [] {
            if item.keyEquivalent == ",", item.keyEquivalentModifierMask == .command, item.action != nil {
                return item
            }
            if let found = settingsMenuItem(in: item.submenu) { return found }
        }
        return nil
    }
}
