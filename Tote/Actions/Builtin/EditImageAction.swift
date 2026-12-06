import AppKit
import CoreServices
import UniformTypeIdentifiers

/// 用別的 App 編輯圖片：Photoshop、Affinity、Pixelmator Pro、Shottr、預覽程式…
///
/// 不寫死清單：問系統哪些 App 登記自己能「編輯」圖片（Launch Services 的編輯者角色），
/// 之後裝了新的編輯器就會自動出現。App 開不了的格式（例如 Shottr 不認 HEIC）先轉成 PNG 副本再開。
struct EditImageAction: ToteAction {
    let id = "image.edit"
    let name = "編輯圖片"
    let shortName = "編輯"
    let summary = "用你裝的圖片編輯器打開，例如 Photoshop、Affinity、Pixelmator Pro、Shottr、預覽程式。編輯器開不了的格式會先轉成 PNG 副本。"
    let icon = "pencil-simple-line"
    let acceptedTypes: [UTType] = [.image]

    struct Editor: Sendable, Hashable {
        let bundleID: String
        let name: String
        let url: URL
    }

    /// 有登記成圖片編輯器、但不是拿來修圖的 App
    static let excluded: Set<String> = [
        "com.apple.QuickTimePlayerX", "com.apple.ColorSyncUtility", "com.lumakes.tote",
    ]

    /// 選單上排前面的（其餘照名稱排）
    static let preferred = [
        "com.adobe.Photoshop", "com.canva.affinity", "com.seriflabs.affinityphoto2", "com.seriflabs.affinityphoto",
        "com.pixelmatorteam.pixelmator.x", "com.pixelmatorteam.photomator", "cc.ffitch.shottr", "com.apple.Preview",
    ]

    static let askEveryTime = "ask"

    // MARK: 找編輯器

    private static func editorIDs(for type: UTType) -> Set<String> {
        let ids = LSCopyAllRoleHandlersForContentType(type.identifier as CFString, .editor)?.takeRetainedValue() as? [String]
        return Set(ids ?? [])
    }

    /// 能處理這些檔案的編輯器：檔案的格式 App 能直接編輯，或 App 能編輯 PNG（先轉 PNG 副本）。
    /// 沒給檔案時列出所有能編輯 PNG 的（設定頁用）
    static func editors(for urls: [URL]) -> [Editor] {
        let pngEditors = editorIDs(for: .png)
        var candidates = pngEditors
        for url in urls {
            if let type = url.contentType { candidates.formUnion(editorIDs(for: type)) }
        }
        var seen = Set<String>()
        let editors = candidates.subtracting(excluded).compactMap { id -> Editor? in
            guard let url = ExternalTools.appURL(bundleID: id) else { return nil }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            // 同一個 App 裝了兩份（例如 /Applications 和下載資料夾）只列一次
            guard seen.insert(name).inserted else { return nil }
            return Editor(bundleID: id, name: name, url: url)
        }
        return editors.sorted { a, b in
            let ra = preferred.firstIndex(of: a.bundleID) ?? .max, rb = preferred.firstIndex(of: b.bundleID) ?? .max
            return ra != rb ? ra < rb : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// 設定裡選的「點一下直接用」的編輯器（還裝著才算）
    private func defaultEditor(among editors: [Editor]) -> Editor? {
        let id = ActionSettingsStore.options(for: self).string("defaultApp") ?? Self.askEveryTime
        return editors.first { $0.bundleID == id }
    }

    // MARK: 設定、選項

    var settings: [ActionSetting] {
        let options = [ActionChoice(id: Self.askEveryTime, title: "每次選擇")]
            + Self.editors(for: []).map { ActionChoice(id: $0.bundleID, title: $0.name) }
        return [ActionSetting(key: "defaultApp", title: "點一下直接用", kind: .picker(options),
                              defaultValue: .string(Self.askEveryTime))]
    }

    var isAvailable: Bool { !Self.editors(for: []).isEmpty }

    var statusMessage: String? {
        let names = Self.editors(for: []).map(\.name)
        return names.isEmpty ? "找不到圖片編輯器" : "找到：\(names.joined(separator: "、"))"
    }

    /// 有設定預設編輯器就直接開；否則列出所有編輯器讓你挑
    func choices(for inputs: [URL]) -> [ActionChoice] {
        let editors = Self.editors(for: inputs)
        if defaultEditor(among: editors) != nil { return [] }
        return editors.map { ActionChoice(id: $0.bundleID, title: $0.name) }
    }

    // MARK: 執行

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        let editors = Self.editors(for: inputs)
        guard let editor = choice.flatMap({ c in editors.first { $0.bundleID == c.id } }) ?? defaultEditor(among: editors)
        else { throw ActionError.message("找不到圖片編輯器。") }
        let prepared = try prepare(inputs, for: editor.url)
        try await NSWorkspace.shared.open(prepared.toOpen, withApplicationAt: editor.url,
                                          configuration: NSWorkspace.OpenConfiguration())
        return prepared.converted
    }

    /// 決定要開哪些檔案：App 能開的用原檔，其他轉成 PNG 副本（副本也回傳，放回暫存框）
    func prepare(_ inputs: [URL], for app: URL) throws -> (toOpen: [URL], converted: [URL]) {
        var toOpen: [URL] = []
        var converted: [URL] = []
        var folder: URL?
        for input in inputs {
            if let type = input.contentType,
               NSWorkspace.shared.urlsForApplications(toOpen: type).contains(where: { $0.standardizedFileURL == app.standardizedFileURL }) {
                toOpen.append(input)
                continue
            }
            if folder == nil { folder = try Inbox.newFolder() }
            let copy = folder!.appending(path: "\(input.deletingPathExtension().lastPathComponent).png")
            try ConvertImageAction.convert(input, to: copy, type: .png, quality: 1)
            toOpen.append(copy)
            converted.append(copy)
        }
        return (toOpen, converted)
    }
}
