import Foundation
import Testing
@testable import Tote

struct ExternalToolsTests {
    private func tool(_ id: String) throws -> ExternalTool {
        try #require(ExternalTools.all.first { $0.id == id })
    }

    @Test("一次安裝的指令：一般套件和 App 分兩段")
    func combinedCommand() throws {
        let command = ExternalTools.installCommand(for: [try tool("mozjpeg"), try tool("upscayl"), try tool("cwebp"), try tool("localsend")])
        #expect(command == "brew install mozjpeg webp && brew install --cask upscayl localsend")
        #expect(ExternalTools.installCommand(for: [try tool("oxipng")]) == "brew install oxipng")
        #expect(ExternalTools.installCommand(for: [try tool("localsend")]) == "brew install --cask localsend")
    }

    @Test("每個需要工具的動作都對得到清單裡的工具")
    func requiredActionsExist() {
        let ids = Set(ActionRegistry.builtin.map(\.id))
        for tool in ExternalTools.all {
            for id in tool.requiredBy { #expect(ids.contains(id), "\(tool.name) 指到不存在的動作 \(id)") }
        }
        #expect(ExternalTools.all.contains { $0.requiredBy.contains(UpscaleImageAction().id) })
    }

    @Test("缺工具的動作不在可執行清單，但還在候選清單（動作列上變淡）")
    func candidatesIncludeUnavailable() throws {
        let defaults = UserDefaults(suiteName: "tote-test-\(UUID().uuidString)")!
        let png = FileManager.default.temporaryDirectory.appending(path: "tote-tools-\(UUID().uuidString).png")
        try Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!.write(to: png)
        defer { try? FileManager.default.removeItem(at: png) }
        let candidates = ActionRegistry.candidates(for: [png], defaults: defaults)
        let runnable = ActionRegistry.actions(for: [png], defaults: defaults)
        #expect(Set(runnable.map(\.id)).isSubset(of: Set(candidates.map(\.id))))
        #expect(candidates.filter { !$0.isAvailable }.map(\.id) == candidates.map(\.id).filter { id in !runnable.contains { $0.id == id } })
    }
}
