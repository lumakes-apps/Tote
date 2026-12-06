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
    var isExpanded = false
    /// 有東西正被拖到這個框上方
    var isTargeted = false
    /// 還在下載或等瀏覽器交出檔案的數量
    var pending = 0

    init(number: Int) {
        self.number = number
    }
}
