import AppKit
import Observation

/// 管理所有暫存框，並處理放入、框與框之間移動、拖出。
@MainActor
@Observable
final class ShelfManager {
    private(set) var controllers: [ShelfPanelController] = []
    let history = ShelfHistory()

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
        // 框關掉了，還在跑的動作也沒有地方放結果，一起取消
        shelf.jobs.forEach { $0.cancel() }
        history.record(shelf.items.map(\.url))
        controllers.remove(at: index).close()
    }

    func closeAll() {
        controllers.forEach { controller in
            controller.shelf.jobs.forEach { $0.cancel() }
            history.record(controller.shelf.items.map(\.url))
            controller.close()
        }
        controllers.removeAll()
    }

    /// 重新打開最近關閉的暫存框。檔案都不在了就不開。
    @discardableResult
    func reopen(_ id: UUID, at point: NSPoint) -> Bool {
        let urls = history.take(id)
        guard !urls.isEmpty else { return false }
        openShelf(with: urls, at: point)
        return true
    }

    /// 開一個已經放好檔案的暫存框
    @discardableResult
    func openShelf(with urls: [URL], at point: NSPoint, expanded: Bool = false) -> Shelf {
        let number = (controllers.map(\.shelf.number).max() ?? 0) + 1
        let shelf = Shelf(number: number)
        shelf.items = urls.map { ShelfItem(url: $0) }
        shelf.isExpanded = expanded
        let controller = ShelfPanelController(shelf: shelf, manager: self)
        controllers.append(controller)
        controller.show(near: point)
        return shelf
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

    /// 在背景執行動作，產生的新檔案放在原本項目的後面。框上會顯示進度，可以取消。
    func run(_ action: any ToteAction, choice: ActionChoice?, on itemIDs: Set<UUID>, in shelf: Shelf) {
        let inputs = shelf.items.filter { itemIDs.contains($0.id) }.map(\.url)
        guard !inputs.isEmpty else { return }
        let job = ShelfJob(title: choice.map { "\(action.name)：\($0.title)" } ?? action.name, icon: action.icon)
        let context = ActionContext(
            options: ActionSettingsStore.options(for: action),
            report: { fraction in Task { @MainActor in job.fraction = fraction } },
            notify: { [weak shelf] text in Task { @MainActor in shelf?.show(notice: text) } }
        )
        shelf.jobs.append(job)
        job.task = Task {
            defer { shelf.jobs.removeAll { $0 === job } }
            // 用獨立的背景工作跑，取消時一併傳下去
            let work = Task.detached(priority: .userInitiated) {
                try await action.run(inputs, choice: choice, context: context)
            }
            do {
                let outputs = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                insert(outputs, after: itemIDs, in: shelf)
            } catch is CancellationError {
                // 使用者取消，不用提示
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
