import AppKit
import Observation

/// 管理所有暫存框，並處理放入、框與框之間移動、拖出。
@MainActor
@Observable
final class ShelfManager {
    private(set) var controllers: [ShelfPanelController] = []

    /// 目前從暫存框拖出去的項目，用來分辨「移到另一個框」和「拖到外面」
    @ObservationIgnored private var activeDrag: (shelf: Shelf, itemIDs: Set<UUID>)?
    @ObservationIgnored private var activeDragLandedInShelf = false

    /// 搖晃或選單要一個框。已經有空框（沒東西也沒在存檔）就把它移到游標旁，不另開新的，
    /// 避免一次搖太久跑出好幾個空框。
    func newShelf(at point: NSPoint) {
        if let empty = controllers.first(where: { $0.shelf.items.isEmpty && $0.shelf.pending == 0 }) {
            empty.show(near: point)
            return
        }
        let number = (controllers.map(\.shelf.number).max() ?? 0) + 1
        let controller = ShelfPanelController(shelf: Shelf(number: number), manager: self)
        controllers.append(controller)
        controller.show(near: point)
    }

    func close(_ shelf: Shelf) {
        guard let index = controllers.firstIndex(where: { $0.shelf === shelf }) else { return }
        controllers.remove(at: index).close()
    }

    func closeAll() {
        controllers.forEach { $0.close() }
        controllers.removeAll()
    }

    /// 有東西放進 `target`。回傳是否接受。
    func receive(_ pasteboard: NSPasteboard, into target: Shelf) -> Bool {
        if let drag = activeDrag {
            // 從自己的框拖過來：移動，不新增
            guard drag.shelf !== target else { return false }
            let moving = drag.shelf.items.filter { drag.itemIDs.contains($0.id) }
            drag.shelf.items.removeAll { drag.itemIDs.contains($0.id) }
            target.items.append(contentsOf: moving)
            activeDragLandedInShelf = true
            return true
        }
        let payload = DropPayload(pasteboard)
        if !payload.fileURLs.isEmpty {
            add(payload.fileURLs, to: target)
            return true
        }
        guard !payload.isEmpty else { return false }
        // 瀏覽器的圖片、網址：要等存成檔案才放進框
        target.pending += 1
        Task {
            let urls = await payload.resolve()
            target.pending -= 1
            if urls.isEmpty { NSSound.beep() } else { add(urls, to: target) }
        }
        return true
    }

    private func add(_ urls: [URL], to shelf: Shelf) {
        let existing = Set(shelf.items.map(\.url))
        shelf.items.append(contentsOf: urls.filter { !existing.contains($0) }.map { ShelfItem(url: $0) })
    }

    // MARK: 動作

    func actionMenu(for itemIDs: Set<UUID>, in shelf: Shelf) -> NSMenu? {
        let urls = shelf.items.filter { itemIDs.contains($0.id) }.map(\.url)
        return ActionMenu.make(for: urls) { [weak self, weak shelf] action, choice in
            guard let self, let shelf else { return }
            self.run(action, choice: choice, on: itemIDs, in: shelf)
        }
    }

    /// 在背景執行動作，產生的新檔案放在原本項目的後面
    func run(_ action: any ToteAction, choice: ActionChoice?, on itemIDs: Set<UUID>, in shelf: Shelf) {
        let inputs = shelf.items.filter { itemIDs.contains($0.id) }.map(\.url)
        guard !inputs.isEmpty else { return }
        let options = ActionSettingsStore.options(for: action)
        shelf.pending += 1
        Task {
            defer { shelf.pending -= 1 }
            do {
                let outputs = try await Task.detached(priority: .userInitiated) {
                    try await action.run(inputs, choice: choice, options: options)
                }.value
                insert(outputs, after: itemIDs, in: shelf)
            } catch {
                NSSound.beep()
                let alert = NSAlert(error: error)
                alert.messageText = "\(action.name)失敗"
                alert.informativeText = error.localizedDescription
                NSApp.activate()
                alert.runModal()
            }
        }
    }

    private func insert(_ urls: [URL], after itemIDs: Set<UUID>, in shelf: Shelf) {
        let existing = Set(shelf.items.map(\.url))
        let new = urls.filter { !existing.contains($0) }.map { ShelfItem(url: $0) }
        let index = shelf.items.lastIndex { itemIDs.contains($0.id) }.map { $0 + 1 } ?? shelf.items.endIndex
        shelf.items.insert(contentsOf: new, at: index)
    }

    func dragBegan(from shelf: Shelf, itemIDs: Set<UUID>) {
        activeDrag = (shelf, itemIDs)
        activeDragLandedInShelf = false
    }

    func dragEnded(operation: NSDragOperation) {
        defer {
            activeDrag = nil
            activeDragLandedInShelf = false
        }
        guard let drag = activeDrag else { return }
        // 拖到外面時預設保留；按住 ⌥ 才從框裡移除（原檔不受影響）
        if !activeDragLandedInShelf, !operation.isEmpty, NSEvent.modifierFlags.contains(.option) {
            drag.shelf.items.removeAll { drag.itemIDs.contains($0.id) }
        }
        // 等拖曳結束才關空框，避免拖曳來源的 view 在拖曳途中被拆掉
        if drag.shelf.items.isEmpty { close(drag.shelf) }
    }
}
