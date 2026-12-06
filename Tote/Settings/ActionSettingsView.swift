import SwiftUI
import UniformTypeIdentifiers

// MARK: - 側邊欄的一列

struct ActionSidebarRow: View {
    let action: any ToteAction
    @AppStorage private var enabled: Bool

    init(action: any ToteAction) {
        self.action = action
        _enabled = AppStorage(wrappedValue: true, ActionSettingsStore.enabledKey(action))
    }

    var body: some View {
        SidebarLabel(action.name, icon: action.icon)
            .opacity(enabled ? 1 : 0.45)
    }
}

// MARK: - 動作總覽：所有插件的開關

struct ActionsOverview: View {
    let open: (String) -> Void
    /// 腳本資料夾變動後重新讀取
    @State private var reload = 0
    /// 順序變了就重畫
    @AppStorage(ActionRegistry.orderKey) private var order = ""

    var body: some View {
        let _ = order
        let actions = ActionRegistry.all
        let builtin = actions.filter { !($0 is ScriptAction) }
        let scripts = actions.filter { $0 is ScriptAction }
        Form {
            Section {
                ForEach(builtin, id: \.id) { action in
                    ActionOverviewRow(action: action, open: { open(action.id) })
                }
            } header: {
                Text("內建")
            } footer: {
                Text("在左邊「插件」列表上下拖曳可以調整順序：暫存框的動作列和右鍵選單照這個順序排，排在前面的優先放進動作列。關掉的動作不會出現在動作列和右鍵選單。")
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(scripts, id: \.id) { action in
                    ActionOverviewRow(action: action, open: { open(action.id) })
                }
                HStack {
                    Button("打開腳本資料夾") {
                        try? FileManager.default.createDirectory(at: ScriptLibrary.folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(ScriptLibrary.folder)
                    }
                    Button("加入範例腳本") {
                        if let url = try? ScriptLibrary.installExample() {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        reload += 1
                    }
                    Spacer()
                    Button("重新讀取") { reload += 1 }
                }
            } header: {
                Text("自訂腳本")
            } footer: {
                Text("把 shell 腳本放進腳本資料夾就會變成動作：選取的檔案以參數傳入，寫進 $TOTE_OUTPUT_DIR 的檔案會放回暫存框。腳本開頭可以用「# @tote.name 名稱」「# @tote.icon 圖示」「# @tote.types public.image」描述自己，範例腳本裡有完整說明。")
                    .foregroundStyle(.secondary)
            }
        }
        .id(reload)
        .formStyle(.grouped)
        .navigationTitle("動作")
    }
}

private struct ActionOverviewRow: View {
    let action: any ToteAction
    let open: () -> Void
    @AppStorage private var enabled: Bool

    init(action: any ToteAction, open: @escaping () -> Void) {
        self.action = action
        self.open = open
        _enabled = AppStorage(wrappedValue: true, ActionSettingsStore.enabledKey(action))
    }

    var body: some View {
        HStack(spacing: 12) {
            ActionIcon(action: action)
            VStack(alignment: .leading, spacing: 2) {
                Text(action.name)
                Text(action.isAvailable ? "適用：\(action.typeDescription)" : (action.statusMessage ?? "目前無法使用"))
                    .font(.caption)
                    .foregroundStyle(action.isAvailable ? Color.secondary : Color.orange)
            }
            Spacer()
            if !action.settings.isEmpty {
                Button("設定…", action: open).buttonStyle(.link).foregroundStyle(Brand.accent)
            }
            Toggle("", isOn: $enabled).labelsHidden().toggleStyle(.switch)
        }
    }
}

// MARK: - 單一插件的設定頁（依插件宣告的設定項目自動產生）

struct ActionSettingsPage: View {
    let action: any ToteAction
    @AppStorage private var enabled: Bool
    /// 恢復預設值後強制重建設定列，讓畫面讀回預設值
    @State private var generation = 0

    init(action: any ToteAction) {
        self.action = action
        _enabled = AppStorage(wrappedValue: true, ActionSettingsStore.enabledKey(action))
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    ActionIcon(action: action, size: 36)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(action.name).font(.title3.weight(.semibold))
                        if !action.summary.isEmpty {
                            Text(action.summary).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 4)
                Toggle("啟用", isOn: $enabled)
                LabeledContent("適用檔案", value: action.typeDescription)
                if let status = action.statusMessage {
                    LabeledContent("狀態") {
                        Label(status, systemImage: action.isAvailable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(action.isAvailable ? Color.green : Color.orange)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }

            if action.settings.isEmpty {
                Section("設定") {
                    Text("這個動作沒有可以調整的設定。").foregroundStyle(.secondary)
                }
            } else {
                // 依插件宣告的分組排成多個區塊（例如壓縮圖片的「輸出」「JPEG」「PNG」…）
                ForEach(action.settingSections, id: \.title) { section in
                    Section(section.title) {
                        ForEach(section.settings, id: \.key) { setting in
                            SettingRow(key: ActionSettingsStore.key(action, setting), setting: setting)
                        }
                    }
                    .disabled(!enabled)
                }
                .id(generation)
            }

            if !action.settings.isEmpty {
                Section {
                    Button("恢復預設值") {
                        ActionSettingsStore.reset(action)
                        generation += 1
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(action.name)
    }
}

/// 依設定的種類畫出對應的控制項，值直接存在 UserDefaults
private struct SettingRow: View {
    let key: String
    let setting: ActionSetting

    var body: some View {
        switch (setting.kind, setting.defaultValue) {
        case (.toggle, _) where setting.isDisabled:
            // 不能用：顯示關閉、變灰，不動存著的值（之後裝了 App 會回到原本的開關狀態）
            Toggle(isOn: .constant(false)) { SettingTitle(title: setting.title, note: setting.note) }
                .disabled(true)
        case (.toggle, .bool(let value)):
            BoolRow(title: setting.title, note: setting.note, storage: AppStorage(wrappedValue: value, key))
        case (.slider(let range, let step, let percent), .number(let value)):
            SliderRow(title: setting.title, range: range, step: step, percent: percent,
                      storage: AppStorage(wrappedValue: value, key))
        case (.picker(let options), .string(let value)):
            PickerRow(title: setting.title, options: options, storage: AppStorage(wrappedValue: value, key))
        default:
            // 宣告的種類和預設值型別對不上，是插件寫錯了
            Text("「\(setting.title)」設定格式錯誤").foregroundStyle(.red)
        }
    }
}

private struct BoolRow: View {
    let title: String
    var note: String?
    @AppStorage var value: Bool

    init(title: String, note: String? = nil, storage: AppStorage<Bool>) {
        self.title = title
        self.note = note
        _value = storage
    }

    var body: some View {
        Toggle(isOn: $value) { SettingTitle(title: title, note: note) }
    }
}

/// 設定項目的名稱，下面可以帶一行小字說明
private struct SettingTitle: View {
    let title: String
    let note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let note {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct SliderRow: View {
    let title: String
    let range: ClosedRange<Double>
    let step: Double
    let percent: Bool
    @AppStorage var value: Double

    init(title: String, range: ClosedRange<Double>, step: Double, percent: Bool, storage: AppStorage<Double>) {
        self.title = title
        self.range = range
        self.step = step
        self.percent = percent
        _value = storage
    }

    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range, step: step)
                    .frame(width: 180)
                Text(percent ? value.formatted(.percent.precision(.fractionLength(0)))
                             : value.formatted(.number.precision(.fractionLength(0...2))))
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }
}

private struct PickerRow: View {
    let title: String
    let options: [ActionChoice]
    @AppStorage var value: String

    init(title: String, options: [ActionChoice], storage: AppStorage<String>) {
        self.title = title
        self.options = options
        _value = storage
    }

    var body: some View {
        Picker(title, selection: $value) {
            ForEach(options) { Text($0.title).tag($0.id) }
        }
    }
}

private struct ActionIcon: View {
    let action: any ToteAction
    var size: CGFloat = 26

    var body: some View {
        ToteIcon.image(action.icon, size: size * 0.6, weight: .bold)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(Brand.ink)
            .frame(width: size, height: size)
            .background(Brand.fill, in: .rect(cornerRadius: size * 0.25))
    }
}

extension ToteAction {
    /// 設定依 section 分組，保持宣告的順序
    var settingSections: [(title: String, settings: [ActionSetting])] {
        var result: [(title: String, settings: [ActionSetting])] = []
        for setting in settings {
            let title = setting.section ?? "設定"
            if let index = result.firstIndex(where: { $0.title == title }) {
                result[index].settings.append(setting)
            } else {
                result.append((title, [setting]))
            }
        }
        return result
    }

    /// 「適用檔案」的說明，例如「影像」「PDF 文件」
    var typeDescription: String {
        if acceptedTypes.contains(.item) { return "任何檔案" }
        return acceptedTypes.map { $0.localizedDescription ?? $0.identifier }.joined(separator: "、")
    }
}
