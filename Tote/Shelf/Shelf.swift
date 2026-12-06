import Foundation
import Observation

/// 暫存框裡的一個項目。只記錄原檔路徑，不複製檔案。
struct ShelfItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
}

@MainActor
@Observable
final class Shelf: Identifiable {
    let id = UUID()
    /// 顯示用的編號（暫存 1、暫存 2…）
    let number: Int
    var items: [ShelfItem] = []
    /// 展開時點選的項目（空白鍵預覽的對象）
    var selection: Set<UUID> = []
    var isExpanded = false
    /// 有東西正被拖到這個框上方
    var isTargeted = false
    /// 還在下載或等瀏覽器交出檔案的數量
    var pending = 0

    /// 空白鍵要預覽的檔案：有選取就預覽選取的，沒有就全部
    var previewURLs: [URL] {
        let selected = items.filter { selection.contains($0.id) }
        return (selected.isEmpty ? items : selected).map(\.url)
    }

    /// 點一下選取；按住 ⌘ 是加選或取消
    func select(_ id: UUID, extending: Bool) {
        if extending {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        } else {
            selection = [id]
        }
    }

    init(number: Int) {
        self.number = number
    }
}
