import CoreGraphics
import Foundation

public struct WindowCandidate: Sendable, Equatable, Hashable, Identifiable {
    public let id: UInt32
    public let title: String
    public let ownerName: String
    public let frame: ImageRect

    public init(id: UInt32, title: String, ownerName: String, frame: ImageRect) {
        self.id = id
        self.title = title
        self.ownerName = ownerName
        self.frame = frame.normalized
    }
}

public enum CaptureOverlayPhase: Sendable, Equatable {
    case idle
    case windowHover(WindowCandidate?)
    case selecting(anchor: ImagePoint, current: ImagePoint, squareLock: Bool)
    case repositioning(rect: ImageRect, cursorOffset: ImagePoint)
}

public enum CaptureSelectionResult: Sendable, Equatable {
    case region(ImageRect)
    case window(WindowCandidate)
    case cancelled
}

public struct CaptureSessionState: Sendable, Equatable {
    public var displayBounds: ImageRect
    public var windows: [WindowCandidate]
    public var cursorLocation: ImagePoint
    public var phase: CaptureOverlayPhase
    public var result: CaptureSelectionResult?

    public init(
        displayBounds: ImageRect,
        windows: [WindowCandidate] = [],
        cursorLocation: ImagePoint = .zero,
        phase: CaptureOverlayPhase = .idle,
        result: CaptureSelectionResult? = nil
    ) {
        self.displayBounds = displayBounds.normalized
        self.windows = windows
        self.cursorLocation = cursorLocation
        self.phase = phase
        self.result = result
    }

    public var activeSelectionRect: ImageRect? {
        switch phase {
        case .idle:
            return nil
        case let .windowHover(window):
            return window?.frame
        case let .selecting(anchor, current, squareLock):
            let raw = squareLock
                ? ImageRect.square(from: anchor, to: current)
                : ImageRect(from: anchor, to: current)
            return raw.clamped(to: displayBounds)
        case let .repositioning(rect, _):
            return rect
        }
    }

    public func window(at point: ImagePoint) -> WindowCandidate? {
        windows.first { $0.frame.contains(point) }
    }
}

public enum CaptureOverlayAction: Sendable, Equatable {
    case mouseMoved(to: ImagePoint)
    case mouseDown(at: ImagePoint, shiftPressed: Bool = false)
    case mouseDragged(to: ImagePoint, shiftPressed: Bool = false)
    case mouseUp(at: ImagePoint, shiftPressed: Bool = false)
    case spaceDown
    case spaceUp
    case escapePressed
}

public enum CaptureSessionReducer {
    public static let minimumSelectionExtent: CGFloat = 4

