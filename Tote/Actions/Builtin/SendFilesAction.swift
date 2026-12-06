import AppKit
import UniformTypeIdentifiers

/// 把檔案傳出去：AirDrop、Blip、LocalSend，或 macOS 的分享選單（訊息、郵件、備忘錄…）。
/// 不產生新檔案，只是打開對方的傳送視窗。
///
/// 每種傳送方式在設定裡各有開關；沒裝的 App 開關一律關閉、不能點，裝好後自動打開。
/// 第三方 App 走它們的分享延伸功能（要在「系統設定 → 一般 → 登入項目與延伸功能 → 分享」開著）；
/// 沒開的話，有些 App 可以改用「用這個 App 打開檔案」送過去（`fallbackApp`）。
struct SendFilesAction: ToteAction {
    let id = "share.send"
    let name = "傳送檔案"
    let shortName = "傳送"
    let summary = "用 AirDrop、Blip、LocalSend、macOS 的分享選單，或上傳到雲端（R2、S3）取得連結。"
    let icon = "export"
    let acceptedTypes: [UTType] = [.item]
    var group: ActionGroup { .share }

    struct Service: Sendable, Identifiable {
        let id: String
        let title: String
        /// 分享服務的名稱（AirDrop 是系統內建的，其他是 App 分享延伸功能的 bundle ID）；nil 是 macOS 的分享選單
        var serviceName: String?
        /// 分享延伸功能沒開時，改用這個 App 打開檔案
        var fallbackApp: String?
        /// 第三方 App 的名稱（狀態說明用）
        var appName: String?
        /// 上傳到雲端（R2、S3）時是哪一組設定
        var cloudProfile: CloudProfile?
    }

    private static let appServices: [Service] = [
        Service(id: "airdrop", title: "AirDrop", serviceName: NSSharingService.Name.sendViaAirDrop.rawValue),
        Service(id: "blip", title: "Blip", serviceName: "net.blip.macos.share", appName: "Blip"),
        Service(id: "localsend", title: "LocalSend", serviceName: "org.localsend.localsendApp.ShareExtension",
                fallbackApp: "org.localsend.localsendApp", appName: "LocalSend"),
    ]

    private static let otherService = Service(id: "other", title: "其他…")

    /// 所有傳送方式：App、每組雲端設定（「上傳到〇〇」）、最後是 macOS 的分享選單
    static var services: [Service] {
        let cloud = CloudProfileStore.load().map {
            Service(id: "cloud.\($0.id.uuidString)", title: "上傳到 \($0.name)", cloudProfile: $0)
        }
        return appServices + cloud + [otherService]
    }

    static let askEveryTime = "ask"

    // MARK: 可不可以用

    private static func sharingServiceExists(_ service: Service) -> Bool {
        if let profile = service.cloudProfile { return profile.isReady }
        guard let name = service.serviceName else { return true }
        return NSSharingService(named: .init(name)) != nil
    }

    private static func fallbackURL(_ service: Service) -> URL? {
        service.fallbackApp.flatMap { ExternalTools.appURL(bundleID: $0) }
    }

    static func isAvailable(_ service: Service) -> Bool {
        sharingServiceExists(service) || fallbackURL(service) != nil
    }

    static func toggleKey(_ service: Service) -> String { "service.\(service.id)" }

    /// 裝了、而且開關開著的傳送方式
    static func enabledServices(defaults: UserDefaults = .standard) -> [Service] {
        let action = SendFilesAction()
        let options = ActionSettingsStore.options(for: action, defaults: defaults)
        return services.filter { isAvailable($0) && options.bool(toggleKey($0)) != false }
    }

    private func defaultService(among services: [Service]) -> Service? {
        let id = ActionSettingsStore.options(for: self).string("defaultService") ?? Self.askEveryTime
        return services.first { $0.id == id }
    }

    // MARK: 設定

    var settings: [ActionSetting] {
        let toggles = Self.services.map { service in
            let available = Self.isAvailable(service)
            return ActionSetting(key: Self.toggleKey(service), title: service.title, kind: .toggle,
                                 defaultValue: .bool(true), section: "傳送方式",
                                 note: available ? nil : Self.unavailableNote(service),
                                 isDisabled: !available)
        }
        let choices = [ActionChoice(id: Self.askEveryTime, title: "每次選擇")]
            + Self.services.filter(Self.isAvailable).map { ActionChoice(id: $0.id, title: $0.title) }
        var settings = toggles + [ActionSetting(key: "defaultService", title: "點一下直接用", kind: .picker(choices),
                                                defaultValue: .string(Self.askEveryTime), section: "預設")]
        if !CloudProfileStore.load().isEmpty {
            settings += [
                ActionSetting(key: "cloudMultiple", title: "多個檔案",
                              kind: .picker(CloudUpload.Multiple.allCases.map { ActionChoice(id: $0.rawValue, title: $0.title) }),
                              defaultValue: .string(CloudUpload.Multiple.separate.rawValue), section: "上傳到雲端"),
                ActionSetting(key: "cloudFormat", title: "連結格式",
                              kind: .picker(CloudUpload.Format.allCases.map { ActionChoice(id: $0.rawValue, title: $0.title) }),
                              defaultValue: .string(CloudUpload.Format.lines.rawValue), section: "上傳到雲端"),
            ]
        }
        return settings
    }

