import AppKit
import CoreGraphics
import Foundation

public enum QuickPreviewAction: Sendable {
    case edit
    case copy
    case save
    case pin
    case dismiss
}

@MainActor
public final class QuickPreviewHUDController {
    private static let autoDismissDuration: TimeInterval = 8.0
    private static let postHoverMinimumDuration: TimeInterval = 3.0

    private var panel: QuickPreviewPanel?
    private var actionHandler: (@MainActor (QuickPreviewAction) -> Void)?
    private var dismissTimer: Timer?
    private var timerStartedAt: Date?
    private var remainingTime: TimeInterval = QuickPreviewHUDController.autoDismissDuration
    private var isHovered = false
    private var isDragging = false

    public init() {}

    public func show(
        image: CGImage,
        backingScale: CGFloat,
        screen: NSScreen? = nil,
        onAction: @escaping @MainActor (QuickPreviewAction) -> Void
    ) {
        dismiss(animated: false)
        self.actionHandler = onAction
        self.remainingTime = Self.autoDismissDuration
        self.isHovered = false
        self.isDragging = false

        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let cardWidth: CGFloat = 276
        let previewWidth: CGFloat = cardWidth - 20
        let aspect = CGFloat(image.width) / max(1, CGFloat(image.height))
        let computedHeight = previewWidth / max(0.35, aspect)
        let previewHeight = min(158, max(104, computedHeight.rounded()))
        let cardHeight = 10 + previewHeight + 10 + 34 + 10

        let finalFrame = NSRect(
            x: visibleFrame.minX + 22,
            y: visibleFrame.minY + 22,
            width: cardWidth,
            height: cardHeight
        )
        let startFrame = finalFrame.offsetBy(dx: 0, dy: -22)

        let panel = QuickPreviewPanel(
            contentRect: startFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.alphaValue = 0

        let contentView = QuickPreviewHUDView(
            frame: NSRect(origin: .zero, size: finalFrame.size),
            image: image,
            backingScale: max(1.0, backingScale),
            previewHeight: previewHeight,
            onHoverChanged: { [weak self] hovering in
                self?.handleHoverChanged(hovering)
            },
            onDragStateChanged: { [weak self] dragging in
                self?.handleDragStateChanged(dragging)
            },
            onAction: { [weak self] action in
                self?.handleAction(action)
            }
        )
        panel.contentView = contentView
        self.panel = panel

        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.2, 1.0)
            panel.animator().setFrame(finalFrame, display: true)
            panel.animator().alphaValue = 1.0
        }

        scheduleAutoDismiss(after: remainingTime)
    }

    public func dismiss(animated: Bool = true) {
        cancelTimer()
        guard let panel else { return }
        self.panel = nil
        self.actionHandler = nil

        if !animated {
            panel.orderOut(nil)
            panel.close()
            return
        }

        let targetFrame = panel.frame.offsetBy(dx: 0, dy: -16)
        NSAnimationContext.runAnimationGroup(
            { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().setFrame(targetFrame, display: true)
                panel.animator().alphaValue = 0
            },
            completionHandler: {
                Task { @MainActor in
                    panel.orderOut(nil)
                    panel.close()
                }
            }
        )
    }

    private func handleAction(_ action: QuickPreviewAction) {
        let callback = actionHandler
        dismiss(animated: true)
        callback?(action)
    }

    private func handleHoverChanged(_ hovering: Bool) {
        isHovered = hovering
        updateTimerState()
    }

    private func handleDragStateChanged(_ dragging: Bool) {
        isDragging = dragging
        updateTimerState()
    }

    private func updateTimerState() {
        if isHovered || isDragging {
            if let started = timerStartedAt {
                let elapsed = Date().timeIntervalSince(started)
                remainingTime = max(Self.postHoverMinimumDuration, remainingTime - elapsed)
            }
            cancelTimer()
        } else {
            scheduleAutoDismiss(after: max(Self.postHoverMinimumDuration, remainingTime))
        }
    }

    private func scheduleAutoDismiss(after interval: TimeInterval) {
        cancelTimer()
        timerStartedAt = Date()
        dismissTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let callback = self.actionHandler
                self.dismiss(animated: true)
                callback?(.dismiss)
            }
        }
    }

    private func cancelTimer() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        timerStartedAt = nil
    }
}

