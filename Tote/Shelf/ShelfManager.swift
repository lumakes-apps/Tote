import AppKit
import Observation
import os

/// 管理所有暫存框，並處理放入、框與框之間移動、拖出。
@MainActor
@Observable
final class ShelfManager {
    private(set) var controllers: [ShelfPanelController] = []
    @ObservationIgnored private let logger = Logger(subsystem: "com.lumakes.tote", category: "Drop")
    let history: ShelfHistory

    /// `history` 可以換成獨立的儲存位置（測試用，避免動到真正的「最近關閉」）
    init(history: ShelfHistory = ShelfHistory()) {
        self.history = history
    }

    /// 目前從暫存框拖出去的項目，用來分辨「移到另一個框」和「拖到外面」
    @ObservationIgnored private var activeDrag: (shelf: Shelf, itemIDs: Set<UUID>)?
    @ObservationIgnored private var activeDragLandedInShelf = false

    /// 搖晃或選單要一個框。已經有空框（沒東西也沒在存檔）就把它移到游標旁，不另開新的，
    /// 避免一次搖太久跑出好幾個空框。
    func newShelf(at point: NSPoint) {
        if let empty = controllers.first(where: { $0.shelf.items.isEmpty && $0.shelf.pending == 0 }) {
            empty.show(near: point)
            summoned.insert(ObjectIdentifier(empty.shelf))
            return
        }
        let number = (controllers.map(\.shelf.number).max() ?? 0) + 1
        let controller = ShelfPanelController(shelf: Shelf(number: number), manager: self)
        controllers.append(controller)
        controller.show(near: point)
        summoned.insert(ObjectIdentifier(controller.shelf))
    }

    /// 這次拖曳中搖出來的框
    @ObservationIgnored private var summoned: Set<ObjectIdentifier> = []

    /// 搖出框之後的那次拖曳結束了：檔案沒有放進框（拉開後在別處放開、或按 Esc 取消拖曳）就當作取消，空框收掉。
    /// 放下的檔案可能還在存檔（瀏覽器的圖片），稍等一下再檢查
    func shakeDragEnded() {
        let shelves = summoned
        summoned.removeAll()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            for controller in self.controllers where shelves.contains(ObjectIdentifier(controller.shelf)) {
                let shelf = controller.shelf
                if shelf.items.isEmpty && shelf.pending == 0 { self.close(shelf) }
            }
        }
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
    /// 有東西放進 `target`。回傳是否接受。
    /// `received` 在東西真的進到框裡之後呼叫（瀏覽器圖片要等下載完），帶著這些項目的 ID。
    ///
    /// `fromShelfDrag`：這次拖曳是不是從 Tote 的暫存框拖出來的（由系統的 draggingSource 判斷）。
    /// 不能只看自己記的 activeDrag：拖曳途中來源框被拆掉時收不到「拖曳結束」，activeDrag 會一直留著，
    /// 之後外部拖進來的檔案就會被誤當成「從框裡移過來」而什麼都沒加。
    @discardableResult
    func receive(_ pasteboard: NSPasteboard, into target: Shelf, fromShelfDrag: Bool,
                 allowSameShelf: Bool = false, received: ((Set<UUID>) -> Void)? = nil) -> Bool {
        if !fromShelfDrag, activeDrag != nil {
            logger.notice("清掉沒正常結束的拖曳狀態")
            activeDrag = nil
            activeDragLandedInShelf = false
        }
        logger.info("receive types=\((pasteboard.types ?? []).map(\.rawValue).joined(separator: ","), privacy: .public) internal=\(fromShelfDrag, privacy: .public)")
        if fromShelfDrag, let drag = activeDrag {
            activeDragLandedInShelf = true
            // 從同一個框拖過來：一般放下什麼都不做；拖到圖塊上則直接處理這些項目
            if drag.shelf === target {
                guard allowSameShelf else { return false }
                received?(drag.itemIDs)
                return true
            }
            // 從別的框拖過來：移動，不新增
            let moving = drag.shelf.items.filter { drag.itemIDs.contains($0.id) }
            drag.shelf.items.removeAll { drag.itemIDs.contains($0.id) }
            target.items.append(contentsOf: moving)
            received?(Set(moving.map(\.id)))
            return true
        }
        let payload = DropPayload(pasteboard)
        if !payload.fileURLs.isEmpty {
            // 先加再通知：寫成 received?(add(...)) 的話，received 是 nil 時連 add 都不會執行
            let ids = add(payload.fileURLs, to: target)
            received?(ids)
            return true
        }
        guard !payload.isEmpty else {
            logger.notice("拖進來的內容沒有可以收的東西")
            return false
        }
        // 瀏覽器的圖片、網址：要等存成檔案才放進框
        target.pending += 1
        Task {
            let urls = await payload.resolve()
            target.pending -= 1
            if urls.isEmpty {
                self.logger.error("瀏覽器圖片／網址存檔失敗")
                NSSound.beep()
            } else {
                let ids = self.add(urls, to: target)
                received?(ids)
            }
        }
        return true
    }

