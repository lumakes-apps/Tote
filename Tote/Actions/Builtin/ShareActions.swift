import AppKit
import UniformTypeIdentifiers

/// 把檔案交給系統分享機制送出去：AirDrop，或其他 App 的分享延伸功能（Blip、LocalSend…）。
/// 不產生新檔案，只是打開對方的傳送視窗。
///
/// 分享延伸功能要在「系統設定 → 一般 → 登入項目與延伸功能 → 分享」裡開著才叫得到；
/// 沒開的話，有些 App 可以改用「用這個 App 打開檔案」送過去（`fallbackApp`）。
struct ShareAction: ToteAction {
    let id: String
    let name: String
    let summary: String
    let icon: String
    /// 分享服務的名稱（AirDrop 是系統內建的，其他是 App 分享延伸功能的 bundle ID）
    let serviceName: String
    /// 分享延伸功能沒開時，改用這個 App 打開檔案
    var fallbackApp: String?
    /// 顯示在狀態裡的 App 名稱
    var appName: String?

    let acceptedTypes: [UTType] = [.item]
    var group: ActionGroup { .share }

    static let airDrop = ShareAction(
        id: "share.airdrop", name: "AirDrop",
        summary: "用 AirDrop 傳給附近的 iPhone、iPad、Mac。",
        icon: "dot.radiowaves.up.forward", serviceName: NSSharingService.Name.sendViaAirDrop.rawValue)

    static let blip = ShareAction(
        id: "share.blip", name: "用 Blip 傳送",
        summary: "交給 Blip 傳到你的其他裝置或朋友那裡，不限距離。",
        icon: "paperplane", serviceName: "net.blip.macos.share", appName: "Blip")

    static let localSend = ShareAction(
        id: "share.localsend", name: "用 LocalSend 傳送",
        summary: "交給 LocalSend，透過區域網路傳到任何平台的裝置。",
        icon: "wifi", serviceName: "org.localsend.localsendApp.ShareExtension",
        fallbackApp: "org.localsend.localsendApp", appName: "LocalSend")

    // MARK: 可不可以用

    private var serviceAvailable: Bool {
        NSSharingService(named: .init(serviceName)) != nil
    }

    private var fallbackURL: URL? {
        fallbackApp.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    }

    var isAvailable: Bool {
        serviceAvailable || fallbackURL != nil
    }

    var statusMessage: String? {
        guard let appName else { return nil }
        if serviceAvailable { return "已找到 \(appName)" }
        if fallbackURL != nil {
            return "\(appName) 的分享延伸功能沒有開，目前改用「用 \(appName) 打開」傳送。"
                + "到「系統設定 → 一般 → 登入項目與延伸功能 → 分享」開啟後會更順。"
        }
        return "找不到 \(appName)，或它的分享延伸功能沒有開。"
    }

    // MARK: 執行

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        let fallback = fallbackURL
        try await MainActor.run {
            // 暫存框不會讓 App 跑到前面，分享視窗要先把 App 叫到前面才不會被蓋住
            NSApp.activate()
            if let service = NSSharingService(named: .init(serviceName)), service.canPerform(withItems: inputs) {
                service.perform(withItems: inputs)
            } else if fallback == nil {
                throw ActionError.message("無法使用「\(name)」。")
            }
        }
        if !serviceAvailable, let fallback {
            _ = try await NSWorkspace.shared.open(inputs, withApplicationAt: fallback,
                                                  configuration: NSWorkspace.OpenConfiguration())
        }
        return []
    }
}
