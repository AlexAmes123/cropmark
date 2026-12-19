import AppKit
import CoreGraphics
import CropmarkCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum FileExportError: Error, LocalizedError, Sendable {
    case encodingFailed
    case directoryUnavailable
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "Could not encode image data."
        case .directoryUnavailable:
            return "Could not resolve the destination folder."
        case let .writeFailed(reason):
            return "Could not save image: \(reason)"
        }
    }
}

@MainActor
public enum FileExportService {
    static let defaultJPEGQuality: Double = 0.92
    private static let tempDragFolderName = "cropmark-drag"

    @discardableResult
    public static func quickSave(
        _ cgImage: CGImage,
        backingScale: CGFloat,
        directory: URL? = nil,
        format: ExportFormat = .png
    ) throws -> URL {
        let targetDirectory: URL
        if let directory {
            targetDirectory = directory
        } else if let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first {
            targetDirectory = desktop
        } else {
            throw FileExportError.directoryUnavailable
        }

        do {
            try FileManager.default.createDirectory(
                at: targetDirectory,
                withIntermediateDirectories: true,
                attributes: nil
            )
        } catch {
            throw FileExportError.writeFailed(error.localizedDescription)
        }

        let baseFilename = ImageExporter.defaultFilename(date: Date(), format: format)
        let destinationURL = uniqueURL(in: targetDirectory, preferredFilename: baseFilename)
        let dpi = ImageExporter.dpi(forBackingScale: backingScale)

        guard let data = ImageExporter.encode(image: cgImage, format: format, dpi: dpi) else {
            throw FileExportError.encodingFailed
        }

        do {
            try data.write(to: destinationURL, options: .atomic)
        } catch {
            throw FileExportError.writeFailed(error.localizedDescription)
        }

        return destinationURL
    }

    @discardableResult
    public static func exportWithSavePanel(
        _ cgImage: CGImage,
        backingScale: CGFloat,
        from window: NSWindow?,
        defaultFormat: ExportFormat = .png
    ) -> URL? {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = "Export Screenshot"
        panel.prompt = "Export"
        panel.allowedContentTypes = [defaultFormat.utType]
        panel.nameFieldStringValue = ImageExporter.defaultFilename(date: Date(), format: defaultFormat)

        let accessory = SavePanelAccessoryController(
            panel: panel,
            initialFormat: defaultFormat,
            sourceBackingScale: max(1.0, backingScale)
        )
        panel.accessoryView = accessory.view

        if let window {
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)

        guard panel.runModal() == .OK, let url = panel.url else {
            return nil
        }

        let selectedFormat = accessory.selectedFormat
        let selectedScale = accessory.selectedScale
        let exportImage: CGImage
        let exportScale: CGFloat

        if selectedScale == 1.0, backingScale > 1.01 {
            exportImage = downscaleToStandard(cgImage, fromBackingScale: backingScale) ?? cgImage
            exportScale = 1.0
        } else {
            exportImage = cgImage
            exportScale = max(1.0, backingScale)
        }

        let dpi = ImageExporter.dpi(forBackingScale: exportScale)
        guard let data = ImageExporter.encode(image: exportImage, format: selectedFormat, dpi: dpi) else {
            return nil
        }

        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    public static func writeTempDragFile(_ cgImage: CGImage, backingScale: CGFloat) -> URL? {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(tempDragFolderName, isDirectory: true)

        do {
            try FileManager.default.createDirectory(
                at: folder,
                withIntermediateDirectories: true,
                attributes: nil
            )
        } catch {
            return nil
        }

        pruneStaleDragFiles(in: folder)

        let filename = ImageExporter.defaultFilename(date: Date(), format: .png)
        let destination = uniqueURL(in: folder, preferredFilename: filename)
        let dpi = ImageExporter.dpi(forBackingScale: backingScale)

        guard let data = ImageExporter.encode(image: cgImage, format: .png, dpi: dpi) else {
            return nil
        }

        do {
            try data.write(to: destination, options: .atomic)
            return destination
        } catch {
            return nil
        }
    }

    public static func loadImage(from url: URL) -> (image: CGImage, backingScale: CGFloat)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        return decodeImage(from: source, filename: url.lastPathComponent)
    }

