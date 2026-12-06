import SwiftUI

@main
struct ToteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Tote", systemImage: "handbag") {
            Button("新增暫存框") { appDelegate.shelves.newShelf(at: NSEvent.mouseLocation) }
            Button("全部關閉") { appDelegate.shelves.closeAll() }
            Divider()
            Button("設定…") { appDelegate.showSettings() }
                .keyboardShortcut(",")
            Divider()
            Button("結束 Tote") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let shelves = ShelfManager()
    private var monitor: DragShakeMonitor?

    func applicationDidFinishLaunching(_ notification: Notification) {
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

    // MARK: 設定視窗

    /// 自己管理設定視窗，不用 SwiftUI 的 Settings 場景：
    /// 那個只能從 SwiftUI 的 openSettings 開，AppKit 這邊（重新打開 App 時）叫不到
    private var settingsWindow: NSWindow?

    func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = "Tote 設定"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        // 沒有 Dock 圖示的 App 要先叫到前面，視窗才不會開在其他視窗後面
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