private final class QuickPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class QuickPreviewHUDView: NSView {
    private let onHoverChanged: @MainActor (Bool) -> Void
    private let onAction: @MainActor (QuickPreviewAction) -> Void
    private var trackingAreaRef: NSTrackingArea?

    init(
        frame: NSRect,
        image: CGImage,
        backingScale: CGFloat,
        previewHeight: CGFloat,
        onHoverChanged: @escaping @MainActor (Bool) -> Void,
        onDragStateChanged: @escaping @MainActor (Bool) -> Void,
        onAction: @escaping @MainActor (QuickPreviewAction) -> Void
    ) {
        self.onHoverChanged = onHoverChanged
        self.onAction = onAction
        super.init(frame: frame)

        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.masksToBounds = true

        let visualEffect = NSVisualEffectView(frame: bounds)
        visualEffect.autoresizingMask = [.width, .height]
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 16
        visualEffect.layer?.masksToBounds = true
        visualEffect.layer?.borderWidth = 1
        visualEffect.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        addSubview(visualEffect)

        let thumbnailView = DraggableThumbnailView(
            image: image,
            backingScale: backingScale,
            onDragStateChanged: onDragStateChanged,
            onClick: { [weak self] in
                self?.onAction(.edit)
            }
        )
        thumbnailView.translatesAutoresizingMaskIntoConstraints = false
        visualEffect.addSubview(thumbnailView)

        let dismissButton = makeDismissButton()
        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        visualEffect.addSubview(dismissButton)

        let logicalWidth = max(1, Int((CGFloat(image.width) / backingScale).rounded()))
        let logicalHeight = max(1, Int((CGFloat(image.height) / backingScale).rounded()))
        let dimensionBadge = makeDimensionBadge(text: "\(logicalWidth) × \(logicalHeight)")
        dimensionBadge.translatesAutoresizingMaskIntoConstraints = false
        thumbnailView.addSubview(dimensionBadge)

        let editButton = makeActionButton(title: "Edit", symbolName: "pencil", primary: true, action: #selector(editTapped))
        let copyButton = makeActionButton(title: "Copy", symbolName: "doc.on.doc", primary: false, action: #selector(copyTapped))
        let saveButton = makeActionButton(title: "Save", symbolName: "square.and.arrow.down", primary: false, action: #selector(saveTapped))
        let pinButton = makeActionButton(title: "Pin", symbolName: "pin", primary: false, action: #selector(pinTapped))

        let buttonRow = NSStackView(views: [editButton, copyButton, saveButton, pinButton])
        buttonRow.orientation = .horizontal
        buttonRow.distribution = .fillProportionally
        buttonRow.spacing = 6
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        visualEffect.addSubview(buttonRow)

        NSLayoutConstraint.activate([
            thumbnailView.topAnchor.constraint(equalTo: visualEffect.topAnchor, constant: 10),
            thumbnailView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 10),
            thumbnailView.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -10),
            thumbnailView.heightAnchor.constraint(equalToConstant: previewHeight),

            dismissButton.topAnchor.constraint(equalTo: thumbnailView.topAnchor, constant: 6),
            dismissButton.trailingAnchor.constraint(equalTo: thumbnailView.trailingAnchor, constant: -6),
            dismissButton.widthAnchor.constraint(equalToConstant: 22),
            dismissButton.heightAnchor.constraint(equalToConstant: 22),

            dimensionBadge.trailingAnchor.constraint(equalTo: thumbnailView.trailingAnchor, constant: -6),
            dimensionBadge.bottomAnchor.constraint(equalTo: thumbnailView.bottomAnchor, constant: -6),

            buttonRow.topAnchor.constraint(equalTo: thumbnailView.bottomAnchor, constant: 10),
            buttonRow.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 10),
            buttonRow.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -10),
            buttonRow.heightAnchor.constraint(equalToConstant: 34)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged(false)
    }

    private func makeDismissButton() -> NSButton {
        let button = NSButton(frame: .zero)
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = 11
        button.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        button.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Dismiss")
        button.contentTintColor = .white
        button.imageScaling = .scaleProportionallyDown
        button.target = self
        button.action = #selector(dismissTapped)
        button.toolTip = "Dismiss"
        return button
    }

    private func makeDimensionBadge(text: String) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 5
        container.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.66).cgColor

        let label = NSTextField(labelWithString: text)
        label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
        label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 2.5),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2.5),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6)
        ])
        return container
    }

    private func makeActionButton(
        title: String,
        symbolName: String,
        primary: Bool,
        action: Selector
    ) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = 8
        button.font = .systemFont(ofSize: 11.5, weight: primary ? .semibold : .medium)
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: title) {
            let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
            button.image = symbol.withSymbolConfiguration(config)
        }

        if primary {
            button.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
            button.contentTintColor = .white
            button.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
                    .foregroundColor: NSColor.white
                ]
            )
        } else {
            button.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.09).cgColor
            button.contentTintColor = .labelColor
            button.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                    .foregroundColor: NSColor.labelColor
                ]
            )
        }

        return button
    }

    @objc private func editTapped() { onAction(.edit) }
    @objc private func copyTapped() { onAction(.copy) }
    @objc private func saveTapped() { onAction(.save) }
    @objc private func pinTapped() { onAction(.pin) }
    @objc private func dismissTapped() { onAction(.dismiss) }
}

