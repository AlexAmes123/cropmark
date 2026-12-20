import CropmarkCore
import SwiftUI

public struct InspectorPanelView: View {
    @ObservedObject public var store: EditorStore
    @Environment(\.colorScheme) private var colorScheme

    public init(store: EditorStore) {
        self.store = store
    }

    private var backdrop: BackdropStyle {
        store.document.backdrop
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    inspectorCard {
                        canvasBackdropSection
                    }

                    inspectorCard {
                        styleSection
                    }

                    if store.state.selectedAnnotation != nil {
                        inspectorCard {
                            selectedLayerSection
                        }
                    }

                    if store.document.cropRect != nil {
                        inspectorCard {
                            cropResetSection
                        }
                    }
                }
                .padding(12)
            }

            Rectangle()
                .fill(StudioTheme.hairline(for: colorScheme))
                .frame(height: 1)

            statusFooter
        }
        .frame(width: 268)
        .background(.bar)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(StudioTheme.hairline(for: colorScheme))
                .frame(width: 1)
        }
    }

    private func inspectorCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(StudioTheme.cardFill(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(StudioTheme.hairline(for: colorScheme), lineWidth: 0.75)
        )
    }

    // MARK: - Backdrop Section

    private var canvasBackdropSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            StudioSectionHeader("Backdrop") {
                Toggle("", isOn: Binding(
                    get: { backdrop.isEnabled },
                    set: { enabled in
                        var updated = backdrop
                        if enabled {
                            if updated.preset == .none {
                                updated = .preset(.midnightMesh)
                            } else {
                                updated.isEnabled = true
                            }
                        } else {
                            updated.isEnabled = false
                        }
                        store.send(.updateBackdrop(updated, commit: true))
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8)
                ],
                spacing: 8
            ) {
                ForEach(BackdropPreset.allCases) { preset in
                    BackdropPresetSwatch(
                        preset: preset,
                        isActive: (preset == .none && !backdrop.isEnabled)
                            || (backdrop.isEnabled && backdrop.preset == preset)
                    ) {
                        selectPreset(preset)
                    }
                }
            }

            if backdrop.isEnabled {
                let defaultStyle = BackdropStyle.preset(backdrop.preset)
                VStack(spacing: 10) {
                    Rectangle()
                        .fill(StudioTheme.hairline(for: colorScheme))
                        .frame(height: 1)
                        .padding(.vertical, 1)

                    InspectorSliderRow(
                        title: "Padding",
                        value: backdrop.padding,
                        defaultValue: defaultStyle.padding,
                        range: 0...140,
                        unit: "px"
                    ) { newVal, commit in
                        var updated = backdrop
                        updated.padding = newVal
                        store.send(.updateBackdrop(updated, commit: commit))
                    }

                    InspectorSliderRow(
                        title: "Roundness",
                        value: backdrop.cornerRadius,
                        defaultValue: defaultStyle.cornerRadius,
                        range: 0...40,
                        unit: "px"
                    ) { newVal, commit in
                        var updated = backdrop
                        updated.cornerRadius = newVal
                        store.send(.updateBackdrop(updated, commit: commit))
                    }

                    InspectorSliderRow(
                        title: "Shadow",
                        value: backdrop.shadowRadius,
                        defaultValue: defaultStyle.shadowRadius,
                        range: 0...80,
                        unit: "px"
                    ) { newVal, commit in
                        var updated = backdrop
                        updated.shadowRadius = newVal
                        updated.shadowOpacity = newVal > 0 ? max(0.32, updated.shadowOpacity) : 0
                        store.send(.updateBackdrop(updated, commit: commit))
                    }

                    InspectorSliderRow(
                        title: "Inset Frame",
                        value: backdrop.insetPadding,
                        defaultValue: defaultStyle.insetPadding,
                        range: 0...24,
                        unit: "px"
                    ) { newVal, commit in
                        var updated = backdrop
                        updated.insetPadding = newVal
                        store.send(.updateBackdrop(updated, commit: commit))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Aspect Ratio")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 2) {
                            ForEach(AspectRatioPreset.allCases) { ratio in
                                AspectRatioPill(
                                    label: ratio.displayName,
                                    isSelected: backdrop.aspectRatio == ratio
                                ) {
                                    var updated = backdrop
                                    updated.aspectRatio = ratio
                                    store.send(.updateBackdrop(updated, commit: true))
                                }
                            }
                        }
                        .padding(2)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(StudioTheme.wellFill(for: colorScheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(StudioTheme.hairline(for: colorScheme), lineWidth: 0.5)
                        )
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private func selectPreset(_ preset: BackdropPreset) {
        if preset == .none {
            var updated = backdrop
            updated.isEnabled = false
            updated.preset = .none
            updated.fill = .none
            store.send(.updateBackdrop(updated, commit: true))
        } else {
            var updated = backdrop.isEnabled ? backdrop : BackdropStyle.preset(preset)
            updated.isEnabled = true
            updated.preset = preset
            updated.fill = preset.defaultFill
            store.send(.updateBackdrop(updated, commit: true))
        }
    }

    // MARK: - Style Section

    private var styleSection: some View {
        let selected = store.state.selectedAnnotation
        let activeTool = store.state.activeTool
        let isEmptySelectState = selected == nil && activeTool == .select
        let isRedactContext = isRedactSelectedOrActive(selected: selected, tool: activeTool)
        let isShapeContext = isShapeSelectedOrActive(selected: selected, tool: activeTool)
        let isTextContext = isTextSelectedOrActive(selected: selected, tool: activeTool)
        let isFontContext = isFontSizedSelectedOrActive(selected: selected, tool: activeTool)

        return VStack(alignment: .leading, spacing: 12) {
            StudioSectionHeader(
                selected != nil ? "Style" : (isEmptySelectState ? "Style" : "\(activeTool.displayName) Style")
            )

            if isEmptySelectState {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Click any annotation to edit its style, or press a tool key to start marking.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 5) {
                        KeycapBadge("A")
                        KeycapBadge("R")
                        KeycapBadge("T")
                        KeycapBadge("N")
                        KeycapBadge("B")
                    }
                }
                .padding(.vertical, 2)
            } else if isRedactContext {
                redactControls
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Color")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 0) {
                        ForEach(RGBAColor.palette, id: \.self) { color in
                            InspectorColorSwatch(
                                color: color,
                                isSelected: store.state.activeStyle.strokeColor == color
                            ) {
                                store.send(.updateStrokeColor(color))
                            }
                            if color != RGBAColor.palette.last {
                                Spacer(minLength: 2)
                            }
                        }
                    }
                }

                if isFontContext {
                    InspectorSliderRow(
                        title: "Font Size",
                        value: store.state.activeStyle.fontSize,
                        defaultValue: 24,
                        range: 12...64,
                        unit: "pt"
                    ) { newVal, _ in
                        store.send(.updateFontSize(newVal))
                    }
                } else {
                    let maxStroke: Double = (activeTool == .highlight || isHighlight(selected)) ? 44 : 18
                    InspectorSliderRow(
                        title: "Stroke Width",
                        value: min(CGFloat(maxStroke), store.state.activeStyle.strokeWidth),
                        defaultValue: activeTool.defaultStyle.strokeWidth,
                        range: 2...maxStroke,
                        unit: "pt"
                    ) { newVal, _ in
                        store.send(.updateStrokeWidth(newVal))
                    }
                }

                VStack(spacing: 8) {
                    if isShapeContext {
                        inspectorToggleRow("Fill Shape", isOn: Binding(
                            get: { store.state.activeStyle.fillColor != nil },
                            set: { enabled in
                                let fill = enabled ? store.state.activeStyle.strokeColor.withAlpha(0.22) : nil
                                store.send(.updateFillColor(fill))
                            }
                        ))
                    }

                    if isTextContext, let selected, case let .text(_, _, _, bgPill) = selected.kind {
                        inspectorToggleRow("Background Pill", isOn: Binding(
                            get: { bgPill },
                            set: { store.setTextBackgroundPill($0) }
                        ))
                    }

                    inspectorToggleRow("Drop Shadow", isOn: Binding(
                        get: { store.state.activeStyle.hasShadow },
                        set: { store.setHasShadow($0) }
                    ))
                }
            }
        }
    }

    private func inspectorToggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.88))
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }

    private var redactControls: some View {
        let mode = store.state.activeRedactMode
        let isPixelate: Bool
        let intensity: CGFloat
        switch mode {
        case let .pixelate(scale):
            isPixelate = true
            intensity = scale
        case let .blur(radius):
            isPixelate = false
            intensity = radius
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 2) {
                AspectRatioPill(label: "Pixelate", isSelected: isPixelate) {
                    store.send(.updateRedactMode(.pixelate(scale: max(6, intensity))))
                }
                AspectRatioPill(label: "Blur", isSelected: !isPixelate) {
                    store.send(.updateRedactMode(.blur(radius: max(6, intensity))))
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(StudioTheme.wellFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(StudioTheme.hairline(for: colorScheme), lineWidth: 0.5)
            )

            InspectorSliderRow(
                title: isPixelate ? "Block Size" : "Blur Radius",
                value: intensity,
                defaultValue: isPixelate ? 16 : 14,
                range: 4...40,
                unit: "px"
            ) { rounded, _ in
                if isPixelate {
                    store.send(.updateRedactMode(.pixelate(scale: rounded)))
                } else {
                    store.send(.updateRedactMode(.blur(radius: rounded)))
                }
            }
        }
    }

    // MARK: - Selection Actions Strip

    private var selectedLayerSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            StudioSectionHeader("Selection") {
                HStack(spacing: 4) {
                    KeycapBadge("⌘D")
                    KeycapBadge("⌫")
                }
            }

            HStack(spacing: 4) {
                SelectionActionButton(
                    symbol: "square.2.layers.3d.bottom.filled",
                    helpText: "Send Backward"
                ) {
                    store.send(.sendBackward)
                }

                SelectionActionButton(
                    symbol: "square.2.layers.3d.top.filled",
                    helpText: "Bring Forward"
                ) {
                    store.send(.bringForward)
                }

                SelectionActionButton(
                    symbol: "plus.square.on.square",
                    helpText: "Duplicate (⌘D)"
                ) {
                    store.send(.duplicateSelected)
                }

                SelectionActionButton(
                    symbol: "trash",
                    helpText: "Delete (⌫)",
                    isDestructive: true
                ) {
                    store.send(.deleteSelected)
                }
            }
        }
    }

    // MARK: - Crop Section

    private var cropResetSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            StudioSectionHeader("Crop")
            HStack {
                let size = store.document.croppedSize
                Text("\(Int(size.width.rounded())) × \(Int(size.height.rounded())) px")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.primary.opacity(0.88))
                Spacer()
                Button("Reset") {
                    store.send(.resetCrop)
                }
                .font(.system(size: 11, weight: .medium))
                .buttonStyle(.plain)
                .foregroundStyle(StudioTheme.brandAccent)
            }
        }
    }

    // MARK: - Footer

    private var statusFooter: some View {
        let out = store.document.outputSize
        let w = max(1, Int(out.width.rounded()))
        let h = max(1, Int(out.height.rounded()))
        let scaleLabel = store.backingScale >= 2.0 ? "2×" : "1×"
        let count = store.document.annotations.count
        let markLabel = count == 1 ? "1 mark" : "\(count) marks"

        return HStack(spacing: 6) {
            Text("\(w) × \(h)")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.primary.opacity(0.75))

            Text(scaleLabel)
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4.5)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(StudioTheme.wellFill(for: colorScheme))
                )

            Spacer()

            Text(markLabel)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    // MARK: - Context Helpers

    private func isRedactSelectedOrActive(selected: Annotation?, tool: EditorTool) -> Bool {
        if let selected {
            if case .redact = selected.kind { return true }
            return false
        }
        return tool == .redact
    }

    private func isShapeSelectedOrActive(selected: Annotation?, tool: EditorTool) -> Bool {
        if let selected {
            switch selected.kind {
            case .rectangle, .ellipse: return true
            default: return false
            }
        }
        return tool == .rectangle || tool == .ellipse
    }

    private func isTextSelectedOrActive(selected: Annotation?, tool: EditorTool) -> Bool {
        if let selected {
            if case .text = selected.kind { return true }
            return false
        }
        return tool == .text
    }

    private func isFontSizedSelectedOrActive(selected: Annotation?, tool: EditorTool) -> Bool {
        if let selected {
            switch selected.kind {
            case .text, .stepBadge: return true
            default: return false
            }
        }
        return tool == .text || tool == .stepBadge
    }

    private func isHighlight(_ selected: Annotation?) -> Bool {
        guard let selected else { return false }
        if case .highlight = selected.kind { return true }
        return false
    }
}

