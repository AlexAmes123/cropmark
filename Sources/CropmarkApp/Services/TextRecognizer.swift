import CoreGraphics
import Foundation
import Vision

public enum OCRServiceError: Error, LocalizedError, Sendable {
    case noTextFound
    case recognitionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noTextFound:
            return "No text was detected in the image."
        case let .recognitionFailed(reason):
            return "Text recognition failed: \(reason)"
        }
    }
}

public enum TextRecognizer {
    public static func recognizeText(in cgImage: CGImage) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                throw OCRServiceError.recognitionFailed(error.localizedDescription)
            }

            guard let observations = request.results, !observations.isEmpty else {
                throw OCRServiceError.noTextFound
            }

            let lines = observations.compactMap { observation -> String? in
                guard let candidate = observation.topCandidates(1).first?.string else {
                    return nil
                }
                let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }

            guard !lines.isEmpty else {
                throw OCRServiceError.noTextFound
            }

            return lines.joined(separator: "\n")
        }.value
    }
}
