import UIKit
import Vision

enum ShiftOCRServiceError: LocalizedError {
    case invalidImage
    case noRecognizedText

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "无法读取这张图片"
        case .noRecognizedText:
            return "图片里没有识别到可用的文字"
        }
    }
}

final class ShiftOCRService: @unchecked Sendable {
    private struct TextBox {
        let text: String
        let midY: CGFloat
        let minX: CGFloat
    }

    func recognizeLines(from image: UIImage) async throws -> [String] {
        guard let cgImage = image.cgImage else {
            throw ShiftOCRServiceError.invalidImage
        }
        let orientation = cgOrientation(from: image.imageOrientation)

        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.automaticallyDetectsLanguage = true
            request.minimumTextHeight = 0.008

            let handler = VNImageRequestHandler(
                cgImage: cgImage,
                orientation: orientation,
                options: [:]
            )
            try handler.perform([request])

            let observations = request.results ?? []
            let boxes = observations.compactMap { observation -> TextBox? in
                guard let candidate = observation.topCandidates(1).first else {
                    return nil
                }
                let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else {
                    return nil
                }
                return TextBox(
                    text: text,
                    midY: observation.boundingBox.midY,
                    minX: observation.boundingBox.minX
                )
            }

            guard !boxes.isEmpty else {
                throw ShiftOCRServiceError.noRecognizedText
            }

            let sorted = boxes.sorted { lhs, rhs in
                if abs(lhs.midY - rhs.midY) > 0.015 {
                    return lhs.midY > rhs.midY
                }
                return lhs.minX < rhs.minX
            }

            var rows: [[TextBox]] = []
            for box in sorted {
                if let last = rows.last,
                   let anchor = last.first,
                   abs(anchor.midY - box.midY) <= 0.022 {
                    rows[rows.count - 1].append(box)
                } else {
                    rows.append([box])
                }
            }

            return rows.map { row in
                row.sorted { $0.minX < $1.minX }
                    .map(\.text)
                    .joined(separator: " ")
            }
        }.value
    }

    private func cgOrientation(from orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up:
            return .up
        case .upMirrored:
            return .upMirrored
        case .down:
            return .down
        case .downMirrored:
            return .downMirrored
        case .left:
            return .left
        case .leftMirrored:
            return .leftMirrored
        case .right:
            return .right
        case .rightMirrored:
            return .rightMirrored
        @unknown default:
            return .up
        }
    }
}
