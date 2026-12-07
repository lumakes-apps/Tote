import AppKit
import Combine
import Sparkle

/// 自動更新（Sparkle）。
///
/// 更新資訊（appcast）放在 GitHub repo 根目錄的 appcast.xml，由 scripts/release.sh 產生並用 EdDSA 簽章；
/// 網址和公鑰寫在 Info.plist（project.yml 的 SUFeedURL、SUPublicEDKey）。
/// 開發版（Debug）不啟動，免得在 Xcode 裡跑的時候一直跳出「有新版本」。
@MainActor
final class Updater: NSObject, ObservableObject, SPUStandardUserDriverDelegate {
    static let shared = Updater()

    @Published private(set) var canCheckForUpdates = false

    private var controller: SPUStandardUpdaterController!

    override private init() {
        super.init()
        #if DEBUG
        let start = false
        #else
        let start = true
        #endif
        controller = SPUStandardUpdaterController(startingUpdater: start, updaterDelegate: nil, userDriverDelegate: self)
        controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheckForUpdates)
    }

    /// 每天在背景檢查一次（Sparkle 的預設間隔）
    var automaticallyChecksForUpdates: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    var lastCheck: Date? { controller.updater.lastUpdateCheckDate }

    /// 使用者按「檢查更新…」。Tote 沒有 Dock 圖示，先叫到前面，更新視窗才不會開在其他視窗後面
    func checkForUpdates() {
        NSApp.activate()
        controller.checkForUpdates(nil)
    }

    static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version)（\(build)）"
    }

    // MARK: SPUStandardUserDriverDelegate

    /// Tote 只住在選單列：背景檢查到新版時，用比較不打擾的方式提醒，不搶走目前 App 的焦點
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
}
