#if canImport(UIKit)
import UIKit
import XCTest
#if canImport(DingLiCore)
@testable import DingLiCore
#endif

final class AgentImageProcessorTests: XCTestCase {
    func testLargeImageIsNormalizedToBoundedJPEGPayload() async throws {
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: 3_200, height: 2_000)
        )
        let image = renderer.image { context in
            let colors = [
                UIColor.systemTeal.cgColor,
                UIColor.systemOrange.cgColor,
                UIColor.systemPurple.cgColor
            ]
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors as CFArray,
                locations: nil
            )!
            context.cgContext.drawLinearGradient(
                gradient,
                start: .zero,
                end: CGPoint(x: 3_200, y: 2_000),
                options: []
            )
            for index in 0..<80 {
                UIColor.white.withAlphaComponent(0.15).setFill()
                context.cgContext.fill(
                    CGRect(
                        x: (index * 53) % 3_000,
                        y: (index * 97) % 1_800,
                        width: 120,
                        height: 80
                    )
                )
            }
        }
        let sourceData = try XCTUnwrap(image.pngData())

        let processed = try await AgentImageProcessor().process(sourceData)
        let payloadData = try XCTUnwrap(
            Data(base64Encoded: processed.payload.dataBase64)
        )
        let outputImage = try XCTUnwrap(UIImage(data: payloadData))

        XCTAssertEqual(processed.payload.mediaType, "image/jpeg")
        XCTAssertEqual(payloadData.prefix(2), Data([0xFF, 0xD8]))
        XCTAssertLessThanOrEqual(
            payloadData.count,
            AgentImageProcessor.maxBytesPerImage
        )
        XCTAssertLessThanOrEqual(
            max(outputImage.size.width, outputImage.size.height),
            1_600.5
        )
        XCTAssertEqual(processed.previewData, payloadData)
    }

    func testNonImageDataIsRejected() async {
        do {
            _ = try await AgentImageProcessor().process(Data("not-an-image".utf8))
            XCTFail("Expected invalid image data to throw")
        } catch let error as AgentImageProcessingError {
            XCTAssertEqual(error.localizedDescription, "无法读取这张图片")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
#endif
