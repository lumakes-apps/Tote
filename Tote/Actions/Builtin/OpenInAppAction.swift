import AppKit
import UniformTypeIdentifiers

/// 用別的 App 開啟來編輯（例如 Shottr 的標註編輯器）。
///
/// App 能直接開的格式就開原檔；開不了的（例如 Shottr 不認 HEIC）先轉成 PNG 副本放進暫存框，再開副本。
/// 要再接其他 App（預覽程式、Pixelmator…），在下面加一個 static 就好。
struct OpenInAppAction: ToteAction {
    let id: String
    let name: String
    let shortName: String
    let summary: String
    let icon: String
    let bundleID: String
    let appName: String
    /// App 自己能開的格式
    let nativeTypes: [UTType]
    /// 這些格式先轉成 PNG 副本再開
    let convertibleTypes: [UTType]

    var acceptedTypes: [UTType] { nativeTypes + convertibleTypes }

    static let shottr = OpenInAppAction(
        id: "edit.shottr", name: "用 Shottr 編輯", shortName: "Shottr",
        summary: "在 Shottr 裡標註、打馬賽克、加文字。Shottr 開不了的格式（HEIC 等）會先轉成 PNG 副本。",
        icon: "pencil.and.scribble", bundleID: "cc.ffitch.shottr", appName: "Shottr",
        nativeTypes: [.png, .jpeg, .gif], convertibleTypes: [.image])

    private var appURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    var isAvailable: Bool { appURL != nil }

    var statusMessage: String? {
        appURL != nil ? "已找到 \(appName)" : "找不到 \(appName)，安裝後就會出現。"
    }

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        guard let app = appURL else { throw ActionError.message("找不到 \(appName)。") }
        let prepared = try prepare(inputs)
        // 沒有 Dock 圖示的 App 開別的 App 時，先讓自己退到後面，對方的視窗才會在最前面
        try await NSWorkspace.shared.open(prepared.toOpen, withApplicationAt: app,
                                          configuration: NSWorkspace.OpenConfiguration())
        return prepared.converted
    }

    /// 決定要開哪些檔案：App 能開的用原檔，其他轉成 PNG 副本（副本也回傳，放回暫存框）
    func prepare(_ inputs: [URL]) throws -> (toOpen: [URL], converted: [URL]) {
        var toOpen: [URL] = []
        var converted: [URL] = []
        var folder: URL?
        for input in inputs {
            if let type = input.contentType, nativeTypes.contains(where: { type.conforms(to: $0) }) {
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