    static func decodeImage(from data: Data) -> (image: CGImage, backingScale: CGFloat)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return decodeImage(from: source, filename: nil)
    }

    // MARK: - Helpers

    private static func decodeImage(
        from source: CGImageSource,
        filename: String?
    ) -> (image: CGImage, backingScale: CGFloat)? {
        guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        var dpi: Double = 72.0
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            if let widthDPI = properties[kCGImagePropertyDPIWidth] as? NSNumber {
                dpi = max(dpi, widthDPI.doubleValue)
            }
            if let heightDPI = properties[kCGImagePropertyDPIHeight] as? NSNumber {
                dpi = max(dpi, heightDPI.doubleValue)
            }
        }

        let hasRetinaFilename = filename?.localizedCaseInsensitiveContains("@2x") ?? false
        let scale: CGFloat = (dpi >= 144.0 || hasRetinaFilename) ? 2.0 : 1.0
        return (cgImage, scale)
    }

    private static func uniqueURL(in directory: URL, preferredFilename: String) -> URL {
        let initial = directory.appendingPathComponent(preferredFilename)
        if !FileManager.default.fileExists(atPath: initial.path) {
            return initial
        }

        let nsName = preferredFilename as NSString
        let ext = nsName.pathExtension
        let stem = nsName.deletingPathExtension

        var counter = 2
        while counter < 10_000 {
            let candidateName = ext.isEmpty ? "\(stem)-\(counter)" : "\(stem)-\(counter).\(ext)"
            let candidate = directory.appendingPathComponent(candidateName)
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            counter += 1
        }

        let fallback = ext.isEmpty ? "\(stem)-\(UUID().uuidString)" : "\(stem)-\(UUID().uuidString).\(ext)"
        return directory.appendingPathComponent(fallback)
    }

    private static func downscaleToStandard(_ image: CGImage, fromBackingScale scale: CGFloat) -> CGImage? {
        let safeScale = max(1.0, scale)
        let targetWidth = max(1, Int((CGFloat(image.width) / safeScale).rounded()))
        let targetHeight = max(1, Int((CGFloat(image.height) / safeScale).rounded()))

        let colorSpace = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: nil,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
        return context.makeImage()
    }

    private static func pruneStaleDragFiles(in folder: URL) {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let cutoff = Date().addingTimeInterval(-3600)
        for fileURL in urls {
            let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey])
            if let modified = values?.contentModificationDate, modified < cutoff {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
    }
}

@MainActor
private final class SavePanelAccessoryController: NSObject {
    let view: NSView
    private weak var panel: NSSavePanel?
    private let formatControl: NSSegmentedControl
    private let scaleControl: NSSegmentedControl
    private let sourceBackingScale: CGFloat

    var selectedFormat: ExportFormat {
        formatControl.selectedSegment == 1 ? .jpeg(quality: FileExportService.defaultJPEGQuality) : .png
    }

    var selectedScale: CGFloat {
        scaleControl.selectedSegment == 1 ? 1.0 : sourceBackingScale
    }

    init(panel: NSSavePanel, initialFormat: ExportFormat, sourceBackingScale: CGFloat) {
        self.panel = panel
        self.sourceBackingScale = sourceBackingScale

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 54))

        let formatLabel = NSTextField(labelWithString: "Format:")
        formatLabel.font = .systemFont(ofSize: 12, weight: .medium)
        formatLabel.textColor = .secondaryLabelColor

        let formatControl = NSSegmentedControl(
            labels: ["PNG", "JPEG (92%)"],
            trackingMode: .selectOne,
            target: nil,
            action: nil
        )
        switch initialFormat {
        case .png:
            formatControl.selectedSegment = 0
        case .jpeg:
            formatControl.selectedSegment = 1
        }
        self.formatControl = formatControl

        let scaleLabel = NSTextField(labelWithString: "Resolution:")
        scaleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        scaleLabel.textColor = .secondaryLabelColor

        let retinaTitle = sourceBackingScale >= 2.0 ? "2x Retina" : "Original"
        let scaleControl = NSSegmentedControl(
            labels: [retinaTitle, "1x Standard"],
            trackingMode: .selectOne,
            target: nil,
            action: nil
        )
        scaleControl.selectedSegment = sourceBackingScale > 1.01 ? 0 : 1
        scaleControl.isEnabled = sourceBackingScale > 1.01
        self.scaleControl = scaleControl

        let stack = NSStackView(views: [formatLabel, formatControl, scaleLabel, scaleControl])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 10
        stack.setCustomSpacing(20, after: formatControl)
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])

        self.view = container
        super.init()

        formatControl.target = self
        formatControl.action = #selector(formatChanged)
    }

    @objc
    private func formatChanged() {
        guard let panel else { return }
        let format = selectedFormat
        panel.allowedContentTypes = [format.utType]

        let currentName = panel.nameFieldStringValue as NSString
        let stem = currentName.deletingPathExtension
        if !stem.isEmpty {
            panel.nameFieldStringValue = "\(stem).\(format.fileExtension)"
        }
    }
}
