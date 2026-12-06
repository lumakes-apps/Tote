import AppKit
import Foundation

/// 上傳到雲端的整個流程：準備檔案（需要時壓縮）→ 上傳 → 產生連結 → 照設定的格式複製或存成 CSV
enum CloudUpload {
    /// 第一版不做分段上傳，單一檔案上限 100 MB
    static let maxBytes: Int64 = 100 * 1024 * 1024

    enum Multiple: String, CaseIterable {
        case separate, zip
        var title: String {
            switch self {
            case .separate: "分別上傳（每個檔案一個連結）"
            case .zip: "壓縮成一個 ZIP（只有一個連結）"
            }
        }
    }

    enum Format: String, CaseIterable {
        case lines, named, markdown, table, csv
        var title: String {
            switch self {
            case .lines: "一行一個連結"
            case .named: "檔名＋連結"
            case .markdown: "Markdown（可貼進 Notion、GitHub）"
            case .table: "表格（貼進試算表會分成三欄）"
            case .csv: "CSV 檔（放進暫存框）"
            }
        }
    }

    struct Link: Sendable {
        let name: String
        let url: URL
        let size: Int64
    }

    // MARK: 流程

    static func run(_ inputs: [URL], profile: CloudProfile, multiple: Multiple, format: Format,
                    context: ActionContext) async throws -> [URL] {
        let client = try S3Client.make(for: profile)
        let files = try await prepare(inputs, multiple: multiple)

        // 第一版不支援大檔案：先全部檢查，不要傳到一半才失敗
        for file in files where file.fileSize > maxBytes {
            throw ActionError.message("「\(file.lastPathComponent)」超過 100 MB，目前還不支援上傳這麼大的檔案。")
        }

        let total = max(files.reduce(0) { $0 + $1.fileSize }, 1)
        var done: Int64 = 0
        var links: [Link] = []
        for file in files {
            try Task.checkCancellation()
            let key = objectKey(for: file.lastPathComponent, prefix: profile.normalizedPrefix)
            let size = file.fileSize
            let start = Double(done), weight = Double(size), all = Double(total)
            try await client.upload(file, key: key) { fraction in
                context.report((start + weight * fraction) / all)
            }
            done += size
            links.append(Link(name: file.lastPathComponent, url: client.shareLink(key), size: size))
        }

        if format == .csv {
            let folder = try Inbox.newFolder()
            let csvFile = folder.appending(path: "連結-\(timestamp()).csv")
            // 加 BOM，Excel 打開中文才不會亂碼
            try Data(("\u{FEFF}" + csv(links)).utf8).write(to: csvFile)
            context.notify("已上傳 \(links.count) 個檔案，連結表放進暫存框")
            return [csvFile]
        }
        let text = render(links, format: format)
        await MainActor.run {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        context.notify(links.count == 1 ? "已複製連結" : "已複製 \(links.count) 個連結")
        return []
    }

    /// 要上傳的檔案：選了壓縮就全部包成一個 ZIP；資料夾不能直接上傳，各自壓成 ZIP
    static func prepare(_ inputs: [URL], multiple: Multiple) async throws -> [URL] {
        if multiple == .zip, inputs.count > 1 {
            let name = "Tote-\(timestamp())"
            let staging = try Inbox.newFolder().appending(path: name)
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            for input in inputs {
                // APFS 上複製是建立副本參照，不會真的多佔空間
                try FileManager.default.copyItem(at: input, to: staging.appending(path: input.lastPathComponent))
            }
            return [try await zip(staging)]
        }
        var files: [URL] = []
        for input in inputs {
            let isFolder = (try? input.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            files.append(isFolder ? try await zip(input) : input)
        }
        return files
    }

    /// 用系統的 ditto 壓縮（和 Finder「壓縮」一樣，中文檔名不會亂碼）
    private static func zip(_ item: URL) async throws -> URL {
        let output = try Inbox.newFolder().appending(path: "\(item.lastPathComponent).zip")
        _ = try await ChildProcess.run(URL(fileURLWithPath: "/usr/bin/ditto"),
                                       arguments: ["-c", "-k", "--sequesterRsrc", "--keepParent", item.path, output.path])
        return output
    }

    // MARK: 命名、格式

    /// 物件路徑：前綴 + 隨機代碼 + 原檔名。同名檔案不會互相蓋掉，別人也猜不到其他檔案的網址
    static func objectKey(for filename: String, prefix: String) -> String {
        let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")
        let code = String((0..<8).map { _ in alphabet.randomElement()! })
        return "\(prefix)\(code)/\(filename)"
    }

    static func render(_ links: [Link], format: Format) -> String {
        switch format {
        case .lines:
            return links.map(\.url.absoluteString).joined(separator: "\n")
        case .named:
            return links.map { "\($0.name)：\($0.url.absoluteString)" }.joined(separator: "\n")
        case .markdown:
            let escaped = { (name: String) in name.replacingOccurrences(of: "]", with: "\\]") }
            return links.count == 1
                ? "[\(escaped(links[0].name))](\(links[0].url.absoluteString))"
                : links.map { "- [\(escaped($0.name))](\($0.url.absoluteString))" }.joined(separator: "\n")
        case .table:
            // Tab 分隔：貼進 Google 試算表、Excel、Numbers 會自動分欄
            let rows = links.map { [$0.name, $0.url.absoluteString, sizeText($0.size)].joined(separator: "\t") }
            return (["檔名\t連結\t大小"] + rows).joined(separator: "\n")
        case .csv:
            return csv(links)
        }
    }

    static func csv(_ links: [Link]) -> String {
        let quote = { (field: String) in "\"\(field.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        let rows = links.map { [quote($0.name), quote($0.url.absoluteString), quote(sizeText($0.size))].joined(separator: ",") }
        return (["檔名,連結,大小"] + rows).joined(separator: "\r\n") + "\r\n"
    }

    private static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
