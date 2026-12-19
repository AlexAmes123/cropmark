import AppKit
import CoreGraphics
import CropmarkCore
import Foundation

@MainActor
public enum ClipboardService {
    @discardableResult
    public static func copyImage(_ cgImage: CGImage, backingScale: CGFloat) -> Bool {
        let safeScale = max(1.0, backingScale)
        let dpi = ImageExporter.dpi(forBackingScale: safeScale)
        let pngData = ImageExporter.encode(image: cgImage, format: .png, dpi: dpi)

        let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
        bitmapRep.size = NSSize(
            width: CGFloat(cgImage.width) / safeScale,
            height: CGFloat(cgImage.height) / safeScale
        )
        let tiffData = bitmapRep.tiffRepresentation

        guard pngData != nil || tiffData != nil else {
            return false
        }

        let item = NSPasteboardItem()
        if let pngData {
            item.setData(pngData, forType: .png)
        }
        if let tiffData {
            item.setData(tiffData, forType: .tiff)
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }

    public static func copyText(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    public static func readImage() -> (image: CGImage, backingScale: CGFloat)? {
        let pasteboard = NSPasteboard.general

        if let pngData = pasteboard.data(forType: .png),
           let decoded = FileExportService.decodeImage(from: pngData) {
            return decoded
        }

        if let tiffData = pasteboard.data(forType: .tiff) {
            if let rep = NSBitmapImageRep(data: tiffData), let cgImage = rep.cgImage {
                let inferredScale: CGFloat
                if rep.size.width > 0 {
                    let ratio = CGFloat(cgImage.width) / rep.size.width
                    inferredScale = ratio >= 1.5 ? 2.0 : 1.0
                } else {
                    inferredScale = 1.0
                }
                return (cgImage, inferredScale)
            }
            if let decoded = FileExportService.decodeImage(from: tiffData) {
                return decoded
            }
        }

        let urlOptions: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: urlOptions) as? [URL] {
            for url in urls {
                if let loaded = FileExportService.loadImage(from: url) {
                    return loaded
                }
            }
        }

        if let nsImage = NSImage(pasteboard: pasteboard),
           let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let scale: CGFloat
            if nsImage.size.width > 0 {
                scale = (CGFloat(cgImage.width) / nsImage.size.width) >= 1.5 ? 2.0 : 1.0
            } else {
                scale = 1.0
            }
            return (cgImage, scale)
        }

        return nil
    }
}
