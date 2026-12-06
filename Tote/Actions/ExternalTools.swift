import AppKit

/// Tote 會用到、但要另外安裝的工具（App 或命令列工具），集中在這裡管理：
/// 設定的「外部工具」頁照這份清單列出裝了沒、怎麼裝；動作列也用它說明圖塊為什麼不能用。
struct ExternalTool: Identifiable, Sendable {
    enum Kind: Sendable {
        case app(bundleID: String)
        case command(ImageTool)
    }

    let id: String
    let name: String
    let kind: Kind
    /// 一句話說明 Tote 拿它來做什麼
    let purpose: String
    /// 沒裝就不能用的動作
    var requiredBy: [String] = []
    /// `brew install` 後面接的參數，例如 "--cask upscayl"、"mozjpeg"
    let brew: String
    let website: URL

    var isCask: Bool { brew.hasPrefix("--cask ") }

    /// 找到的位置（App 的路徑或指令的路徑）
    var location: URL? {
        switch kind {
        case .app(let bundleID): ExternalTools.appURL(bundleID: bundleID)
        case .command(let tool): tool.url
        }
    }

    var isInstalled: Bool { location != nil }

    /// App 的版本（指令工具不查，免得每次都要執行一次）
    var version: String? {
        guard case .app = kind, let location else { return nil }
        return Bundle(url: location)?.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    var installCommand: String { "brew install \(brew)" }
}

enum ExternalTools {
    static let all: [ExternalTool] = [
        ExternalTool(
            id: "upscayl", name: "Upscayl", kind: .app(bundleID: UpscaleImageAction.bundleID),
            purpose: "用它內附的 AI 模型放大圖片", requiredBy: ["image.upscale"],
            brew: "--cask upscayl", website: URL(string: "https://upscayl.org")!),
        ExternalTool(
            id: "shottr", name: "Shottr", kind: .app(bundleID: OpenInAppAction.shottr.bundleID),
            purpose: "標註、打馬賽克、加文字", requiredBy: [OpenInAppAction.shottr.id],
            brew: "--cask shottr", website: URL(string: "https://shottr.cc")!),
        ExternalTool(
            id: "blip", name: "Blip", kind: .app(bundleID: "net.blip.macos"),
            purpose: "把檔案傳到你的其他裝置，不限距離", requiredBy: [ShareAction.blip.id],
            brew: "--cask blip", website: URL(string: "https://blip.net")!),
        ExternalTool(
            id: "localsend", name: "LocalSend", kind: .app(bundleID: "org.localsend.localsendApp"),
            purpose: "透過區域網路傳到任何平台的裝置", requiredBy: [ShareAction.localSend.id],
            brew: "--cask localsend", website: URL(string: "https://localsend.org")!),
    ] + ImageTool.allCases.map { tool in
        ExternalTool(
            id: tool.rawValue, name: tool.title, kind: .command(tool),
            purpose: tool.purpose,
            brew: tool.formula, website: tool.website)
    }

    /// 開發用：-ToteDebugHideApps '("org.upscayl.Upscayl")' 假裝這些 App 沒裝，檢查缺工具時的畫面
    static func appURL(bundleID: String) -> URL? {
        #if DEBUG
        if UserDefaults.standard.stringArray(forKey: "ToteDebugHideApps")?.contains(bundleID) == true { return nil }
        #endif
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    static var apps: [ExternalTool] { all.filter { if case .app = $0.kind { true } else { false } } }
    static var commands: [ExternalTool] { all.filter { if case .command = $0.kind { true } else { false } } }

    static var homebrewInstalled: Bool {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].contains { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// 這個動作缺的必要工具
    static func missing(for action: any ToteAction) -> ExternalTool? {
        all.first { $0.requiredBy.contains(action.id) && !$0.isInstalled }
    }

    /// 動作不能用的原因，給動作列的說明用
    static func unavailableReason(for action: any ToteAction) -> String {
        if let tool = missing(for: action) { return "需要先安裝 \(tool.name)" }
        return action.statusMessage ?? "目前無法使用"
    }

    /// 一次裝好這些工具的指令：一般套件和 App（cask）分成兩段
    static func installCommand(for tools: [ExternalTool]) -> String {
        let formulas = tools.filter { !$0.isCask }.map(\.brew)
        let casks = tools.filter(\.isCask).map { String($0.brew.dropFirst("--cask ".count)) }
        var parts: [String] = []
        if !formulas.isEmpty { parts.append("brew install " + formulas.joined(separator: " ")) }
        if !casks.isEmpty { parts.append("brew install --cask " + casks.joined(separator: " ")) }
        return parts.joined(separator: " && ")
    }
}

extension ImageTool {
    var purpose: String {
        switch self {
        case .mozjpeg: "壓縮 JPEG，同畫質下檔案比系統內建的小很多"
        case .oxipng: "無損壓縮 PNG"
        case .pngquant: "減少 PNG 的顏色數，大幅縮小檔案"
        case .cwebp: "輸出 WebP（沒裝就不能輸出 WebP）"
        case .avifenc: "輸出更小的 AVIF"
        }
    }

    var website: URL {
        switch self {
        case .mozjpeg: URL(string: "https://github.com/mozilla/mozjpeg")!
        case .oxipng: URL(string: "https://github.com/shssoichiro/oxipng")!
        case .pngquant: URL(string: "https://pngquant.org")!
        case .cwebp: URL(string: "https://developers.google.com/speed/webp")!
        case .avifenc: URL(string: "https://github.com/AOMediaCodec/libavif")!
        }
    }
}
