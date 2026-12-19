import CoreGraphics
import Foundation

public enum BackdropFill: Sendable, Equatable, Hashable, Codable {
    case none
    case solid(RGBAColor)
    case linearGradient(start: RGBAColor, end: RGBAColor, angleDegrees: Double)
    case meshStyle(stops: [RGBAColor], angleDegrees: Double)
}

public enum BackdropPreset: String, CaseIterable, Sendable, Equatable, Hashable, Codable, Identifiable {
    case none
    case sonomaSunset
    case oceanDepth
    case mintFrost
    case graphiteStudio
    case amberGlow
    case roseQuartz
    case paperMinimal
    case midnightMesh

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: "None"
        case .sonomaSunset: "Sonoma Sunset"
        case .oceanDepth: "Ocean Depth"
        case .mintFrost: "Mint Frost"
        case .graphiteStudio: "Graphite Studio"
        case .amberGlow: "Amber Glow"
        case .roseQuartz: "Rose Quartz"
        case .paperMinimal: "Paper Minimal"
        case .midnightMesh: "Midnight Mesh"
        }
    }

    public var defaultFill: BackdropFill {
        switch self {
        case .none:
            return .none
        case .sonomaSunset:
            return .meshStyle(
                stops: [
                    RGBAColor(red: 0.996, green: 0.451, blue: 0.388),
                    RGBAColor(red: 0.965, green: 0.298, blue: 0.569),
                    RGBAColor(red: 0.486, green: 0.302, blue: 0.914)
                ],
                angleDegrees: 135
            )
        case .oceanDepth:
            return .linearGradient(
                start: RGBAColor(red: 0.059, green: 0.388, blue: 0.722),
                end: RGBAColor(red: 0.039, green: 0.145, blue: 0.349),
                angleDegrees: 145
            )
        case .mintFrost:
            return .linearGradient(
                start: RGBAColor(red: 0.525, green: 0.937, blue: 0.808),
                end: RGBAColor(red: 0.220, green: 0.714, blue: 0.788),
                angleDegrees: 130
            )
        case .graphiteStudio:
            return .linearGradient(
                start: RGBAColor(red: 0.227, green: 0.239, blue: 0.275),
                end: RGBAColor(red: 0.114, green: 0.122, blue: 0.149),
                angleDegrees: 155
            )
        case .amberGlow:
            return .meshStyle(
                stops: [
                    RGBAColor(red: 1.0, green: 0.788, blue: 0.357),
                    RGBAColor(red: 0.976, green: 0.478, blue: 0.220),
                    RGBAColor(red: 0.824, green: 0.243, blue: 0.329)
                ],
                angleDegrees: 135
            )
        case .roseQuartz:
            return .linearGradient(
                start: RGBAColor(red: 0.980, green: 0.808, blue: 0.875),
                end: RGBAColor(red: 0.820, green: 0.761, blue: 0.961),
                angleDegrees: 135
            )
        case .paperMinimal:
            return .solid(RGBAColor(red: 0.949, green: 0.953, blue: 0.965))
        case .midnightMesh:
            return .meshStyle(
                stops: [
                    RGBAColor(red: 0.075, green: 0.094, blue: 0.200),
                    RGBAColor(red: 0.184, green: 0.149, blue: 0.431),
                    RGBAColor(red: 0.055, green: 0.345, blue: 0.490)
                ],
                angleDegrees: 125
            )
        }
    }
}

public enum AspectRatioPreset: String, CaseIterable, Sendable, Equatable, Hashable, Codable, Identifiable {
    case auto
    case ratio16x9
    case ratio4x3
    case ratio1x1
    case ratio3x2

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: "Auto"
        case .ratio16x9: "16:9"
        case .ratio4x3: "4:3"
        case .ratio1x1: "1:1"
        case .ratio3x2: "3:2"
        }
    }

    public var ratio: CGFloat? {
        switch self {
        case .auto: nil
        case .ratio16x9: 16.0 / 9.0
        case .ratio4x3: 4.0 / 3.0
        case .ratio1x1: 1.0
        case .ratio3x2: 3.0 / 2.0
        }
    }
}