// MARK: - Inspector Subviews

private struct BackdropPresetSwatch: View {
    let preset: BackdropPreset
    let isActive: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                presetFillPreview(preset.defaultFill)
                    .frame(height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .strokeBorder(
                                Color.primary.opacity(isHovered ? 0.28 : 0.12),
                                lineWidth: 0.75
                            )
                    )
                    .padding(2)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                            .strokeBorder(
                                isActive ? StudioTheme.brandAccent : Color.clear,
                                lineWidth: 1.75
                            )
                    )
                    .scaleEffect(isHovered ? 1.03 : 1.0)

                Text(shortPresetLabel(preset))
                    .font(.system(size: 9.5, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? .primary : .secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .help(preset.displayName)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
    }

    @ViewBuilder
    private func presetFillPreview(_ fill: BackdropFill) -> some View {
        switch fill {
        case .none:
            ZStack {
                StudioTheme.wellFill(for: colorScheme)
                Image(systemName: "nosign")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary.opacity(0.8))
            }
        case let .solid(color):
            Color(cgColor: color.cgColor)
        case let .linearGradient(start, end, _):
            LinearGradient(
                colors: [Color(cgColor: start.cgColor), Color(cgColor: end.cgColor)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case let .meshStyle(stops, _):
            GeometryReader { geo in
                let colors = stops.map { Color(cgColor: $0.cgColor) }
                let first = colors.first ?? .black
                let mid = colors.count > 1 ? colors[colors.count / 2] : first
                let last = colors.last ?? first
                ZStack {
                    LinearGradient(
                        colors: colors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    RadialGradient(
                        colors: [first.opacity(0.55), first.opacity(0.0)],
                        center: UnitPoint(x: 0.18, y: 0.22),
                        startRadius: 0,
                        endRadius: max(geo.size.width, geo.size.height) * 0.72
                    )
                    RadialGradient(
                        colors: [last.opacity(0.55), last.opacity(0.0)],
                        center: UnitPoint(x: 0.84, y: 0.78),
                        startRadius: 0,
                        endRadius: max(geo.size.width, geo.size.height) * 0.76
                    )
                    RadialGradient(
                        colors: [mid.opacity(0.38), mid.opacity(0.0)],
                        center: UnitPoint(x: 0.76, y: 0.20),
                        startRadius: 0,
                        endRadius: max(geo.size.width, geo.size.height) * 0.56
                    )
                }
            }
        }
    }

    private func shortPresetLabel(_ preset: BackdropPreset) -> String {
        switch preset {
        case .none: "None"
        case .sonomaSunset: "Sonoma"
        case .oceanDepth: "Ocean"
        case .mintFrost: "Mint"
        case .graphiteStudio: "Graphite"
        case .amberGlow: "Amber"
        case .roseQuartz: "Quartz"
        case .paperMinimal: "Paper"
        case .midnightMesh: "Midnight"
        }
    }
}

private struct InspectorSliderRow: View {
    let title: String
    let value: CGFloat
    let defaultValue: CGFloat
    let range: ClosedRange<Double>
    let unit: String
    let onChange: (CGFloat, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(value.rounded())) \(unit)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.primary.opacity(0.9))
                    .help("Double-click to reset to default")
                    .onTapGesture(count: 2) {
                        onChange(defaultValue, true)
                    }
            }
            Slider(
                value: Binding(
                    get: { Double(value) },
                    set: { onChange(CGFloat($0.rounded()), false) }
                ),
                in: range,
                onEditingChanged: { editing in
                    if !editing {
                        onChange(value, true)
                    }
                }
            )
            .controlSize(.small)
        }
    }
}

