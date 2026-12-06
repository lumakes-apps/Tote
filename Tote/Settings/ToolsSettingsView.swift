import AppKit
import SwiftUI

/// 外部工具頁：每個工具裝了沒、給哪個動作用、沒裝的怎麼裝
struct ToolsSettings: View {
    /// 從終端機裝完切回來時重新檢查
    @State private var generation = 0
    @State private var copied: String?

    var body: some View {
        let missing = ExternalTools.all.filter { !$0.isInstalled }
        Form {
            if !missing.isEmpty {
                Section {
                    if ExternalTools.homebrewInstalled {
                        CommandRow(command: ExternalTools.installCommand(for: missing), copied: $copied)
                    } else {
                        LabeledContent("需要先安裝 Homebrew") {
                            Link("前往 brew.sh", destination: URL(string: "https://brew.sh")!).foregroundStyle(Brand.accent)
                        }
                    }
                } header: {
                    Text("一次裝好缺少的 \(missing.count) 個工具")
                } footer: {
                    Text("複製後貼到「終端機」執行。裝好再回到這個視窗，狀態會自動更新。不需要的工具不用裝，也可以到「動作」把用不到的動作關掉。")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                ForEach(ExternalTools.apps) { ToolRow(tool: $0, copied: $copied) }
            } header: {
                Text("App")
            } footer: {
                Text("沒裝的話，對應的動作在暫存框上會變淡，點了會帶你來這裡。")
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(ExternalTools.commands) { ToolRow(tool: $0, copied: $copied) }
            } header: {
                Text("壓縮工具（選用）")
            } footer: {
                Text("和 Squoosh 用的是同一批工具。沒裝也能壓縮，只是改用 macOS 內建的方式，檔案會大一些；WebP 例外，沒裝就不能輸出。")
                    .foregroundStyle(.secondary)
            }

            Section {
                Button("重新檢查") { generation += 1 }
            }
        }
        .id(generation)
        .formStyle(.grouped)
        .navigationTitle("外部工具")
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            generation += 1
        }
    }
}

private struct ToolRow: View {
    let tool: ExternalTool
    @Binding var copied: String?

    var body: some View {
        let location = tool.location
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: location != nil ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(location != nil ? Color.green : Color.orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(tool.name)
                    if let version = tool.version {
                        Text(version).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(usage).font(.caption).foregroundStyle(.secondary)
                if location == nil {
                    CommandRow(command: tool.installCommand, copied: $copied, compact: true)
                        .padding(.top, 2)
                }
            }
            Spacer()
            if let location {
                Button("在 Finder 中顯示") { NSWorkspace.shared.activateFileViewerSelecting([location]) }
                    .buttonStyle(.link)
                    .foregroundStyle(Brand.accent)
            } else {
                Link("官方網站", destination: tool.website).foregroundStyle(Brand.accent)
            }
        }
        .padding(.vertical, 2)
    }

    /// 「給『放大圖片』用：用它內附的 AI 模型放大圖片」
    private var usage: String {
        let ids = tool.requiredBy + tool.usedBy
        let names = ids.compactMap { id in ActionRegistry.builtin.first { $0.id == id }?.name }
        // 壓縮工具沒有掛在特定動作上（都是選用的），一律是給壓縮圖片用
        let prefix = names.isEmpty ? CompressImageAction().name : names.joined(separator: "、")
        return "給「\(prefix)」用：\(tool.purpose)"
    }
}

/// 一行安裝指令和「複製」按鈕
private struct CommandRow: View {
    let command: String
    @Binding var copied: String?
    var compact = false

    var body: some View {
        HStack(spacing: 8) {
            Text(command)
                .font(.system(compact ? .caption : .callout, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(compact ? 1 : 3)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(copied == command ? "已複製" : "複製") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                copied = command
            }
            .controlSize(compact ? .small : .regular)
        }
    }
}