    /// 加進框裡（已經在的不重複加），回傳這些網址對應的項目 ID
    @discardableResult
    private func add(_ urls: [URL], to shelf: Shelf) -> Set<UUID> {
        let existing = Set(shelf.items.map(\.url))
        var seen = Set<URL>()
        let new = urls.filter { !existing.contains($0) && seen.insert($0).inserted }.map { ShelfItem(url: $0) }
        shelf.items.append(contentsOf: new)
        let wanted = Set(urls)
        return Set(shelf.items.filter { wanted.contains($0.url) }.map(\.id))
    }

    /// 檔案拖到動作列的圖塊上：先放進框裡，再執行那個圖塊的動作。
    /// 需要選擇的（例如轉成哪種格式、「更多」「傳送」）在放下的位置跳出選單。
    func drop(_ pasteboard: NSPasteboard, onTile tile: TileTarget, in shelf: Shelf, fromShelfDrag: Bool = false,
              showMenu: @escaping (NSMenu) -> Void) -> Bool {
        receive(pasteboard, into: shelf, fromShelfDrag: fromShelfDrag, allowSameShelf: true) { [weak self, weak shelf] ids in
            guard let self, let shelf else { return }
            let urls = shelf.items.filter { ids.contains($0.id) }.map(\.url)
            let actions = tile.actionIDs
                .compactMap { id in ActionRegistry.all.first { $0.id == id } }
                .filter { $0.accepts(urls) && $0.isAvailable }
            guard !actions.isEmpty else {
                NSSound.beep()
                // 拖到缺工具的圖塊上：說是缺了什麼
                let unavailable = tile.actionIDs
                    .compactMap { id in ActionRegistry.all.first { $0.id == id } }
                    .first { $0.accepts(urls) }
                shelf.show(notice: unavailable.map { "\($0.shortName)：\(ExternalTools.unavailableReason(for: $0))" }
                    ?? "這個動作不適用這些檔案")
                return
            }
            if actions.count == 1, actions[0].choices(for: urls).isEmpty {
                self.run(actions[0], choice: nil, on: ids, in: shelf)
                return
            }
            let menu = ActionMenu.make(actions: actions, for: urls) { [weak self, weak shelf] action, choice in
                guard let self, let shelf else { return }
                self.run(action, choice: choice, on: ids, in: shelf)
            }
            showMenu(menu)
        }
    }

    // MARK: 動作

    /// 打開設定視窗（由 AppDelegate 接上）
    @ObservationIgnored var showSettings: () -> Void = {}

    /// 打開設定的「外部工具」頁
    func showTools() {
        SettingsRouter.shared.page = .tools
        logger.notice("show tools settings")
        // 從選單項目叫的話，等選單收完再開視窗，不然觸發「設定…」會被吃掉
        DispatchQueue.main.async { [showSettings] in showSettings() }
    }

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
                if action.selectsInputsAfterRun { shelf.selection = itemIDs }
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
