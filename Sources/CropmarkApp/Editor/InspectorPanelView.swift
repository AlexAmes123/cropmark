import CropmarkCore
import SwiftUI

public struct InspectorPanelView: View {
    @ObservedObject public var store: EditorStore

    public init(store: EditorStore) {
        self.store = store
    }

    private var backdrop: BackdropStyle {
        store.document.backdrop
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    canvasBackdropSection
                    Divider().opacity(0.45)
                    styleSection
                    if store.state.selectedAnnotation != nil {
                        Divider().opacity(0.45)
                        selectedLayerSection
                    }
                    if store.document.cropRect != nil {
                        Divider().opacity(0.45)
                        cropResetSection
                    }
                }
                .padding(14)
            }

            Divider().opacity(0.55)
            statusFooter
        }
        .frame(width: 264)
        .background(.regularMaterial)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color.primary.opacity(0.09))
                .frame(width: 1)
        }
    }

    // MARK: - Canvas & Backdrop Section

    private var canvasBackdropSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Canvas & Backdrop", systemImage: "sparkles.rectangle.stack")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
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

            // 3-column visual preset swatch grid
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8)
                ],
                spacing: 8
            ) {
                ForEach(BackdropPreset.allCases) { preset in
                    presetSwatch(preset)
                }
            }

            if backdrop.isEnabled {
                VStack(spacing: 10) {
                    backdropSlider(
                        title: "Padding",
                        value: backdrop.padding,
                        range: 0...140,
                        unit: "px"
                    ) { newVal, commit in
                        var updated = backdrop
                        updated.padding = newVal
                        store.send(.updateBackdrop(updated, commit: commit))
                    }

                    backdropSlider(
                        title: "Roundness",
                        value: backdrop.cornerRadius,
                        range: 0...40,
                        unit: "px"
                    ) { newVal, commit in
                        var updated = backdrop
                        updated.cornerRadius = newVal
                        store.send(.updateBackdrop(updated, commit: commit))
                    }

                    backdropSlider(
                        title: "Shadow",
                        value: backdrop.shadowRadius,
                        range: 0...80,
                        unit: "px"
                    ) { newVal, commit in
                        var updated = backdrop
                        updated.shadowRadius = newVal
                        updated.shadowOpacity = newVal > 0 ? max(0.28, updated.shadowOpacity) : 0
                        store.send(.updateBackdrop(updated, commit: commit))
                    }

                    backdropSlider(
                        title: "Inset Frame",
                        value: backdrop.insetPadding,
                        range: 0...24,
                        unit: "px"
                    ) { newVal, commit in
                        var updated = backdrop
                        updated.insetPadding = newVal
                        store.send(.updateBackdrop(updated, commit: commit))
                    }

                    // Aspect ratio pill bar
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Aspect Ratio")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 4) {
                            ForEach(AspectRatioPreset.allCases) { ratio in
                                let isSelected = backdrop.aspectRatio == ratio
                                Button {
                                    var updated = backdrop
                                    updated.aspectRatio = ratio
                                    store.send(.updateBackdrop(updated, commit: true))
                                } label: {
                                    Text(ratio.displayName)
                                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.07))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func presetSwatch(_ preset: BackdropPreset) -> some View {
        let isActive = (preset == .none && !backdrop.isEnabled)
            || (backdrop.isEnabled && backdrop.preset == preset)

        return Button {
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
        } label: {
            VStack(spacing: 4) {
                presetFillPreview(preset.defaultFill)
                    .frame(height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                isActive ? Color.accentColor : Color.primary.opacity(0.14),
                                lineWidth: isActive ? 2.2 : 0.75
                            )
                    )
                Text(shortPresetLabel(preset))
                    .font(.system(size: 9.5, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? .primary : .secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .help(preset.displayName)
    }

    @ViewBuilder
    private func presetFillPreview(_ fill: BackdropFill) -> some View {
        switch fill {
        case .none:
            ZStack {
                Color.primary.opacity(0.06)
                Image(systemName: "nosign")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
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
            LinearGradient(
                colors: stops.map { Color(cgColor: $0.cgColor) },
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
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

    private func backdropSlider(
        title: String,
        value: CGFloat,
        range: ClosedRange<Double>,
        unit: String,
        onChange: @escaping (CGFloat, Bool) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(value.rounded())) \(unit)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)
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

    // MARK: - Selection / Tool Style Section

    private var styleSection: some View {
        let selected = store.state.selectedAnnotation
        let activeTool = store.state.activeTool
        let isRedactContext = isRedactSelectedOrActive(selected: selected, tool: activeTool)
        let isShapeContext = isShapeSelectedOrActive(selected: selected, tool: activeTool)
        let isTextContext = isTextSelectedOrActive(selected: selected, tool: activeTool)
        let isFontContext = isFontSizedSelectedOrActive(selected: selected, tool: activeTool)

        return VStack(alignment: .leading, spacing: 12) {
            Label(
                selected != nil ? "Selected Style" : "\(activeTool.displayName) Style",
                systemImage: "slider.horizontal.3"
            )
            .font(.system(size: 12, weight: .semibold))

            if isRedactContext {
                redactControls
            } else {
                // Palette swatches
                VStack(alignment: .leading, spacing: 6) {
                    Text("Color")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 7) {
                        ForEach(RGBAColor.palette, id: \.self) { color in
                            let active = store.state.activeStyle.strokeColor == color
                            Button {
                                store.send(.updateStrokeColor(color))
                            } label: {
                                Circle()
                                    .fill(Color(cgColor: color.cgColor))
                                    .frame(width: 19, height: 19)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.75)
                                    )
                                    .padding(2)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(active ? Color.accentColor : Color.clear, lineWidth: 2)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Stroke Width or Font Size
                if isFontContext {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("Font Size")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(store.state.activeStyle.fontSize.rounded())) pt")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        }
                        Slider(
                            value: Binding(
                                get: { Double(store.state.activeStyle.fontSize) },
                                set: { store.send(.updateFontSize(CGFloat($0.rounded()))) }
                            ),
                            in: 12...64,
                            step: 1
                        )
                        .controlSize(.small)
                    }
                } else {
                    let maxStroke: Double = (activeTool == .highlight || isHighlight(selected)) ? 44 : 18
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("Stroke Width")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(store.state.activeStyle.strokeWidth.rounded())) pt")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        }
                        Slider(
                            value: Binding(
                                get: { Double(min(CGFloat(maxStroke), store.state.activeStyle.strokeWidth)) },
                                set: { store.send(.updateStrokeWidth(CGFloat($0.rounded()))) }
                            ),
                            in: 2...maxStroke,
                            step: 1
                        )
                        .controlSize(.small)
                    }
                }

                // Optional Fill toggle for rectangle / ellipse
                if isShapeContext {
                    Toggle("Fill Shape", isOn: Binding(
                        get: { store.state.activeStyle.fillColor != nil },
                        set: { enabled in
                            let fill = enabled ? store.state.activeStyle.strokeColor.withAlpha(0.22) : nil
                            store.send(.updateFillColor(fill))
                        }
                    ))
                    .font(.system(size: 11.5, weight: .medium))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }

                // Background Pill toggle for selected text
                if isTextContext, let selected, case let .text(_, _, _, bgPill) = selected.kind {
                    Toggle("Background Pill", isOn: Binding(
                        get: { bgPill },
                        set: { store.setTextBackgroundPill($0) }
                    ))
                    .font(.system(size: 11.5, weight: .medium))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }

                // Drop Shadow toggle
                Toggle("Drop Shadow", isOn: Binding(
                    get: { store.state.activeStyle.hasShadow },
                    set: { store.setHasShadow($0) }
                ))
                .font(.system(size: 11.5, weight: .medium))
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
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
            Picker("Redaction Style", selection: Binding(
                get: { isPixelate ? 0 : 1 },
                set: { idx in
                    if idx == 0 {
                        store.send(.updateRedactMode(.pixelate(scale: max(6, intensity))))
                    } else {
                        store.send(.updateRedactMode(.blur(radius: max(6, intensity))))
                    }
                }
            )) {
                Text("Pixelate").tag(0)
                Text("Blur").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(isPixelate ? "Pixel Block Size" : "Blur Radius")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(intensity.rounded()))")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                }
                Slider(
                    value: Binding(
                        get: { Double(intensity) },
                        set: { val in
                            let rounded = CGFloat(val.rounded())
                            if isPixelate {
                                store.send(.updateRedactMode(.pixelate(scale: rounded)))
                            } else {
                                store.send(.updateRedactMode(.blur(radius: rounded)))
                            }
                        }
                    ),
                    in: 4...40,
                    step: 1
                )
                .controlSize(.small)
            }
        }
    }

    // MARK: - Selected Layer Controls

    private var selectedLayerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Layer & Actions")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                Button {
                    store.send(.sendBackward)
                } label: {
                    Label("Backward", systemImage: "square.2.layers.3d.bottom.filled")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    store.send(.bringForward)
                } label: {
                    Label("Forward", systemImage: "square.2.layers.3d.top.filled")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 6) {
                Button {
                    store.send(.duplicateSelected)
                } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Duplicate (⌘D)")

                Button(role: .destructive) {
                    store.send(.deleteSelected)
                } label: {
                    Label("Delete", systemImage: "trash")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Delete (⌫)")
            }
        }
    }

    private var cropResetSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Cropped Canvas")
                    .font(.system(size: 11.5, weight: .semibold))
                let size = store.document.croppedSize
                Text("\(Int(size.width.rounded())) × \(Int(size.height.rounded())) px")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Reset Crop") {
                store.send(.resetCrop)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    // MARK: - Status Footer

    private var statusFooter: some View {
        let out = store.document.outputSize
        let w = max(1, Int(out.width.rounded()))
        let h = max(1, Int(out.height.rounded()))
        let scaleLabel = store.backingScale >= 2.0 ? "2× Retina" : "1× Standard"

        return HStack(spacing: 6) {
            Image(systemName: "photo")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Text("\(w) × \(h) px · \(scaleLabel)")
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
            Spacer()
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
