import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ExportFormat: Sendable, Equatable, Hashable, Codable {
    case png
    case jpeg(quality: Double)

    public var fileExtension: String {
        switch self {
        case .png: "png"
        case .jpeg: "jpg"
        }
    }

    public var utType: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        }
    }
}

public enum ImageExporter {
    public static func dpi(forBackingScale backingScale: CGFloat) -> Double {
        72.0 * Double(max(1.0, backingScale))
    }

    public static func encode(
        image: CGImage,
        format: ExportFormat,
        dpi: Double = 144.0
    ) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            format.utType.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        let safeDPI = max(72.0, dpi)
        var properties: [CFString: Any] = [
            kCGImagePropertyDPIWidth: safeDPI,
            kCGImagePropertyDPIHeight: safeDPI
        ]

        switch format {
        case .png:
            let pixelsPerMeter = Int((safeDPI / 0.0254).rounded())
            properties[kCGImagePropertyPNGDictionary] = [
                kCGImagePropertyPNGXPixelsPerMeter: pixelsPerMeter,
                kCGImagePropertyPNGYPixelsPerMeter: pixelsPerMeter
            ]
        case let .jpeg(quality):
            let clampedQuality = min(max(quality, 0.05), 1.0)
            properties[kCGImageDestinationLossyCompressionQuality] = clampedQuality
        }

        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return data as Data
    }

    public static func defaultFilename(
        date: Date = Date(),
        format: ExportFormat = .png,
        timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let timestamp = formatter.string(from: date)
        return "Cropmark \(timestamp).\(format.fileExtension)"
    }
}
