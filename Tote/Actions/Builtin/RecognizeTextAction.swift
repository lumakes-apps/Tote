import AppKit
import UniformTypeIdentifiers
import Vision

/// 辨識圖片裡的文字（OCR），用系統內建的 Vision，全部在本機跑。
/// 可以直接複製到剪貼簿，或存成文字檔放回暫存框。
struct RecognizeTextAction: ToteAction {
    let id = "image.recognizeText"
    let name = "辨識文字"
    let shortName = "辨識文字"
    let summary = "用 macOS 內建的文字辨識讀出圖片裡的文字，複製到剪貼簿或存成文字檔。"
    let icon = "text.viewfinder"
    let acceptedTypes: [UTType] = [.image]

    static let copy = ActionChoice(id: "copy", title: "複製文字")
    static let save = ActionChoice(id: "save", title: "存成文字檔")

    func choices(for inputs: [URL]) -> [ActionChoice] {
        [Self.copy, Self.save]
    }

    private static let languageChoices = [
        ActionChoice(id: "auto", title: "自動偵測"),
        ActionChoice(id: "zh-Hant", title: "繁體中文優先"),
        ActionChoice(id: "zh-Hans", title: "簡體中文優先"),
        ActionChoice(id: "en-US", title: "英文優先"),
        ActionChoice(id: "ja-JP", title: "日文優先"),
    ]

    var settings: [ActionSetting] {
        [ActionSetting(key: "language", title: "辨識語言", kind: .picker(Self.languageChoices),
                       defaultValue: .string("zh-Hant"))]
    }

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        let language = context.options.string("language") ?? "zh-Hant"
        var texts: [(url: URL, text: String)] = []
        for (index, input) in inputs.enumerated() {
            try Task.checkCancellation()
            context.report(file: index, of: inputs.count, fraction: 0.1)
            let text = try Self.recognize(input, language: language)
            if !text.isEmpty { texts.append((input, text)) }
            context.report(file: index, of: inputs.count, fraction: 1)
        }
        guard !texts.isEmpty else { throw ActionError.message("圖片裡沒有找到文字。") }

        if choice == Self.save {
            let folder = try Inbox.newFolder()
            return try texts.map { item in
                let url = folder.appending(path: "\(item.url.deletingPathExtension().lastPathComponent).txt")
                try item.text.write(to: url, atomically: true, encoding: .utf8)
                return url
            }
        }

        let joined = texts.map(\.text).joined(separator: "\n\n")
        await MainActor.run {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(joined, forType: .string)
        }
        context.notify("已複製 \(joined.count) 字")
        return []
    }

    static func recognize(_ input: URL, language: String) throws -> String {
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw ActionError.failed(input) }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = (properties?[kCGImagePropertyOrientation] as? UInt32)
            .flatMap(CGImagePropertyOrientation.init) ?? .up

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        if language == "auto" {
            request.automaticallyDetectsLanguage = true
        } else {
            // 指定的語言排第一，其他常用語言也留著，混排的圖片才讀得出來
            let others = ["zh-Hant", "zh-Hans", "en-US", "ja-JP"].filter { $0 != language }
            request.recognitionLanguages = [language] + others
        }
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        return (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }
}
