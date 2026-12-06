import AppKit
import UniformTypeIdentifiers

/// 用 Upscayl 的 AI 模型放大圖片。
///
/// 不內建模型，而是呼叫使用者裝好的 Upscayl.app 裡附的命令列工具（upscayl-bin）和模型：
/// Tote 維持輕量，模型跟著 Upscayl 更新。用 bundle ID 找 App，搬到哪裡都找得到。
struct UpscaleImageAction: ToteAction {
    let id = "image.upscale"
    let name = "放大圖片"
    let shortName = "放大"
    let summary = "用 Upscayl 的 AI 模型放大圖片，產生新檔案，原檔不動。"
    let icon = "arrow.up.left.and.arrow.down.right"
    let acceptedTypes: [UTType] = [.image]

    // MARK: 找到 Upscayl

    struct Installation: Sendable {
        let binary: URL
        let models: URL
        let version: String
    }

    static let bundleID = "org.upscayl.Upscayl"

    static func locate() -> Installation? {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let resources = app.appending(path: "Contents/Resources")
        let binary = resources.appending(path: "bin/upscayl-bin")
        let models = resources.appending(path: "models")
        guard FileManager.default.isExecutableFile(atPath: binary.path) else { return nil }
        let version = Bundle(url: app)?.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return Installation(binary: binary, models: models, version: version)
    }

    var isAvailable: Bool { Self.locate() != nil }

    var statusMessage: String? {
        if let installation = Self.locate() {
            "已找到 Upscayl \(installation.version)"
        } else {
            "找不到 Upscayl。請從 upscayl.org 下載安裝，Tote 會自動找到它。"
        }
    }

    // MARK: 設定

    static let defaultModel = "upscayl-standard-4x"

    private static let modelTitles: [String: String] = [
        "upscayl-standard-4x": "標準（Upscayl Standard）",
        "upscayl-lite-4x": "快速（Upscayl Lite）",
        "high-fidelity-4x": "高保真（High Fidelity）",
        "digital-art-4x": "插畫、數位繪圖（Digital Art）",
        "remacri-4x": "照片細節（Remacri）",
        "ultrasharp-4x": "銳利（UltraSharp）",
        "ultramix-balanced-4x": "平衡（UltraMix Balanced）",
    ]

    /// Upscayl 附的模型，掃 models 資料夾裡的 .param 檔
    static func availableModels() -> [ActionChoice] {
        guard let models = locate()?.models,
              let files = try? FileManager.default.contentsOfDirectory(atPath: models.path)
        else { return [ActionChoice(id: defaultModel, title: modelTitles[defaultModel]!)] }
        return files.filter { $0.hasSuffix(".param") }
            .map { ($0 as NSString).deletingPathExtension }
            .sorted { ($0 == defaultModel ? 0 : 1, $0) < ($1 == defaultModel ? 0 : 1, $1) }
            .map { ActionChoice(id: $0, title: modelTitles[$0] ?? $0) }
    }

    private static let formats = [
        ActionChoice(id: "same", title: "跟原檔相同"),
        ActionChoice(id: "png", title: "PNG"),
        ActionChoice(id: "jpg", title: "JPEG"),
        ActionChoice(id: "webp", title: "WebP"),
    ]

    var settings: [ActionSetting] {
        [
            ActionSetting(key: "model", title: "模型", kind: .picker(Self.availableModels()),
                          defaultValue: .string(Self.defaultModel)),
            ActionSetting(key: "format", title: "輸出格式", kind: .picker(Self.formats),
                          defaultValue: .string("same")),
        ]
    }

    func choices(for inputs: [URL]) -> [ActionChoice] {
        [2, 3, 4].map { ActionChoice(id: "\($0)", title: "放大 \($0) 倍") }
    }

    // MARK: 執行

    /// upscayl-bin 直接讀得懂的格式；其他（HEIC、AVIF…）先轉成 PNG
    private static let readable: [UTType: String] = [.png: "png", .jpeg: "jpg", .webP: "webp"]

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        guard let installation = Self.locate() else { throw UpscaleError.notInstalled }
        let scale = choice?.id ?? "4"
        let requestedModel = context.options.string("model") ?? Self.defaultModel
        let model = FileManager.default.fileExists(
            atPath: installation.models.appending(path: "\(requestedModel).param").path) ? requestedModel : Self.defaultModel
        let format = context.options.string("format") ?? "same"

        let folder = try Inbox.newFolder()
        let scratch = FileManager.default.temporaryDirectory.appending(path: "tote-upscale-\(Inbox.shortID())")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        do {
            var outputs: [URL] = []
            for (index, input) in inputs.enumerated() {
                try Task.checkCancellation()
                context.report(file: index, of: inputs.count, fraction: 0)

                let type = input.contentType
                var source = input
                if type.flatMap({ Self.readable[$0] }) == nil {
                    source = scratch.appending(path: "\(index).png")
                    try ConvertImageAction.convert(input, to: source, type: .png, quality: 1)
                }
                let ext = format == "same" ? (type.flatMap { Self.readable[$0] } ?? "png") : format
                let output = folder.appending(path: "\(input.deletingPathExtension().lastPathComponent)@\(scale)x.\(ext)")

                try await UpscaylProcess.run(
                    installation.binary,
                    arguments: ["-i", source.path, "-o", output.path, "-m", installation.models.path,
                                "-n", model, "-s", scale, "-f", ext],
                    progress: { context.report(file: index, of: inputs.count, fraction: $0) }
                )
                guard FileManager.default.fileExists(atPath: output.path) else { throw UpscaleError.failed(input, log: "") }
                outputs.append(output)
            }
            return outputs
        } catch {
            // 取消或失敗：做到一半的結果不留
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}

enum UpscaleError: LocalizedError {
    case notInstalled
    case failed(URL, log: String)

    var errorDescription: String? {
        switch self {
        case .notInstalled:
            "找不到 Upscayl，請先安裝。"
        case .failed(let url, let log):
            "無法放大「\(url.lastPathComponent)」" + (log.isEmpty ? "" : "\n\n\(log)")
        }
    }
}

// MARK: - 執行 upscayl-bin

enum UpscaylProcess {
    /// 執行並解析進度（輸出裡的「12.50%」）。取消時終止程序並丟出 CancellationError。
    static func run(_ binary: URL, arguments: [String], progress: @escaping @Sendable (Double) -> Void) async throws {
        do {
            try await ChildProcess.run(binary, arguments: arguments) { line in
                if let percent = parsePercent(line) { progress(percent / 100) }
            }
        } catch let ChildProcess.Failure.exited(_, log) {
            let input = arguments.firstIndex(of: "-i").map { URL(fileURLWithPath: arguments[$0 + 1]) }
            throw UpscaleError.failed(input ?? binary, log: log)
        }
    }

    /// 「12.50%」或「100.00」→ 12.5、100；其他行回傳 nil
    static func parsePercent(_ line: some StringProtocol) -> Double? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0.isNumber || $0 == "." || $0 == "%" }),
              let value = Double(trimmed.replacingOccurrences(of: "%", with: "")),
              (0...100).contains(value)
        else { return nil }
        return value
    }
}
