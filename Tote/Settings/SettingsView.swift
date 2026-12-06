import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// 設定視窗（選單列 → 設定…，或重新打開 App）。
/// 左邊是頁面列表：通用、動作總覽，以及每個插件各自的設定頁。
struct SettingsView: View {
    let cleanInbox: () -> Int

    enum Page: Hashable {
        case general
        case actions
        case tools
        case action(String)
    }

    /// 目前的頁面放在 SettingsRouter，暫存框那邊才能直接打開某一頁
    @Bindable private var router = SettingsRouter.shared
    /// 在「動作」頁拖曳排序後，側邊欄的插件也跟著換順序
    @AppStorage(ActionRegistry.orderKey) private var order = ""

    var body: some View {
        let _ = order
        NavigationSplitView {
            List(selection: $router.page) {
                SidebarLabel("通用", systemImage: "gearshape").tag(Page.general)
                SidebarLabel("動作", systemImage: "square.stack.3d.up").tag(Page.actions)
                // 頁面標記（tag）要放在最外層，放在 badge 裡面會點不到
                SidebarLabel("外部工具", systemImage: "wrench.and.screwdriver")
                    .badge(ExternalTools.all.filter { !$0.isInstalled }.count)
                    .tag(Page.tools)
                Section("插件") {
                    let actions = ActionRegistry.all
                    ForEach(actions, id: \.id) { action in
                        ActionSidebarRow(action: action).tag(Page.action(action.id))
                    }
                    // 上下拖曳調整順序：動作列和右鍵選單照這個順序排
                    .onMove { ActionRegistry.move(in: actions, from: $0, to: $1) }
                }
            }
            .navigationSplitViewColumnWidth(190)
            // 設定視窗不需要收起側邊欄；留著按鈕會多佔一整列工具列
            .toolbar(removing: .sidebarToggle)
        } detail: {
            switch router.page {
            case .general, nil:
                GeneralSettings(cleanInbox: cleanInbox)
            case .actions:
                ActionsOverview(open: { router.page = .action($0) })
            case .tools:
                ToolsSettings()
            case .action(let id):
                if let action = ActionRegistry.all.first(where: { $0.id == id }) {
                    ActionSettingsPage(action: action).id(id)
                }
            }
        }
        .frame(width: 700, height: 480)
    }
}

/// 側邊欄的一列。每個圖示的寬度不一樣（Shottr 的筆很寬、AirDrop 很窄），
/// 把圖示放進同樣寬度的欄位置中，才會排成一直線；仍然用系統的 Label，保留側邊欄的圖示顏色和大小
struct SidebarLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .frame(width: 24, alignment: .center)
        }
    }
}

/// 設定視窗目前顯示哪一頁。暫存框上點了不能用的圖塊，會直接切到「外部工具」
@MainActor @Observable
final class SettingsRouter {
    static let shared = SettingsRouter()
    var page: SettingsView.Page? = .general
}

// MARK: - 通用

private struct GeneralSettings: View {
    let cleanInbox: () -> Int

    @AppStorage(Preferences.shakeEnabled) private var shakeEnabled = true
    @AppStorage(Preferences.shakeSensitivity) private var sensitivity = ShakeSensitivity.standard.rawValue
    @AppStorage(Preferences.inboxRetentionDays) private var retentionDays = 7
    @AppStorage(Preferences.shelfFrost) private var frost = ShelfFrost.standard.rawValue
    @State private var inboxSize: Int64 = 0
    @State private var cleanResult: String?

    var body: some View {
        Form {
            Section {
                LaunchAtLoginToggle()
            }

            Section {
                Picker("暫存框背景", selection: Binding(
                    get: { ShelfFrost.current(frost).rawValue }, set: { frost = $0 })) {
                    ForEach(ShelfFrost.allCases) { Text($0.title).tag($0.rawValue) }
                }
            } header: {
                Text("外觀")
            }

            Section {
                Toggle("拖曳時左右搖晃，叫出暫存框", isOn: $shakeEnabled)
                Picker("靈敏度", selection: $sensitivity) {
                    ForEach(ShakeSensitivity.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .disabled(!shakeEnabled)
            } header: {
                Text("搖晃叫出暫存框")
            } footer: {
                if !shakeEnabled {
                    Text("關掉後只能從選單列的「新增暫存框」打開。")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Picker("自動清理", selection: $retentionDays) {
                    ForEach(Preferences.retentionChoices, id: \.days) { Text($0.title).tag($0.days) }
                }
                LabeledContent("目前佔用") {
                    HStack {
                        Text(inboxSize.formatted(.byteCount(style: .file)))
                            .foregroundStyle(.secondary)
                        Button("立即清理") {
                            let removed = cleanInbox()
                            cleanResult = removed == 0 ? "沒有需要清理的檔案" : "已清理 \(removed) 批檔案"
                            refreshSize()
                        }
                        .disabled(retentionDays == 0)
                        Button("在 Finder 中顯示") {
                            try? FileManager.default.createDirectory(at: Inbox.root, withIntermediateDirectories: true)
                            NSWorkspace.shared.activateFileViewerSelecting([Inbox.root])
                        }
                    }
                }
            } header: {
                Text("暫存檔案")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("從瀏覽器拖進來的圖片、網址，以及插件產生的檔案都存在這裡。超過保留天數、而且已經不在暫存框裡的會被刪掉；從 Finder 拖進來的原檔不受影響。")
                    if let cleanResult { Text(cleanResult) }
                }
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("通用")
        .onAppear(perform: refreshSize)
    }

    private func refreshSize() {
        inboxSize = Inbox.size()
    }
}

/// 用 SMAppService 註冊成登入項目。狀態以系統為準：
/// 使用者也可能在「系統設定 → 一般 → 登入項目」裡自己關掉，所以每次打開都重新讀一次。
private struct LaunchAtLoginToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var errorMessage: String?

    var body: some View {
        Toggle("登入時自動啟動", isOn: Binding(
            get: { status == .enabled || status == .requiresApproval },
            set: { setEnabled($0) }
        ))
        if status == .requiresApproval {
            HStack {
                Text("需要在系統設定裡允許 Tote 才會生效。")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("打開系統設定") { SMAppService.openSystemSettingsLoginItems() }
            }
            .font(.callout)
        }
        if let errorMessage {
            Text(errorMessage).font(.callout).foregroundStyle(.red)
        }
    }

    private func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            errorMessage = nil
        } catch {
            errorMessage = "設定失敗：\(error.localizedDescription)"
        }
        status = SMAppService.mainApp.status
    }
}