private struct AspectRatioPill: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? StudioTheme.activeToolForeground(for: colorScheme) : (isHovered ? .primary : .secondary))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(
                            isSelected
                                ? StudioTheme.activeToolFill(for: colorScheme)
                                : (isHovered ? Color.primary.opacity(0.06) : Color.clear)
                        )
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.1)) { isHovered = hovering }
        }
    }
}

private struct InspectorColorSwatch: View {
    let color: RGBAColor
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(cgColor: color.cgColor))
                .frame(width: 18, height: 18)
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.75)
                )
                .padding(2)
                .overlay(
                    Circle()
                        .strokeBorder(
                            isSelected ? StudioTheme.brandAccent : (isHovered ? Color.primary.opacity(0.32) : Color.clear),
                            lineWidth: isSelected ? 1.75 : 1.0
                        )
                )
                .scaleEffect(isHovered ? 1.12 : 1.0)
        }
        .buttonStyle(.plain)
        .help(color.hexString)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
    }
}

private struct SelectionActionButton: View {
    let symbol: String
    let helpText: String
    var isDestructive: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isDestructive && isHovered ? StudioTheme.brandAccent : .primary.opacity(isHovered ? 1.0 : 0.8))
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(
                            isDestructive && isHovered
                                ? StudioTheme.brandAccent.opacity(0.14)
                                : (isHovered ? Color.primary.opacity(0.10) : StudioTheme.wellFill(for: colorScheme))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .strokeBorder(StudioTheme.hairline(for: colorScheme), lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
    }
}
