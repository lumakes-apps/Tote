import ServiceManagement
import SwiftUI

/// 設定視窗（選單列 → 設定…，或 ⌘,）
struct SettingsView: View {
    var body: some View {
        Form {
            Section {
                LaunchAtLoginToggle()
            }
            Section {
                LabeledContent("暫存檔案位置") {
                    Button("在 Finder 中顯示") {
                        try? FileManager.default.createDirectory(at: Inbox.root, withIntermediateDirectories: true)
                        NSWorkspace.shared.activateFileViewerSelecting([Inbox.root])
                    }
                }
            } footer: {
                Text("從瀏覽器拖進來的圖片、網址會存在這裡。")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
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