    private static func unavailableNote(_ service: Service) -> String {
        if let profile = service.cloudProfile {
            return profile.isComplete ? "還沒填密鑰，到「雲端上傳」設定" : "設定還沒填完整，到「雲端上傳」設定"
        }
        return "沒有安裝 \(service.appName ?? service.title)"
    }

    var isAvailable: Bool { !Self.enabledServices().isEmpty }

    var statusMessage: String? {
        let notes = Self.services.compactMap { service -> String? in
            guard let appName = service.appName, !Self.sharingServiceExists(service) else { return nil }
            if Self.fallbackURL(service) != nil {
                return "\(appName) 的分享延伸功能沒有開，目前改用「用 \(appName) 打開」傳送。"
                    + "到「系統設定 → 一般 → 登入項目與延伸功能 → 分享」開啟後會更順。"
            }
            return nil
        }
        return notes.isEmpty ? nil : notes.joined(separator: "\n")
    }

    /// 有設定預設就直接傳；否則列出開著的傳送方式
    func choices(for inputs: [URL]) -> [ActionChoice] {
        let enabled = Self.enabledServices()
        if defaultService(among: enabled) != nil { return [] }
        return enabled.map { ActionChoice(id: $0.id, title: $0.title) }
    }

    // MARK: 執行

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        let enabled = Self.enabledServices()
        guard let service = choice.flatMap({ c in enabled.first { $0.id == c.id } }) ?? defaultService(among: enabled)
        else { throw ActionError.message("沒有可用的傳送方式。") }

        if let profile = service.cloudProfile {
            let options = ActionSettingsStore.options(for: self)
            return try await CloudUpload.run(
                inputs, profile: profile,
                multiple: CloudUpload.Multiple(rawValue: options.string("cloudMultiple") ?? "") ?? .separate,
                format: CloudUpload.Format(rawValue: options.string("cloudFormat") ?? "") ?? .lines,
                context: context)
        }

        let usesExtension = Self.sharingServiceExists(service)
        try await MainActor.run {
            // 暫存框不會讓 App 跑到前面，分享視窗要先把 App 叫到前面才不會被蓋住
            NSApp.activate()
            guard let serviceName = service.serviceName else {
                try Self.showSharePicker(for: inputs)
                return
            }
            if usesExtension, let sharing = NSSharingService(named: .init(serviceName)), sharing.canPerform(withItems: inputs) {
                sharing.perform(withItems: inputs)
            } else if Self.fallbackURL(service) == nil {
                throw ActionError.message("無法使用「\(service.title)」。")
            }
        }
        if !usesExtension, let fallback = Self.fallbackURL(service) {
            _ = try await NSWorkspace.shared.open(inputs, withApplicationAt: fallback,
                                                  configuration: NSWorkspace.OpenConfiguration())
        }
        return []
    }

    /// macOS 的分享選單：跳在游標所在的暫存框上；點選單項目時游標可能已經離開框，就指向框右下角的「傳送」圖塊
    @MainActor
    private static func showSharePicker(for urls: [URL]) throws {
        let point = NSEvent.mouseLocation
        let shelves = NSApp.windows.filter { $0 is ShelfPanel && $0.isVisible }
        guard let window = shelves.first(where: { $0.frame.contains(point) }) ?? shelves.first,
              let view = window.contentView
        else { throw ActionError.message("找不到暫存框，無法打開分享選單。") }
        let anchor = window.frame.contains(point)
            ? view.convert(window.convertPoint(fromScreen: point), from: nil)
            : NSPoint(x: view.bounds.maxX - 64, y: view.bounds.minY + 40)
        // 從選單項目點的話，要等那個選單收完才能再跳出另一個選單，不然會被吃掉
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            // 分享選單是會留在畫面上的浮出視窗，要留著參照，不然一建立就被釋放、什麼都看不到
            let picker = NSSharingServicePicker(items: urls)
            SharePickerHolder.current = picker
            window.makeKey()
            picker.show(relativeTo: NSRect(origin: anchor, size: NSSize(width: 1, height: 1)), of: view, preferredEdge: .minY)
        }
    }
}

/// 留著目前的分享選單，直到下一次打開時換掉
@MainActor
private enum SharePickerHolder {
    static var current: NSSharingServicePicker?
}

