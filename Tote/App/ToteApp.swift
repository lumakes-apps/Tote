import SwiftUI

@main
struct ToteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Tote", systemImage: "tray") {
            Button("新增暫存框") { appDelegate.shelves.newShelf(at: NSEvent.mouseLocation) }
            Button("全部關閉") { appDelegate.shelves.closeAll() }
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
}