    public static func reduce(
        state: CaptureSessionState,
        action: CaptureOverlayAction
    ) -> CaptureSessionState {
        var next = state
        guard next.result == nil else {
            return next
        }

        switch action {
        case let .mouseMoved(point):
            let clamped = point.clamped(to: next.displayBounds)
            next.cursorLocation = clamped
            if case .windowHover = next.phase {
                next.phase = .windowHover(next.window(at: clamped))
            }

        case let .mouseDown(point, shiftPressed):
            let clamped = point.clamped(to: next.displayBounds)
            next.cursorLocation = clamped
            switch next.phase {
            case .idle:
                next.phase = .selecting(anchor: clamped, current: clamped, squareLock: shiftPressed)
            case .windowHover:
                next.phase = .windowHover(next.window(at: clamped))
            case .selecting, .repositioning:
                break
            }

        case let .mouseDragged(point, shiftPressed):
            let clamped = point.clamped(to: next.displayBounds)
            next.cursorLocation = clamped
            switch next.phase {
            case let .selecting(anchor, _, _):
                next.phase = .selecting(anchor: anchor, current: clamped, squareLock: shiftPressed)
            case let .repositioning(rect, cursorOffset):
                let desiredOrigin = ImagePoint(
                    x: clamped.x - cursorOffset.x,
                    y: clamped.y - cursorOffset.y
                )
                let delta = desiredOrigin - rect.origin
                let moved = rect.translatedClamped(by: delta, inside: next.displayBounds)
                next.phase = .repositioning(rect: moved, cursorOffset: cursorOffset)
            case .windowHover:
                next.phase = .windowHover(next.window(at: clamped))
            case .idle:
                break
            }

        case let .mouseUp(point, shiftPressed):
            let clamped = point.clamped(to: next.displayBounds)
            next.cursorLocation = clamped
            switch next.phase {
            case let .selecting(anchor, _, _):
                let raw = shiftPressed
                    ? ImageRect.square(from: anchor, to: clamped)
                    : ImageRect(from: anchor, to: clamped)
                let finalRect = raw.clamped(to: next.displayBounds)
                if finalRect.width < minimumSelectionExtent || finalRect.height < minimumSelectionExtent {
                    next.result = .cancelled
                } else {
                    next.result = .region(finalRect)
                }
                next.phase = .idle

            case let .repositioning(rect, _):
                if rect.width < minimumSelectionExtent || rect.height < minimumSelectionExtent {
                    next.result = .cancelled
                } else {
                    next.result = .region(rect)
                }
                next.phase = .idle

            case let .windowHover(hovered):
                if let target = next.window(at: clamped) ?? hovered {
                    next.result = .window(target)
                } else {
                    next.result = .cancelled
                }
                next.phase = .idle

            case .idle:
                next.result = .cancelled
            }

        case .spaceDown:
            switch next.phase {
            case .idle:
                next.phase = .windowHover(next.window(at: next.cursorLocation))
            case .windowHover:
                next.phase = .idle
            case let .selecting(anchor, current, squareLock):
                let raw = squareLock
                    ? ImageRect.square(from: anchor, to: current)
                    : ImageRect(from: anchor, to: current)
                let rect = raw.clamped(to: next.displayBounds)
                let offset = ImagePoint(
                    x: next.cursorLocation.x - rect.x,
                    y: next.cursorLocation.y - rect.y
                )
                next.phase = .repositioning(rect: rect, cursorOffset: offset)
            case .repositioning:
                break
            }

        case .spaceUp:
            if case let .repositioning(rect, cursorOffset) = next.phase {
                // Anchor on the corner opposite the cursor so continuing to drag
                // resumes smoothly from the moved box without changing its dimensions.
                let anchorX = cursorOffset.x < rect.width * 0.5 ? rect.maxX : rect.minX
                let anchorY = cursorOffset.y < rect.height * 0.5 ? rect.maxY : rect.minY
                let currentX = anchorX == rect.minX ? rect.maxX : rect.minX
                let currentY = anchorY == rect.minY ? rect.maxY : rect.minY
                next.phase = .selecting(
                    anchor: ImagePoint(x: anchorX, y: anchorY),
                    current: ImagePoint(x: currentX, y: currentY),
                    squareLock: false
                )
            }

        case .escapePressed:
            next.phase = .idle
            next.result = .cancelled
        }

        return next
    }
}

public enum PixelColorSampler {
    public static func sample(image: CGImage, at point: ImagePoint) -> RGBAColor? {
        let px = Int(floor(point.x))
        let py = Int(floor(point.y))
        guard px >= 0, py >= 0, px < image.width, py < image.height else {
            return nil
        }

        let cropRect = CGRect(x: px, y: py, width: 1, height: 1)
        guard let pixelImage = image.cropping(to: cropRect) else {
            return nil
        }

        var rgba = [UInt8](repeating: 0, count: 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: &rgba,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.setBlendMode(.copy)
        context.draw(pixelImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))

        let alpha = CGFloat(rgba[3]) / 255.0
        if alpha <= 0 {
            return RGBAColor(red: 0, green: 0, blue: 0, alpha: 0)
        }

        // Un-premultiply so callers receive true sRGB channel values.
        let r = min(1.0, (CGFloat(rgba[0]) / 255.0) / alpha)
        let g = min(1.0, (CGFloat(rgba[1]) / 255.0) / alpha)
        let b = min(1.0, (CGFloat(rgba[2]) / 255.0) / alpha)
        return RGBAColor(red: r, green: g, blue: b, alpha: alpha)
    }
}
