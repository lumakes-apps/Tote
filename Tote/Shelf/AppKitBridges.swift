import AppKit
import QuickLookThumbnailing
import SwiftUI

// MARK: - 拖出檔案

/// 把檔案拖出暫存框。用 AppKit 的拖曳，才能明確只提供「複製」：
/// 若允許「移動」，拖到同一顆硬碟的 Finder 資料夾時，Finder 會把原檔搬走。
struct DragSource: NSViewRepresentable {
    let urls: [URL]
    let onBegin: () -> Void
    let onEnd: (NSDragOperation) -> Void
    var onClick: (() -> Void)?
    /// 右鍵（或 control 點擊）時顯示的選單
    var menu: (() -> NSMenu?)?

    func makeNSView(context: Context) -> DragSourceView { DragSourceView() }

    func updateNSView(_ view: DragSourceView, context: Context) {
        view.urls = urls
        view.onBegin = onBegin
        view.onEnd = onEnd
        view.onClick = onClick
        view.menuProvider = menu
    }
}

final class DragSourceView: NSView, NSDraggingSource {
    var urls: [URL] = []
    var onBegin: () -> Void = {}
    var onEnd: (NSDragOperation) -> Void = { _ in }
    var onClick: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?
    private var mouseDownEvent: NSEvent?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?()
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDownEvent else { return }
        let a = down.locationInWindow, b = event.locationInWindow
        guard hypot(b.x - a.x, b.y - a.y) > 4 else { return }
        mouseDownEvent = nil

        let items = urls.enumerated().map { index, url in
            // 檔案以 file URL 放進拖曳剪貼簿：Finder、瀏覽器檔案欄位、各種 App 都看得懂
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let offset = CGFloat(min(index, 4)) * 4
            item.setDraggingFrame(
                NSRect(x: bounds.midX - 28 + offset, y: bounds.midY - 28 - offset, width: 56, height: 56),
                contents: NSWorkspace.shared.icon(forFile: url.path)
            )
            return item
        }
        guard !items.isEmpty else { return }
        onBegin()
        beginDraggingSession(with: items, event: down, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        if mouseDownEvent != nil { onClick?() }
        mouseDownEvent = nil
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onEnd(operation)
    }
}

// MARK: - 移動視窗的把手

struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragHandleView { WindowDragHandleView() }
    func updateNSView(_ view: WindowDragHandleView, context: Context) {}
}

final class WindowDragHandleView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }
}

// MARK: - 縮圖

/// QuickLook 縮圖（圖片、PDF、影片都有真實預覽）；產生前先顯示檔案圖示
struct Thumbnail: View {
    let url: URL
    var size: CGFloat = 56
    @State private var image: NSImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Image(nsImage: image ?? NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .task(id: url) {
                await load()
                // 檔案被別的 App 改過（例如在 Shottr 編輯後存檔）就重畫縮圖
                for await _ in FileWatcher.changes(of: url) {
                    await load()
                }
            }
    }

    private func load() async {
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: size, height: size),
            scale: displayScale,
            representationTypes: .thumbnail
        )
        if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            image = rep.nsImage
        }
    }
}
