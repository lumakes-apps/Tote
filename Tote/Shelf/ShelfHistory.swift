import Foundation

/// 最近關閉的暫存框，可以從選單列重新打開。只記檔案路徑，存在 UserDefaults，重開 App 也還在。
struct ClosedShelf: Codable, Identifiable, Equatable {
    var id = UUID()
    let closedAt: Date
    let paths: [String]

    var urls: [URL] { paths.map { URL(fileURLWithPath: $0) } }

    /// 選單上的標題，例如「photo.png 等 3 個 · 5 分鐘前」
    var title: String {
        let names = urls.map(\.lastPathComponent)
        let head = names.first ?? "空的暫存框"
        let count = names.count > 1 ? " 等 \(names.count) 個" : ""
        let ago = closedAt.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
        return "\(head)\(count) · \(ago)"
    }
}

struct ShelfHistory {
    static let key = "shelf.history"
    static let limit = 8

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var entries: [ClosedShelf] {
        guard let data = defaults.data(forKey: Self.key),
              let entries = try? JSONDecoder().decode([ClosedShelf].self, from: data)
        else { return [] }
        return entries
    }

    func record(_ urls: [URL], at date: Date = .now) {
        guard !urls.isEmpty else { return }
        let entry = ClosedShelf(closedAt: date, paths: urls.map(\.path))
        save(Array(([entry] + entries).prefix(Self.limit)))
    }

    /// 取出一筆（從歷史移除），只回傳還存在的檔案
    func take(_ id: UUID) -> [URL] {
        var all = entries
        guard let index = all.firstIndex(where: { $0.id == id }) else { return [] }
        let entry = all.remove(at: index)
        save(all)
        return entry.urls.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
    }

    /// 歷史裡還參照到的檔案（Inbox 清理時不刪）
    var referencedURLs: [URL] {
        entries.flatMap(\.urls)
    }

    private func save(_ entries: [ClosedShelf]) {
        defaults.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }
}