public struct BackdropStyle: Sendable, Equatable, Hashable, Codable {
    public var isEnabled: Bool
    public var preset: BackdropPreset
    public var fill: BackdropFill
    public var padding: CGFloat
    public var cornerRadius: CGFloat
    public var shadowRadius: CGFloat
    public var shadowOpacity: CGFloat
    public var aspectRatio: AspectRatioPreset
    public var insetPadding: CGFloat
    public var insetColor: RGBAColor?

    public static let none = BackdropStyle(
        isEnabled: false,
        preset: .none,
        fill: .none,
        padding: 0,
        cornerRadius: 0,
        shadowRadius: 0,
        shadowOpacity: 0,
        aspectRatio: .auto,
        insetPadding: 0,
        insetColor: nil
    )

    public static func preset(_ preset: BackdropPreset) -> BackdropStyle {
        if preset == .none {
            return .none
        }
        return BackdropStyle(
            isEnabled: true,
            preset: preset,
            fill: preset.defaultFill,
            padding: 64,
            cornerRadius: 16,
            shadowRadius: 32,
            shadowOpacity: 0.32,
            aspectRatio: .auto,
            insetPadding: 0,
            insetColor: nil
        )
    }

    public init(
        isEnabled: Bool = false,
        preset: BackdropPreset = .none,
        fill: BackdropFill = .none,
        padding: CGFloat = 64,
        cornerRadius: CGFloat = 16,
        shadowRadius: CGFloat = 32,
        shadowOpacity: CGFloat = 0.32,
        aspectRatio: AspectRatioPreset = .auto,
        insetPadding: CGFloat = 0,
        insetColor: RGBAColor? = nil
    ) {
        self.isEnabled = isEnabled
        self.preset = preset
        self.fill = fill
        self.padding = max(0, padding)
        self.cornerRadius = max(0, cornerRadius)
        self.shadowRadius = max(0, shadowRadius)
        self.shadowOpacity = min(max(shadowOpacity, 0), 1)
        self.aspectRatio = aspectRatio
        self.insetPadding = max(0, insetPadding)
        self.insetColor = insetColor
    }
}

public struct BackdropLayout: Sendable, Equatable, Hashable {
    public let outputSize: ImageSize
    public let screenshotFrame: ImageRect
    public let insetFrame: ImageRect

    public init(outputSize: ImageSize, screenshotFrame: ImageRect, insetFrame: ImageRect) {
        self.outputSize = outputSize
        self.screenshotFrame = screenshotFrame
        self.insetFrame = insetFrame
    }

    public static func compute(croppedSize: ImageSize, backdrop: BackdropStyle) -> BackdropLayout {
        let safeSize = ImageSize(
            width: max(1, croppedSize.width.rounded()),
            height: max(1, croppedSize.height.rounded())
        )

        guard backdrop.isEnabled else {
            let rect = ImageRect(origin: .zero, size: safeSize)
            return BackdropLayout(outputSize: safeSize, screenshotFrame: rect, insetFrame: rect)
        }

        let inset = max(0, backdrop.insetPadding.rounded())
        let pad = max(0, backdrop.padding.rounded())

        let insetWidth = safeSize.width + inset * 2
        let insetHeight = safeSize.height + inset * 2

        var finalWidth = insetWidth + pad * 2
        var finalHeight = insetHeight + pad * 2

        if let targetRatio = backdrop.aspectRatio.ratio, targetRatio > 0 {
            let currentRatio = finalWidth / finalHeight
            if currentRatio < targetRatio {
                finalWidth = ceil(finalHeight * targetRatio)
            } else if currentRatio > targetRatio {
                finalHeight = ceil(finalWidth / targetRatio)
            }
        }

        let outputSize = ImageSize(width: finalWidth, height: finalHeight)
        let insetX = ((finalWidth - insetWidth) * 0.5).rounded(.down)
        let insetY = ((finalHeight - insetHeight) * 0.5).rounded(.down)
        let insetFrame = ImageRect(x: insetX, y: insetY, width: insetWidth, height: insetHeight)
        let screenshotFrame = ImageRect(
            x: insetX + inset,
            y: insetY + inset,
            width: safeSize.width,
            height: safeSize.height
        )

        return BackdropLayout(
            outputSize: outputSize,
            screenshotFrame: screenshotFrame,
            insetFrame: insetFrame
        )
    }
}
