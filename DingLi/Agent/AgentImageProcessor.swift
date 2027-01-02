import UIKit

enum AgentImageProcessingError: LocalizedError {
    case unreadableImage
    case compressionFailed
    case imageTooLarge

    var errorDescription: String? {
        switch self {
        case .unreadableImage:
            return "无法读取这张图片"
        case .compressionFailed:
            return "图片处理失败，请更换一张图片"
        case .imageTooLarge:
            return "单张图片处理后仍超过 2 MB，请裁剪后重试"
        }
    }
}

struct ProcessedAgentImage: Sendable {
    let payload: AgentImagePayload
    let previewData: Data
}

final class AgentImageProcessor: @unchecked Sendable {
    static let maxImageCount = 3
    static let maxBytesPerImage = 2_000_000
    static let maxTotalBytes = 5_000_000

    func process(_ data: Data) async throws -> ProcessedAgentImage {
        try await Task.detached(priority: .userInitiated) {
            try Self.processSynchronously(data)
        }.value
    }

    private static func processSynchronously(_ data: Data) throws -> ProcessedAgentImage {
        guard let source = UIImage(data: data),
              source.size.width > 0,
              source.size.height > 0 else {
            throw AgentImageProcessingError.unreadableImage
        }

        let attempts: [(maxDimension: CGFloat, quality: CGFloat)] = [
            (1_600, 0.78),
            (1_600, 0.62),
            (1_280, 0.58),
            (1_024, 0.5),
            (768, 0.4)
        ]

        for attempt in attempts {
            let targetSize = fittedSize(
                for: source.size,
                maxDimension: attempt.maxDimension
            )
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
            let normalized = renderer.image { context in
                UIColor.white.setFill()
                context.cgContext.fill(CGRect(origin: .zero, size: targetSize))
                source.draw(in: CGRect(origin: .zero, size: targetSize))
            }
            guard let jpeg = normalized.jpegData(compressionQuality: attempt.quality) else {
                continue
            }
            if jpeg.count <= maxBytesPerImage {
                return ProcessedAgentImage(
                    payload: AgentImagePayload(mediaType: "image/jpeg", data: jpeg),
                    previewData: jpeg
                )
            }
        }

        throw AgentImageProcessingError.imageTooLarge
    }

    private static func fittedSize(
        for size: CGSize,
        maxDimension: CGFloat
    ) -> CGSize {
        let longest = max(size.width, size.height)
        let scale = min(1, maxDimension / longest)
        return CGSize(
            width: max(1, floor(size.width * scale)),
            height: max(1, floor(size.height * scale))
        )
    }
}
