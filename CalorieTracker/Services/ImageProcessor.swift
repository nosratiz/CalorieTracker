import UIKit

enum ImageProcessingError: LocalizedError {
    case encodingFailed

    var errorDescription: String? { "The photo couldn't be prepared for analysis." }
}

/// Downscales and JPEG-compresses photos before they're base64-encoded for Claude.
enum ImageProcessor {
    /// Claude gains nothing from images larger than ~1568px on the long edge; smaller saves tokens.
    static func preparedJPEG(from image: UIImage, maxDimension: Int, quality: Double) throws -> Data {
        let resized = resize(image, maxDimension: CGFloat(max(maxDimension, 256)))
        let clampedQuality = min(max(quality, 0.3), 0.95)
        guard let data = resized.jpegData(compressionQuality: clampedQuality) else {
            throw ImageProcessingError.encodingFailed
        }
        return data
    }

    static func thumbnailJPEG(from image: UIImage) -> Data? {
        resize(image, maxDimension: 360).jpegData(compressionQuality: 0.6)
    }

    static func resize(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxDimension, longest > 0 else { return image }

        let scale = maxDimension / longest
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