@MainActor
private final class DraggableThumbnailView: NSView, NSDraggingSource {
    private let cgImage: CGImage
    private let backingScale: CGFloat
    private let onDragStateChanged: @MainActor (Bool) -> Void
    private let onClick: @MainActor () -> Void
    private let imageLayer = CALayer()

    private var cachedTempURL: URL?
    private var mouseDownPoint: NSPoint?
    private var didStartDrag = false

    init(
        image: CGImage,
        backingScale: CGFloat,
        onDragStateChanged: @escaping @MainActor (Bool) -> Void,
        onClick: @escaping @MainActor () -> Void
    ) {
        self.cgImage = image
        self.backingScale = backingScale
        self.onDragStateChanged = onDragStateChanged
        self.onClick = onClick
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.28).cgColor
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        toolTip = "Click to edit, or drag directly into another app"

        imageLayer.contents = image
        imageLayer.contentsScale = backingScale
        imageLayer.contentsGravity = .resizeAspect
        layer?.addSublayer(imageLayer)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = bounds
        CATransaction.commit()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        didStartDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag, let origin = mouseDownPoint else { return }
        let current = convert(event.locationInWindow, from: nil)
        let distance = hypot(current.x - origin.x, current.y - origin.y)
        guard distance >= 4 else { return }

        guard let fileURL = resolvedTempFileURL() else { return }
        didStartDrag = true
        onDragStateChanged(true)

        let draggingItem = NSDraggingItem(pasteboardWriter: fileURL as NSURL)
        let previewNSImage = NSImage(
            cgImage: cgImage,
            size: NSSize(
                width: CGFloat(cgImage.width) / backingScale,
                height: CGFloat(cgImage.height) / backingScale
            )
        )
        draggingItem.setDraggingFrame(bounds, contents: previewNSImage)
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            mouseDownPoint = nil
            didStartDrag = false
        }
        guard !didStartDrag else { return }
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            onClick()
        }
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        context == .outsideApplication ? [.copy] : [.copy, .generic]
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        onDragStateChanged(false)
    }

    private func resolvedTempFileURL() -> URL? {
        if let cached = cachedTempURL, FileManager.default.fileExists(atPath: cached.path) {
            return cached
        }
        let written = FileExportService.writeTempDragFile(cgImage, backingScale: backingScale)
        cachedTempURL = written
        return written
    }
}
