import CoreGraphics
import Foundation

public enum ResizeHandle: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left

    public var isCorner: Bool {
        switch self {
        case .topLeft, .topRight, .bottomRight, .bottomLeft:
            true
        case .top, .right, .bottom, .left:
            false
        }
    }

    public var opposite: ResizeHandle {
        switch self {
        case .topLeft: .bottomRight
        case .top: .bottom
        case .topRight: .bottomLeft
        case .right: .left
        case .bottomRight: .topLeft
        case .bottom: .top
        case .bottomLeft: .topRight
        case .left: .right
        }
    }
}

public struct ImagePoint: Sendable, Equatable, Hashable, Codable {
    public var x: CGFloat
    public var y: CGFloat

    public static let zero = ImagePoint(x: 0, y: 0)

    public init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }

    public init(_ cgPoint: CGPoint) {
        self.x = cgPoint.x
        self.y = cgPoint.y
    }

    public var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }

    public func offsetBy(dx: CGFloat, dy: CGFloat) -> ImagePoint {
        ImagePoint(x: x + dx, y: y + dy)
    }

    public func distance(to other: ImagePoint) -> CGFloat {
        hypot(other.x - x, other.y - y)
    }

    public func midpoint(to other: ImagePoint) -> ImagePoint {
        ImagePoint(x: (x + other.x) * 0.5, y: (y + other.y) * 0.5)
    }

    public func clamped(to rect: ImageRect) -> ImagePoint {
        let normalized = rect.normalized
        return ImagePoint(
            x: min(max(x, normalized.minX), normalized.maxX),
            y: min(max(y, normalized.minY), normalized.maxY)
        )
    }

    public static func + (lhs: ImagePoint, rhs: ImagePoint) -> ImagePoint {
        ImagePoint(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    public static func - (lhs: ImagePoint, rhs: ImagePoint) -> ImagePoint {
        ImagePoint(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }
}

public struct ImageSize: Sendable, Equatable, Hashable, Codable {
    public var width: CGFloat
    public var height: CGFloat

    public static let zero = ImageSize(width: 0, height: 0)

    public init(width: CGFloat, height: CGFloat) {
        self.width = width
        self.height = height
    }

    public init(_ cgSize: CGSize) {
        self.width = cgSize.width
        self.height = cgSize.height
    }

    public var cgSize: CGSize {
        CGSize(width: width, height: height)
    }

    public var isEmpty: Bool {
        width <= 0 || height <= 0
    }

    public var aspectRatio: CGFloat {
        guard height > 0 else { return 1 }
        return width / height
    }

    public var clampedNonNegative: ImageSize {
        ImageSize(width: max(0, width), height: max(0, height))
    }
}

public struct ImageRect: Sendable, Equatable, Hashable, Codable {
    public var origin: ImagePoint
    public var size: ImageSize

    public static let zero = ImageRect(origin: .zero, size: .zero)

    public init(origin: ImagePoint, size: ImageSize) {
        self.origin = origin
        self.size = size
    }

    public init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        self.origin = ImagePoint(x: x, y: y)
        self.size = ImageSize(width: width, height: height)
    }

    public init(from first: ImagePoint, to second: ImagePoint) {
        let minX = min(first.x, second.x)
        let minY = min(first.y, second.y)
        let width = abs(second.x - first.x)
        let height = abs(second.y - first.y)
        self.origin = ImagePoint(x: minX, y: minY)
        self.size = ImageSize(width: width, height: height)
    }

    public init(_ cgRect: CGRect) {
        self.origin = ImagePoint(cgRect.origin)
        self.size = ImageSize(cgRect.size)
    }

    public var x: CGFloat { origin.x }
    public var y: CGFloat { origin.y }
    public var width: CGFloat { size.width }
    public var height: CGFloat { size.height }

    public var minX: CGFloat { min(origin.x, origin.x + size.width) }
    public var maxX: CGFloat { max(origin.x, origin.x + size.width) }
    public var midX: CGFloat { (minX + maxX) * 0.5 }

    public var minY: CGFloat { min(origin.y, origin.y + size.height) }
    public var maxY: CGFloat { max(origin.y, origin.y + size.height) }
    public var midY: CGFloat { (minY + maxY) * 0.5 }

    public var center: ImagePoint {
        ImagePoint(x: midX, y: midY)
    }

    public var cgRect: CGRect {
        CGRect(origin: origin.cgPoint, size: size.cgSize)
    }

    public var isEmpty: Bool {
        abs(size.width) <= 0 || abs(size.height) <= 0
    }

    public var normalized: ImageRect {
        ImageRect(
            x: minX,
            y: minY,
            width: abs(size.width),
            height: abs(size.height)
        )
    }

    public func clamped(to bounds: ImageRect) -> ImageRect {
        let normSelf = normalized
        let normBounds = bounds.normalized
        let clampedMinX = min(max(normSelf.minX, normBounds.minX), normBounds.maxX)
        let clampedMinY = min(max(normSelf.minY, normBounds.minY), normBounds.maxY)
        let clampedMaxX = min(max(normSelf.maxX, normBounds.minX), normBounds.maxX)
        let clampedMaxY = min(max(normSelf.maxY, normBounds.minY), normBounds.maxY)
        return ImageRect(
            x: clampedMinX,
            y: clampedMinY,
            width: max(0, clampedMaxX - clampedMinX),
            height: max(0, clampedMaxY - clampedMinY)
        )
    }

    public func translated(by delta: ImagePoint) -> ImageRect {
        ImageRect(origin: origin + delta, size: size)
    }

    public func translatedClamped(by delta: ImagePoint, inside bounds: ImageRect) -> ImageRect {
        let normSelf = normalized
        let normBounds = bounds.normalized
        let width = min(normSelf.width, normBounds.width)
        let height = min(normSelf.height, normBounds.height)
        let minOriginX = normBounds.minX
        let maxOriginX = max(normBounds.minX, normBounds.maxX - width)
        let minOriginY = normBounds.minY
        let maxOriginY = max(normBounds.minY, normBounds.maxY - height)
        let clampedX = min(max(normSelf.x + delta.x, minOriginX), maxOriginX)
        let clampedY = min(max(normSelf.y + delta.y, minOriginY), maxOriginY)
        return ImageRect(x: clampedX, y: clampedY, width: width, height: height)
    }

    public func insetBy(dx: CGFloat, dy: CGFloat) -> ImageRect {
        let norm = normalized
        let newWidth = max(0, norm.width - dx * 2)
        let newHeight = max(0, norm.height - dy * 2)
        let newX = norm.x + (norm.width - newWidth) * 0.5
        let newY = norm.y + (norm.height - newHeight) * 0.5
        return ImageRect(x: newX, y: newY, width: newWidth, height: newHeight)
    }

    public func outsetBy(dx: CGFloat, dy: CGFloat) -> ImageRect {
        let norm = normalized
        return ImageRect(
            x: norm.x - dx,
            y: norm.y - dy,
            width: norm.width + dx * 2,
            height: norm.height + dy * 2
        )
    }

    public func contains(_ point: ImagePoint) -> Bool {
        let norm = normalized
        return point.x >= norm.minX
            && point.x <= norm.maxX
            && point.y >= norm.minY
            && point.y <= norm.maxY
    }

    public func intersects(_ other: ImageRect) -> Bool {
        let a = normalized
        let b = other.normalized
        return a.minX < b.maxX && a.maxX > b.minX && a.minY < b.maxY && a.maxY > b.minY
    }

    public func union(_ other: ImageRect) -> ImageRect {
        let a = normalized
        let b = other.normalized
        let uMinX = min(a.minX, b.minX)
        let uMinY = min(a.minY, b.minY)
        let uMaxX = max(a.maxX, b.maxX)
        let uMaxY = max(a.maxY, b.maxY)
        return ImageRect(x: uMinX, y: uMinY, width: uMaxX - uMinX, height: uMaxY - uMinY)
    }

    public func handlePoint(for handle: ResizeHandle) -> ImagePoint {
        let norm = normalized
        switch handle {
        case .topLeft:
            return ImagePoint(x: norm.minX, y: norm.minY)
        case .top:
            return ImagePoint(x: norm.midX, y: norm.minY)
        case .topRight:
            return ImagePoint(x: norm.maxX, y: norm.minY)
        case .right:
            return ImagePoint(x: norm.maxX, y: norm.midY)
        case .bottomRight:
            return ImagePoint(x: norm.maxX, y: norm.maxY)
        case .bottom:
            return ImagePoint(x: norm.midX, y: norm.maxY)
        case .bottomLeft:
            return ImagePoint(x: norm.minX, y: norm.maxY)
        case .left:
            return ImagePoint(x: norm.minX, y: norm.midY)
        }
    }

    public func resized(
        handle: ResizeHandle,
        to point: ImagePoint,
        minimumSize: CGFloat = 1,
        lockAspect: Bool = false
    ) -> ImageRect {
        let norm = normalized
        let minDim = max(1, minimumSize)
        var left = norm.minX
        var right = norm.maxX
        var top = norm.minY
        var bottom = norm.maxY

        switch handle {
        case .topLeft:
            left = min(point.x, right - minDim)
            top = min(point.y, bottom - minDim)
        case .top:
            top = min(point.y, bottom - minDim)
        case .topRight:
            right = max(point.x, left + minDim)
            top = min(point.y, bottom - minDim)
        case .right:
            right = max(point.x, left + minDim)
        case .bottomRight:
            right = max(point.x, left + minDim)
            bottom = max(point.y, top + minDim)
        case .bottom:
            bottom = max(point.y, top + minDim)
        case .bottomLeft:
            left = min(point.x, right - minDim)
            bottom = max(point.y, top + minDim)
        case .left:
            left = min(point.x, right - minDim)
        }

        if lockAspect, norm.width > 0, norm.height > 0 {
            let aspect = norm.width / norm.height
            let newWidth = max(minDim, right - left)
            let newHeight = max(minDim, bottom - top)

            switch handle {
            case .topLeft, .topRight, .bottomRight, .bottomLeft:
                let targetWidth: CGFloat
                let targetHeight: CGFloat
                if newWidth / newHeight > aspect {
                    targetWidth = newWidth
                    targetHeight = max(minDim, newWidth / aspect)
                } else {
                    targetHeight = newHeight
                    targetWidth = max(minDim, newHeight * aspect)
                }

                switch handle {
                case .topLeft:
                    left = right - targetWidth
                    top = bottom - targetHeight
                case .topRight:
                    right = left + targetWidth
                    top = bottom - targetHeight
                case .bottomRight:
                    right = left + targetWidth
                    bottom = top + targetHeight
                case .bottomLeft:
                    left = right - targetWidth
                    bottom = top + targetHeight
                default:
                    break
                }
            case .top, .bottom:
                let targetWidth = max(minDim, newHeight * aspect)
                let centerX = norm.midX
                left = centerX - targetWidth * 0.5
                right = centerX + targetWidth * 0.5
            case .left, .right:
                let targetHeight = max(minDim, newWidth / aspect)
                let centerY = norm.midY
                top = centerY - targetHeight * 0.5
                bottom = centerY + targetHeight * 0.5
            }
        }

        return ImageRect(
            x: left,
            y: top,
            width: max(minDim, right - left),
            height: max(minDim, bottom - top)
        )
    }

    public static func square(from anchor: ImagePoint, to current: ImagePoint) -> ImageRect {
        let dx = current.x - anchor.x
        let dy = current.y - anchor.y
        let side = max(abs(dx), abs(dy))
        let endX = anchor.x + (dx >= 0 ? side : -side)
        let endY = anchor.y + (dy >= 0 ? side : -side)
        return ImageRect(from: anchor, to: ImagePoint(x: endX, y: endY))
    }
}
