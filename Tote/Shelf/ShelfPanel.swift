import AppKit
import SwiftUI

/// 浮動的暫存框視窗：不搶焦點、出現在所有桌面與全螢幕 App 上方。
final class ShelfPanel: NSPanel {
    var onCancel: (() -> Void)?

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }

    // 可以成為 key 才收得到 Esc；nonactivatingPanel 不會因此把 App 叫到前面
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

@MainActor
final class ShelfPanelController {
    let shelf: Shelf
    private let panel = ShelfPanel()
    private unowned let manager: ShelfManager

    init(shelf: Shelf, manager: ShelfManager) {
        self.shelf = shelf
        self.manager = manager
        let root = ShelfView(shelf: shelf, manager: manager) { [weak self] size in
            self?.resize(to: size)
        }
        panel.contentView = NSHostingView(rootView: root)
        panel.onCancel = { [weak self] in self?.escape() }
    }

    /// 出現在游標右上方
    func show(near point: NSPoint) {
        let size = panel.contentView?.fittingSize ?? CGSize(width: 150, height: 170)
        let frame = NSRect(x: point.x + 24, y: point.y + 48 - size.height, width: size.width, height: size.height)
        panel.setFrame(clamped(frame, near: point), display: true)
        panel.orderFrontRegardless()
    }

    func close() {
        panel.orderOut(nil)
    }

    private func escape() {
        if shelf.isExpanded {
            shelf.isExpanded = false
        } else {
            manager.close(shelf)
        }
    }

    /// 內容大小改變時（展開／收合），維持左上角不動
    private func resize(to size: CGSize) {
        var frame = panel.frame
        frame.origin.y = frame.maxY - size.height
        frame.size = size
        panel.setFrame(clamped(frame, near: frame.origin), display: true)
        panel.invalidateShadow()
    }

    private func clamped(_ frame: NSRect, near point: NSPoint) -> NSRect {
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return frame }
        var f = frame
        f.origin.x = min(max(f.minX, visible.minX), visible.maxX - f.width)
        f.origin.y = min(max(f.minY, visible.minY), visible.maxY - f.height)
        return f
    }
}
