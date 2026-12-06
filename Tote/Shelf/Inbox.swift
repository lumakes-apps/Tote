import AppKit
import UniformTypeIdentifiers

/// 把不是現成檔案的東西（瀏覽器的檔案承諾、圖片資料、網址）存成真的檔案。
/// 存成實體檔案後，拖出到 Finder、瀏覽器上傳欄位、其他 App 都能用。
enum Inbox {
    static var root: URL {
        URL.applicationSupportDirectory.appending(path: "Tote/Inbox", directoryHint: .isDirectory)
    }

    /// 每次收檔開一個獨立資料夾：可以保留原始檔名，又不會撞名
    static func newFolder() throws -> URL {
        let folder = root.appending(path: shortID(), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func shortID() -> String {
        String(UUID().uuidString.prefix(8)).lowercased()
    }

    /// 刪掉建立超過 `days` 天的收檔資料夾，但還在暫存框裡的檔案所在的資料夾不刪。
    /// 回傳刪掉的資料夾數量。
    @discardableResult
    static func cleanUp(olderThan days: Int, keeping inUse: [URL], root: URL = root, now: Date = .now) -> Int {
        guard days > 0,
              let folders = try? FileManager.default.contentsOfDirectory(
                  at: root, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles])
        else { return 0 }
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let usedPaths = inUse.map { $0.standardizedFileURL.path }
        var removed = 0
        for folder in folders {
            guard let created = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  created < cutoff else { continue }
            let prefix = folder.standardizedFileURL.path + "/"
            guard !usedPaths.contains(where: { $0.hasPrefix(prefix) }) else { continue }
            if (try? FileManager.default.removeItem(at: folder)) != nil { removed += 1 }
        }
        return removed
    }

    /// Inbox 目前佔用的空間（位元組）
    static func size(root: URL = root) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            total += Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
        return total
    }

    /// 剪貼簿裡的圖片資料存成 PNG
    static func saveImage(_ data: Data, type: NSPasteboard.PasteboardType) throws -> URL {
        let png: Data
        if type == .png {
            png = data
        } else {
            guard let rep = NSBitmapImageRep(data: data),
                  let converted = rep.representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            png = converted
        }
        let url = try newFolder().appending(path: "image-\(shortID()).png")
        try png.write(to: url)
        return url
    }

    /// 下載網址指向的檔案（含 data: 網址）。一般網頁則存成 .webloc 捷徑。
    static func fetch(_ web: URL) async throws -> URL {
        let (temporary, response) = try await URLSession.shared.download(from: web)
        let mime = response.mimeType ?? ""
        if mime == "text/html" {
            try? FileManager.default.removeItem(at: temporary)
            return try writeWebloc(web)
        }
        let url = try newFolder().appending(path: fileName(for: web, response: response, mime: mime))
        try FileManager.default.moveItem(at: temporary, to: url)
        return url
    }

    private static func fileName(for web: URL, response: URLResponse, mime: String) -> String {
        var name = web.scheme == "data" ? "" : (response.suggestedFilename ?? "")
        if name.isEmpty || name == "Unknown" {
            name = (mime.hasPrefix("image/") ? "image-" : "file-") + shortID()
        }
        if (name as NSString).pathExtension.isEmpty,
           let ext = UTType(mimeType: mime)?.preferredFilenameExtension {
            name += ".\(ext)"
        }
        return name
    }

    private static func writeWebloc(_ web: URL) throws -> URL {
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["URL": web.absoluteString], format: .xml, options: 0
        )
        let url = try newFolder().appending(path: "\(web.host() ?? "link").webloc")
        try data.write(to: url)
        return url
    }
}
