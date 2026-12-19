import CoreGraphics
import Foundation

public struct EditorToolMetadata: Sendable, Equatable {
    public let displayName: String
    public let symbolName: String
    public let shortcutKey: Character
    public let defaultStyle: AnnotationStyle

    public init(
        displayName: String,
        symbolName: String,
        shortcutKey: Character,
        defaultStyle: AnnotationStyle
    ) {
        self.displayName = displayName
        self.symbolName = symbolName
        self.shortcutKey = shortcutKey
        self.defaultStyle = defaultStyle
    }
}

public enum EditorTool: String, CaseIterable, Sendable, Equatable, Hashable, Codable, Identifiable {
    case select
    case crop
    case arrow
    case rectangle
    case ellipse
    case highlight
    case pen
    case text
    case stepBadge
    case redact

    public var id: String { rawValue }

    public var metadata: EditorToolMetadata {
        switch self {
        case .select:
            EditorToolMetadata(
                displayName: "Select",
                symbolName: "cursorarrow",
                shortcutKey: "v",
                defaultStyle: .default
            )
        case .crop:
            EditorToolMetadata(
                displayName: "Crop",
                symbolName: "crop",
                shortcutKey: "c",
                defaultStyle: .default
            )
        case .arrow:
            EditorToolMetadata(
                displayName: "Arrow",
                symbolName: "arrow.up.right",
                shortcutKey: "a",
                defaultStyle: AnnotationStyle(
                    strokeColor: .coralRed,
                    fillColor: nil,
                    strokeWidth: 5,
                    fontSize: 24,
                    cornerRadius: 8,
                    hasShadow: true,
                    opacity: 1.0
                )
            )
        case .rectangle:
            EditorToolMetadata(
                displayName: "Rectangle",
                symbolName: "rectangle",
                shortcutKey: "r",
                defaultStyle: AnnotationStyle(
                    strokeColor: .coralRed,
                    fillColor: nil,
                    strokeWidth: 4,
                    fontSize: 24,
                    cornerRadius: 8,
                    hasShadow: true,
                    opacity: 1.0
                )
            )
        case .ellipse:
            EditorToolMetadata(
                displayName: "Ellipse",
                symbolName: "circle",
                shortcutKey: "o",
                defaultStyle: AnnotationStyle(
                    strokeColor: .coralRed,
                    fillColor: nil,
                    strokeWidth: 4,
                    fontSize: 24,
                    cornerRadius: 8,
                    hasShadow: true,
                    opacity: 1.0
                )
            )
        case .highlight:
            EditorToolMetadata(
                displayName: "Highlight",
                symbolName: "highlighter",
                shortcutKey: "h",
                defaultStyle: AnnotationStyle(
                    strokeColor: .sunnyYellow,
                    fillColor: nil,
                    strokeWidth: 24,
                    fontSize: 24,
                    cornerRadius: 0,
                    hasShadow: false,
                    opacity: 0.45
                )
            )
        case .pen:
            EditorToolMetadata(
                displayName: "Pen",
                symbolName: "pencil.tip",
                shortcutKey: "p",
                defaultStyle: AnnotationStyle(
                    strokeColor: .coralRed,
                    fillColor: nil,
                    strokeWidth: 4,
                    fontSize: 24,
                    cornerRadius: 0,
                    hasShadow: false,
                    opacity: 1.0
                )
            )
        case .text:
            EditorToolMetadata(
                displayName: "Text",
                symbolName: "textformat",
                shortcutKey: "t",
                defaultStyle: AnnotationStyle(
                    strokeColor: .coralRed,
                    fillColor: nil,
                    strokeWidth: 4,
                    fontSize: 24,
                    cornerRadius: 8,
                    hasShadow: true,
                    opacity: 1.0
                )
            )
        case .stepBadge:
            EditorToolMetadata(
                displayName: "Step",
                symbolName: "1.circle.fill",
                shortcutKey: "n",
                defaultStyle: AnnotationStyle(
                    strokeColor: .coralRed,
                    fillColor: nil,
                    strokeWidth: 3,
                    fontSize: 22,
                    cornerRadius: 0,
                    hasShadow: true,
                    opacity: 1.0
                )
            )
        case .redact:
            EditorToolMetadata(
                displayName: "Redact",
                symbolName: "mosaic",
                shortcutKey: "b",
                defaultStyle: AnnotationStyle(
                    strokeColor: .inkBlack,
                    fillColor: nil,
                    strokeWidth: 2,
                    fontSize: 24,
                    cornerRadius: 6,
                    hasShadow: false,
                    opacity: 1.0
                )
            )
        }
    }

    public var displayName: String { metadata.displayName }
    public var symbolName: String { metadata.symbolName }
    public var shortcutKey: Character { metadata.shortcutKey }
    public var defaultStyle: AnnotationStyle { metadata.defaultStyle }

    public static func fromShortcut(_ key: Character) -> EditorTool? {
        let lower = Character(String(key).lowercased())
        return allCases.first { $0.shortcutKey == lower }
    }

    public func adjustedStyle(from current: AnnotationStyle, previousTool: EditorTool) -> AnnotationStyle {
        if self == .highlight {
            return defaultStyle
        }
        if previousTool == .highlight {
            var restored = current
            restored.opacity = 1.0
            if restored.strokeWidth >= 18 {
                restored.strokeWidth = defaultStyle.strokeWidth
            }
            if restored.strokeColor == .sunnyYellow {
                restored.strokeColor = .coralRed
            }
            restored.hasShadow = defaultStyle.hasShadow
            return restored
        }
        return current
    }
}
