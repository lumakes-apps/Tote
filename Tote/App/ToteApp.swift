import SwiftUI

@main
struct ToteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // 選單列圖示由 AppDelegate 用 NSStatusItem 建立；SwiftUI 這邊只需要一個空場景
        Settings { EmptyView() }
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

        let monitor = DragShakeMonitor { [weak self] point in
            self?.shelves.newShelf(at: point)
        }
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

    /// 自己管理設定視窗，不用 SwiftUI 的 Settings 場景：
    /// 那個只能從 SwiftUI 的 openSettings 開，AppKit 這邊（重新打開 App 時）叫不到
    private var settingsWindow: NSWindow?

    func showSettings() {
        if settingsWindow == nil {
            let root = SettingsView(cleanInbox: { [weak self] in self?.cleanInbox() ?? 0 })
            let window = NSWindow(contentViewController: NSHostingController(rootView: root))
            window.title = "Tote 設定"
            // 標準的設定視窗：有工具列（統一樣式），內容捲到標題列底下時系統會處理邊緣效果，
            // 不會和標題重疊
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.toolbar = NSToolbar(identifier: "Settings")
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        // 沒有 Dock 圖示的 App 要先叫到前面，視窗才不會開在其他視窗後面
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
