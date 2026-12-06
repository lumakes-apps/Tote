import AppKit
import Quartz
import SwiftUI

/// 浮動的暫存框視窗：不搶焦點、出現在所有桌面與全螢幕 App 上方。
final class ShelfPanel: NSPanel {
    var onCancel: (() -> Void)?
    /// 按空白鍵時要預覽的檔案
    var previewURLs: () -> [URL] = { [] }
    private let quickLook = QuickLookSource()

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

    override func keyDown(with event: NSEvent) {
        if event.keyCode == KeyCode.space, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
            toggleQuickLook()
        } else {
            super.keyDown(with: event)
        }
    }

    // MARK: 快速查看（空白鍵）

    private func toggleQuickLook() {
        guard let panel = QLPreviewPanel.shared() else { return }
        if QLPreviewPanel.sharedPreviewPanelExists(), panel.isVisible {
            panel.orderOut(nil)
            return
        }
        quickLook.urls = previewURLs()
        guard !quickLook.urls.isEmpty else { return }
        // 暫存框不會讓 App 跑到前面；預覽面板要能收鍵盤（方向鍵切換、空白鍵關閉）得先把 App 叫到前面
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
    }

    // 預覽面板會沿著回應鏈找「誰來提供內容」，由這個視窗接手。
    // 這幾個是舊式的 Objective-C 介面，Swift 不知道它們一定在主執行緒被呼叫，所以明確宣告
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            panel.dataSource = quickLook
            panel.delegate = quickLook
        }
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            panel.dataSource = nil
            panel.delegate = nil
        }
    }
}

/// 整個暫存框的放下區。用 AppKit 接，才拿得到完整的拖曳剪貼簿
/// （檔案承諾、圖片資料、網址），SwiftUI 的 dropDestination 只給得出 URL。
final class ShelfDropView: NSView {
    var onTargetChange: (Bool) -> Void = { _ in }
    var onDrop: (NSPasteboard) -> Bool = { _ in false }

    init(content: NSView) {
        super.init(frame: .zero)
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        registerForDraggedTypes(Array(DropPayload.acceptedTypes))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard DropPayload.canAccept(sender.draggingPasteboard) else { return [] }
        onTargetChange(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        DropPayload.canAccept(sender.draggingPasteboard) ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onTargetChange(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onTargetChange(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDrop(sender.draggingPasteboard)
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
        let dropView = ShelfDropView(content: NSHostingView(rootView: root))
        dropView.onTargetChange = { shelf.isTargeted = $0 }
        dropView.onDrop = { [unowned manager] pasteboard in manager.receive(pasteboard, into: shelf) }
        panel.contentView = dropView
        panel.onCancel = { [weak self] in self?.escape() }
        panel.previewURLs = { shelf.previewURLs }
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
        if !shelf.selection.isEmpty {
            shelf.selection = []
        } else if shelf.isExpanded {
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
