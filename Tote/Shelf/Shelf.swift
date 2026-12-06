import Foundation
import CoreGraphics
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
    /// 正在執行的動作（顯示進度、可以取消）
    var jobs: [ShelfJob] = []
    /// 動作列圖塊的位置（NSHostingView 座標，左上角為原點），拖曳放下時用來判斷落在哪個圖塊
    @ObservationIgnored var tileTargets: [String: TileTarget] = [:]
    /// 拖曳中游標正在哪個圖塊上（畫面高亮用）
    var dropTile: String?

    /// 短暫顯示的提示（例如「已複製 120 字」）
    private(set) var notice: String?
    @ObservationIgnored private var noticeToken = UUID()

    func show(notice text: String) {
        notice = text
        let token = UUID()
        noticeToken = token
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard let self, self.noticeToken == token else { return }
            self.notice = nil
        }
    }

    /// 動作要處理的項目：有選取就是選取的，沒有就是全部
    var targetIDs: Set<UUID> {
        let selected = selection.intersection(items.map(\.id))
        return selected.isEmpty ? Set(items.map(\.id)) : selected
    }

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

/// 暫存框裡正在執行的一個動作
@MainActor
@Observable
final class ShelfJob: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    /// nil 表示還不知道進度（顯示成跑馬燈）
    var fraction: Double?
    @ObservationIgnored var task: Task<Void, Never>?

    init(title: String, icon: String) {
        self.title = title
        self.icon = icon
    }

    func cancel() {
        task?.cancel()
    }
}

/// 動作列上可以接收拖放的一個圖塊
struct TileTarget {
    var frame: CGRect = .zero
    /// 這個圖塊代表的動作（單一動作一個；「更多」「傳送」是多個）
    var actionIDs: [String] = []
}
