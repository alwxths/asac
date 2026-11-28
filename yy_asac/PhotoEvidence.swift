import SwiftUI
import UIKit
import Vision

enum PhotoEvidence {
    static func optimizedJPEG(from data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let maxDimension: CGFloat = 1000
        let scale = min(1, maxDimension / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.68)
    }
}

enum VisionPhotoMatcher {
    static func distance(between firstData: Data, and secondData: Data) async -> Float? {
        await Task.detached(priority: .userInitiated) {
            guard let first = featurePrint(from: firstData),
                  let second = featurePrint(from: secondData) else { return nil }
            var distance: Float = 0
            do {
                try first.computeDistance(&distance, to: second)
                return distance
            } catch {
                return nil
            }
        }.value
    }

    private static func featurePrint(from data: Data) -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        request.imageCropAndScaleOption = .scaleFit
        let handler = VNImageRequestHandler(data: data)
        do {
            try handler.perform([request])
            return request.results?.first
        } catch {
            return nil
        }
    }
}
