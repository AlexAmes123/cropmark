import AppKit
import CoreGraphics
import Foundation

@MainActor
public final class PinnedImageWindowController {
    private let image: CGImage
    private let backingScale: CGFloat
    private let onEdit: @MainActor () -> Void
    private let onCopy: @MainActor () -> Void
    private let onClose: @MainActor () -> Void

    private var panel: PinnedImagePanel?
    private var contentView: PinnedImageContentView?
    private var isClosed = false

    public init(
        image: CGImage,
        backingScale: CGFloat,
        onEdit: @escaping @MainActor () -> Void,
        onCopy: @escaping @MainActor () -> Void,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.image = image
        self.backingScale = max(1.0, backingScale)
        self.onEdit = onEdit
        self.onCopy = onCopy
        self.onClose = onClose
    }

    public func show(near screen: NSScreen? = nil) {
        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let windowSize = fittedWindowSize(for: visibleFrame)
        let origin = NSPoint(
            x: visibleFrame.midX - windowSize.width * 0.5,
            y: visibleFrame.midY - windowSize.height * 0.5
        )
        let frame = NSRect(origin: origin, size: windowSize)

        let panel = PinnedImagePanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = PinnedImageContentView(
            frame: NSRect(origin: .zero, size: windowSize),
            image: image,
            backingScale: backingScale,
            onEdit: { [weak self] in
                self?.onEdit()
            },
            onCopy: { [weak self] in
                self?.onCopy()
            },
            onClose: { [weak self] in
                self?.close()
            }
        )

        panel.contentView = view
        self.panel = panel
        self.contentView = view
        self.isClosed = false

        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(view)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1.0
        }
    }

    public func close() {
        guard !isClosed else { return }
        isClosed = true
        contentView?.invalidateTimers()

        let currentPanel = panel
        panel = nil
        contentView = nil

        if let currentPanel {
            NSAnimationContext.runAnimationGroup(
                { context in
                    context.duration = 0.14
                    currentPanel.animator().alphaValue = 0
                },
                completionHandler: {
                    Task { @MainActor in
                        currentPanel.orderOut(nil)
                        currentPanel.close()
                    }
                }
            )
        }

        onClose()
    }

    private func fittedWindowSize(for visibleFrame: NSRect) -> NSSize {
        let logicalWidth = max(48, CGFloat(image.width) / backingScale)
        let logicalHeight = max(48, CGFloat(image.height) / backingScale)

        let maxWidth = visibleFrame.width * 0.7
        let maxHeight = visibleFrame.height * 0.7

        let widthRatio = maxWidth / logicalWidth
        let heightRatio = maxHeight / logicalHeight
        let scale = min(1.0, min(widthRatio, heightRatio))

        return NSSize(
            width: max(120, (logicalWidth * scale).rounded()),
            height: max(84, (logicalHeight * scale).rounded())
        )
    }
}

private final class PinnedImagePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class PinnedImageContentView: NSView {
    private static let minOpacity: CGFloat = 0.25
    private static let maxOpacity: CGFloat = 1.0

    private let onEdit: @MainActor () -> Void
    private let onCopy: @MainActor () -> Void
    private let onClose: @MainActor () -> Void

    private let controlsPill: NSVisualEffectView
    private let opacityPill: NSVisualEffectView
    private let opacityLabel: NSTextField
    private let copyButton: PinnedPillButton
    private let imageLayer = CALayer()

