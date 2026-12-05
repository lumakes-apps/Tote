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

    var showsNumbers: Bool { controllers.count > 1 }

    func newShelf(at point: NSPoint) {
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

    /// 有檔案放進 `target`。回傳是否接受。
    func drop(_ urls: [URL], into target: Shelf) -> Bool {
        if let drag = activeDrag {
            // 從自己的框拖過來：移動，不新增
            guard drag.shelf !== target else { return false }
            let moving = drag.shelf.items.filter { drag.itemIDs.contains($0.id) }
            drag.shelf.items.removeAll { drag.itemIDs.contains($0.id) }
            target.items.append(contentsOf: moving)
            activeDragLandedInShelf = true
            return true
        }
        let existing = Set(target.items.map(\.url))
        let added = urls.filter { $0.isFileURL && !existing.contains($0) }
        target.items.append(contentsOf: added.map { ShelfItem(url: $0) })
        return !added.isEmpty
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
