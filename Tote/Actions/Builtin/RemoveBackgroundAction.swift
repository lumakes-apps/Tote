import CoreImage
import ImageIO
import UniformTypeIdentifiers
import Vision

/// 去背：用系統內建的主體辨識（和「照片」App 長按拉出主體同一套），輸出透明背景的 PNG。
/// 全部在本機跑，不用安裝任何東西。
struct RemoveBackgroundAction: ToteAction {
    let id = "image.removeBackground"
    let name = "去背"
    let shortName = "去背"
    let summary = "用 macOS 內建的主體辨識去掉背景，輸出透明背景的 PNG，原檔不動。"
    let icon = "person.and.background.dotted"
    let acceptedTypes: [UTType] = [.image]

    var settings: [ActionSetting] {
        [ActionSetting(key: "crop", title: "裁切到主體範圍", kind: .toggle, defaultValue: .bool(false))]
    }

    func run(_ inputs: [URL], choice: ActionChoice?, context: ActionContext) async throws -> [URL] {
        let crop = context.options.bool("crop") ?? false
        let folder = try Inbox.newFolder()
        do {
            var outputs: [URL] = []
            for (index, input) in inputs.enumerated() {
                try Task.checkCancellation()
                context.report(file: index, of: inputs.count, fraction: 0.1)
                let output = folder.appending(path: "\(input.deletingPathExtension().lastPathComponent)-去背.png")
                try Self.removeBackground(input, to: output, crop: crop)
                outputs.append(output)
                context.report(file: index, of: inputs.count, fraction: 1)
            }
            return outputs
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    static func removeBackground(_ input: URL, to output: URL, crop: Bool) throws {
        // 用 ImageIO 讀，才會套用 EXIF 方向（手機直拍的照片不會轉 90 度）
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw ActionError.failed(input) }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = (properties?[kCGImagePropertyOrientation] as? UInt32)
            .flatMap(CGImagePropertyOrientation.init) ?? .up

        let handler = VNImageRequestHandler(cgImage: image, orientation: orientation)
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])
        guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
            throw ActionError.message("「\(input.lastPathComponent)」裡找不到明顯的主體，無法去背。")
        }
        let masked = try observation.generateMaskedImage(
            ofInstances: observation.allInstances, from: handler, croppedToInstancesExtent: crop)

        let ciImage = CIImage(cvPixelBuffer: masked)
        let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let result = CIContext().createCGImage(ciImage, from: ciImage.extent, format: .RGBA8, colorSpace: space),
              let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw ActionError.failed(input) }
        CGImageDestinationAddImage(destination, result, nil)
        guard CGImageDestinationFinalize(destination) else { throw ActionError.failed(input) }
    }
}
