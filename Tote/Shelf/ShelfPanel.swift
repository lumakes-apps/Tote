import AppKit
import os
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
        // 不用系統的視窗陰影：系統依視窗不透明的範圍算陰影輪廓，玻璃邊緣的微光會讓它把四周透明的留白
        // 也算進去，陰影變成一圈比框還大的灰框（作用中時陰影更深更明顯）。玻璃自己會畫貼著形狀的陰影
        hasShadow = false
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
    /// 第二個參數：這次拖曳是不是從 Tote 的暫存框拖出來的
    var onDrop: (NSPasteboard, Bool) -> Bool = { _, _ in false }
    /// 動作列圖塊：給一個 SwiftUI 座標（左上角原點），回傳落在哪個圖塊
    var tileAt: (CGPoint) -> (id: String, target: TileTarget)? = { _ in nil }
    var onTileHover: (String?) -> Void = { _ in }
    var onTileDrop: (TileTarget, NSPasteboard, NSPoint, Bool) -> Bool = { _, _, _, _ in false }

    private let content: NSView

    init(content: NSView) {
        self.content = content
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

    /// 視窗座標換成 SwiftUI 的座標（NSHostingView 是翻轉座標，左上角為原點）
    private func tile(at windowPoint: NSPoint) -> (id: String, target: TileTarget)? {
        tileAt(content.convert(windowPoint, from: nil))
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard DropPayload.canAccept(sender.draggingPasteboard) else { return [] }
        onTargetChange(true)
        onTileHover(tile(at: sender.draggingLocation)?.id)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard DropPayload.canAccept(sender.draggingPasteboard) else { return [] }
        onTileHover(tile(at: sender.draggingLocation)?.id)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onTargetChange(false)
        onTileHover(nil)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onTargetChange(false)
        onTileHover(nil)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        // 拖曳來源是同一個 App 裡的 view 時，draggingSource 才拿得到；是暫存框的拖曳來源就是框裡的項目
        let fromShelf = sender.draggingSource is DragSourceView
        if let hit = tile(at: sender.draggingLocation) {
            return onTileDrop(hit.target, sender.draggingPasteboard, sender.draggingLocation, fromShelf)
        }
        return onDrop(sender.draggingPasteboard, fromShelf)
    }

    /// 在放下的位置跳出選單（等拖曳結束再跳，不然會卡住拖曳流程）
    func popUp(_ menu: NSMenu, at windowPoint: NSPoint) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            menu.popUp(positioning: nil, at: self.convert(windowPoint, from: nil), in: self)
        }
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
        dropView.onDrop = { [unowned manager] pasteboard, fromShelf in
            manager.receive(pasteboard, into: shelf, fromShelfDrag: fromShelf)
        }
        dropView.tileAt = { point in
            guard shelf.isExpanded else { return nil }
            return shelf.tileTargets.first { $0.value.frame.contains(point) }.map { ($0.key, $0.value) }
        }
        dropView.onTileHover = { id in if shelf.dropTile != id { shelf.dropTile = id } }
        dropView.onTileDrop = { [unowned manager, unowned dropView] tile, pasteboard, location, fromShelf in
            manager.drop(pasteboard, onTile: tile, in: shelf, fromShelfDrag: fromShelf) { menu in
                dropView.popUp(menu, at: location)
            }
        }
        panel.contentView = dropView
        panel.onCancel = { [weak self] in self?.escape() }
        panel.previewURLs = { shelf.previewURLs }
    }

    /// 出現在游標正下方、游標落在框的正中央：搖完框就已經在拖著的檔案底下，直接放開就放進去
    func show(near point: NSPoint) {
        let size = panel.contentView?.fittingSize ?? CGSize(width: 150, height: 170)
        let frame = NSRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
        panel.setFrame(clamped(frame, near: point), display: true)
        panel.orderFrontRegardless()
    }

    func close() {
        panel.orderOut(nil)
    }

    /// 讓暫存框成為作用中的視窗（開發時截圖比較作用中／非作用中的外觀用）
    func focus() {
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [panel] in
            Logger(subsystem: "com.lumakes.tote", category: "Debug")
                .notice("shelf panel isKey=\(panel.isKeyWindow, privacy: .public) appActive=\(NSApp.isActive, privacy: .public)")
        }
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
