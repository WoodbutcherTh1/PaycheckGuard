import CoreGraphics
import Foundation
import Vision

/// Contract for on-device text recognition so the UI and tests do not depend
/// on Vision directly.
protocol ReceiptScanning {
    func recognizedLines(in image: CGImage) async throws -> [String]
}

/// Local-only OCR. Text never leaves the device, images are never persisted,
/// and no network entitlement exists in the app.
struct VisionReceiptScanner: ReceiptScanning {
    let recognitionLanguages: [String]

    init(recognitionLanguages: [String] = ["en-US", "he-IL", "ar-SA"]) {
        self.recognitionLanguages = recognitionLanguages
    }

    func recognizedLines(in image: CGImage) async throws -> [String] {
        let languages = recognitionLanguages
        return try await Task.detached(priority: .userInitiated) {
            try VisionTextRecognizer.lines(in: image, languages: languages)
        }.value
    }
}

enum VisionReceiptScannerError: LocalizedError {
    case recognitionFailed(String)

    var errorDescription: String? {
        String(localized: "error.scan.failed")
    }
}

private enum VisionTextRecognizer {
    static func lines(in image: CGImage, languages: [String]) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = languages
        request.automaticallyDetectsLanguage = true

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch let error {
            throw VisionReceiptScannerError.recognitionFailed(error.localizedDescription)
        }

        let observations = request.results ?? []
        return observations.compactMap { observation in
            observation.topCandidates(1).first?.string
        }
    }
}
