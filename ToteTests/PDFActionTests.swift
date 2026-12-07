import AppKit
import PDFKit
import Testing
import UniformTypeIdentifiers
@testable import Tote

struct PDFActionTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "tote-pdf-\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// 產生一份有 `pages` 頁的 PDF
    private func makePDF(_ name: String, pages: Int) throws -> URL {
        let document = PDFDocument()
        for index in 0..<pages {
            let image = NSImage(size: NSSize(width: 200, height: 300), flipped: false) { rect in
                NSColor.white.setFill(); rect.fill()
                NSString(string: "\(index + 1)").draw(at: NSPoint(x: 80, y: 140), withAttributes: [.font: NSFont.systemFont(ofSize: 40)])
                return true
            }
            document.insert(PDFPage(image: image)!, at: index)
        }
        let url = folder.appending(path: name)
        #expect(document.write(to: url))
        return url
    }

    private func makePNG(_ name: String) throws -> URL {
        let image = NSImage(size: NSSize(width: 400, height: 200), flipped: false) { rect in
            NSColor.systemBlue.setFill(); rect.fill(); return true
        }
        let url = folder.appending(path: name)
        let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
        try rep.representation(using: .png, properties: [:])!.write(to: url)
        return url
    }

    @Test("合併：兩份 PDF 加一張圖片，依順序變成一份")
    func mergesInOrder() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = try makePDF("a.pdf", pages: 2), b = try makePDF("b.pdf", pages: 3), image = try makePNG("c.png")
        let outputs = try await MergePDFAction().run([a, image, b], choice: nil, context: ActionContext(options: ActionOptions()))
        let output = try #require(outputs.first)
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        #expect(output.lastPathComponent == "a-合併.pdf")
        #expect(PDFDocument(url: output)?.pageCount == 6)
    }

    @Test("合併：只有一份 PDF 不適用，單張圖片可以轉成 PDF")
    func mergeApplicability() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let pdf = try makePDF("a.pdf", pages: 1), image = try makePNG("c.png")
        #expect(!MergePDFAction().accepts([pdf]))
        #expect(MergePDFAction().accepts([image]))
        #expect(MergePDFAction().accepts([pdf, pdf]))
    }

    @Test("轉圖片：每頁一張，144 dpi 是兩倍大")
    func rendersEachPage() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let pdf = try makePDF("doc.pdf", pages: 3)
        let outputs = try await PDFToImagesAction().run(
            [pdf], choice: ActionChoice(id: UTType.png.identifier, title: ""),
            context: ActionContext(options: ActionOptions(values: ["dpi": .string("144")])))
        defer { outputs.first.map { try? FileManager.default.removeItem(at: $0.deletingLastPathComponent()) } }
        #expect(outputs.map(\.lastPathComponent) == ["doc-1.png", "doc-2.png", "doc-3.png"])
        let image = try #require(NSImage(contentsOf: outputs[0])?.representations.first)
        #expect(image.pixelsWide == 400)
        #expect(image.pixelsHigh == 600)
    }
}

struct BentoPDFTests {
    private let a = URL(filePath: "/tmp/a.pdf"), b = URL(filePath: "/tmp/b.pdf")

    @Test("只吃 PDF；合併要兩個以上的 PDF 才列出")
    func toolsDependOnInputs() {
        let action = BentoPDFAction()
        #expect(action.accepts([a]))
        #expect(!action.accepts([URL(filePath: "/tmp/c.png")]))
        #expect(!BentoPDFAction.tools(for: [a]).contains { $0.id == "merge-pdf" })
        #expect(BentoPDFAction.tools(for: [a, b]).first?.id == "merge-pdf")
    }

    @Test("工具網址固定用 zh-TW")
    func urls() {
        #expect(BentoPDFAction.url(for: "compress-pdf").absoluteString == "https://www.bentopdf.com/zh-TW/compress-pdf")
        #expect(BentoPDFAction.url(for: BentoPDFAction.home).absoluteString == "https://www.bentopdf.com/zh-TW")
    }
}