    private var trackingAreaRef: NSTrackingArea?
    private var opacityHideTimer: Timer?
    private var copyFeedbackTimer: Timer?

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    init(
        frame: NSRect,
        image: CGImage,
        backingScale: CGFloat,
        onEdit: @escaping @MainActor () -> Void,
        onCopy: @escaping @MainActor () -> Void,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.onEdit = onEdit
        self.onCopy = onCopy
        self.onClose = onClose

        self.controlsPill = NSVisualEffectView()
        self.opacityPill = NSVisualEffectView()
        self.opacityLabel = NSTextField(labelWithString: "100%")
        self.copyButton = PinnedPillButton(frame: .zero)

        super.init(frame: frame)

        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor

        imageLayer.contents = image
        imageLayer.contentsScale = backingScale
        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.frame = bounds
        layer?.addSublayer(imageLayer)

        configureControlsPill()
        configureOpacityPill()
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

    func invalidateTimers() {
        opacityHideTimer?.invalidate()
        opacityHideTimer = nil
        copyFeedbackTimer?.invalidate()
        copyFeedbackTimer = nil
    }

    private func configureControlsPill() {
        controlsPill.material = .hudWindow
        controlsPill.blendingMode = .behindWindow
        controlsPill.state = .active
        controlsPill.appearance = NSAppearance(named: .darkAqua)
        controlsPill.wantsLayer = true
        controlsPill.layer?.cornerRadius = 14
        controlsPill.layer?.masksToBounds = true
        controlsPill.layer?.borderWidth = 0.75
        controlsPill.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        controlsPill.alphaValue = 0
        controlsPill.translatesAutoresizingMaskIntoConstraints = false

        let editButton = makePillButton(title: "Edit", symbolName: "pencil", action: #selector(editTapped))
        configurePillButton(copyButton, title: "Copy", symbolName: "doc.on.doc", action: #selector(copyTapped))
        let closeButton = makeIconButton(symbolName: "xmark", accessibility: "Close", action: #selector(closeTapped))

        let sep1 = makePillSeparator()
        let sep2 = makePillSeparator()

        let stack = NSStackView(views: [editButton, sep1, copyButton, sep2, closeButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        controlsPill.addSubview(stack)
        addSubview(controlsPill)

        NSLayoutConstraint.activate([
            controlsPill.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            controlsPill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            controlsPill.heightAnchor.constraint(equalToConstant: 28),

            stack.leadingAnchor.constraint(equalTo: controlsPill.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: controlsPill.trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: controlsPill.centerYAnchor)
        ])
    }

    private func makePillSeparator() -> NSView {
        let sep = NSView()
        sep.wantsLayer = true
        sep.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
        sep.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            sep.widthAnchor.constraint(equalToConstant: 1),
            sep.heightAnchor.constraint(equalToConstant: 12)
        ])
        return sep
    }

    private func configureOpacityPill() {
        opacityPill.material = .hudWindow
        opacityPill.blendingMode = .behindWindow
        opacityPill.state = .active
        opacityPill.appearance = NSAppearance(named: .darkAqua)
        opacityPill.wantsLayer = true
        opacityPill.layer?.cornerRadius = 11
        opacityPill.layer?.masksToBounds = true
        opacityPill.layer?.borderWidth = 0.75
        opacityPill.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        opacityPill.alphaValue = 0
        opacityPill.translatesAutoresizingMaskIntoConstraints = false

        opacityLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        opacityLabel.textColor = .white
        opacityLabel.translatesAutoresizingMaskIntoConstraints = false
        opacityPill.addSubview(opacityLabel)
        addSubview(opacityPill)

        NSLayoutConstraint.activate([
            opacityPill.centerXAnchor.constraint(equalTo: centerXAnchor),
            opacityPill.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),

            opacityLabel.topAnchor.constraint(equalTo: opacityPill.topAnchor, constant: 4),
            opacityLabel.bottomAnchor.constraint(equalTo: opacityPill.bottomAnchor, constant: -4),
            opacityLabel.leadingAnchor.constraint(equalTo: opacityPill.leadingAnchor, constant: 10),
            opacityLabel.trailingAnchor.constraint(equalTo: opacityPill.trailingAnchor, constant: -10)
        ])
    }

    private func makePillButton(title: String, symbolName: String, action: Selector) -> PinnedPillButton {
        let button = PinnedPillButton(frame: .zero)
        configurePillButton(button, title: title, symbolName: symbolName, action: action)
        return button
    }

    private func configurePillButton(_ button: PinnedPillButton, title: String, symbolName: String, action: Selector) {
        button.isBordered = false
        button.target = self
        button.action = action
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        button.contentTintColor = .white
        if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: title) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
            button.image = symbol.withSymbolConfiguration(cfg)
        }
        button.attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: NSColor.white
            ]
        )
    }

    private func makeIconButton(symbolName: String, accessibility: String, action: Selector) -> PinnedPillButton {
        let button = PinnedPillButton(frame: .zero)
        button.isBordered = false
        button.target = self
        button.action = action
        button.contentTintColor = NSColor.white.withAlphaComponent(0.88)
        if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibility) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
            button.image = symbol.withSymbolConfiguration(cfg)
        }
        button.toolTip = accessibility
        return button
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
        animateControls(visible: true)
    }

    override func mouseExited(with event: NSEvent) {
        animateControls(visible: false)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        if event.clickCount == 2 {
            let location = convert(event.locationInWindow, from: nil)
            if !controlsPill.frame.contains(location) {
                onEdit()
                return
            }
        }
        super.mouseDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let window else { return }
        let delta = event.hasPreciseScrollingDeltas
            ? event.scrollingDeltaY * 0.004
            : event.scrollingDeltaY * 0.04
        guard abs(delta) > 0.0001 else { return }

        let nextAlpha = min(Self.maxOpacity, max(Self.minOpacity, window.alphaValue + delta))
        window.alphaValue = nextAlpha
        showOpacityPill(percent: Int((nextAlpha * 100).rounded()))
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onClose()
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        onClose()
    }

    private func animateControls(visible: Bool) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            controlsPill.animator().alphaValue = visible ? 1.0 : 0.0
        }
    }

    private func showOpacityPill(percent: Int) {
        opacityLabel.stringValue = "\(percent)%"
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            opacityPill.animator().alphaValue = 1.0
        }

        opacityHideTimer?.invalidate()
        opacityHideTimer = Timer.scheduledTimer(withTimeInterval: 0.85, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.22
                    self.opacityPill.animator().alphaValue = 0
                }
            }
        }
    }

    @objc private func editTapped() {
        onEdit()
    }

    @objc private func copyTapped() {
        onCopy()
        configurePillButton(copyButton, title: "Copied", symbolName: "checkmark", action: #selector(copyTapped))
        copyFeedbackTimer?.invalidate()
        copyFeedbackTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.configurePillButton(self.copyButton, title: "Copy", symbolName: "doc.on.doc", action: #selector(self.copyTapped))
            }
        }
    }

    @objc private func closeTapped() {
        onClose()
    }
}

@MainActor
private final class PinnedPillButton: NSButton {
    private var trackingAreaRef: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 9
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        let base = super.intrinsicContentSize
        return NSSize(width: max(22, base.width + 8), height: max(20, base.height + 4))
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
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.1)
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
        CATransaction.commit()
    }

    override func mouseExited(with event: NSEvent) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.12)
        layer?.backgroundColor = NSColor.clear.cgColor
        CATransaction.commit()
    }
}
