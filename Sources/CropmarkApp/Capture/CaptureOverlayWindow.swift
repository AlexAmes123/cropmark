import AppKit
import Carbon.HIToolbox
import CoreGraphics
import CropmarkCore
import Foundation

public enum CaptureOverlayOutcome: Sendable {
    case region(CGImage, CGFloat)
    case window(WindowCandidate)
    case cancelled
}

@MainActor
public final class CaptureOverlayController {
    private var panel: CaptureOverlayPanel?
    private var overlayView: CaptureOverlayView?
    private var completion: (@MainActor (CaptureOverlayOutcome) -> Void)?
    private var isDismissed = false

    public init() {}

    public func present(
        snapshot: CapturedDisplaySnapshot,
        initialWindowMode: Bool = false,
        completion: @escaping @MainActor (CaptureOverlayOutcome) -> Void
    ) {
        dismiss()
        self.isDismissed = false
        self.completion = completion

        let panel = CaptureOverlayPanel(
            contentRect: snapshot.screenFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = true
        panel.hasShadow = false
        panel.backgroundColor = .black
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.setFrame(snapshot.screenFrame, display: true)

        let initialCursor = initialCursorLocation(in: snapshot.screenFrame)
        let view = CaptureOverlayView(
            frame: NSRect(origin: .zero, size: snapshot.screenFrame.size),
            snapshot: snapshot,
            initialCursor: initialCursor,
            initialWindowMode: initialWindowMode
        ) { [weak self] outcome in
            self?.finish(with: outcome)
        }

        panel.contentView = view
        self.panel = panel
        self.overlayView = view

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(view)
        view.updateCursor()
    }

    public func dismiss() {
        guard !isDismissed || panel != nil else { return }
        isDismissed = true
        overlayView?.invalidateTimers()
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        overlayView = nil
        NSCursor.arrow.set()
    }

    private func finish(with outcome: CaptureOverlayOutcome) {
        guard !isDismissed else { return }
        let callback = completion
        completion = nil
        dismiss()
        callback?(outcome)
    }

    private func initialCursorLocation(in screenFrame: CGRect) -> ImagePoint {
        let globalMouse = NSEvent.mouseLocation
        let localX = globalMouse.x - screenFrame.minX
        let localY = screenFrame.maxY - globalMouse.y
        return ImagePoint(
            x: min(max(localX, 0), screenFrame.width),
            y: min(max(localY, 0), screenFrame.height)
        )
    }
}

private final class CaptureOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
private final class CaptureOverlayView: NSView {
    private let snapshot: CapturedDisplaySnapshot
    private var state: CaptureSessionState
    private let onComplete: @MainActor (CaptureOverlayOutcome) -> Void

    private var trackingAreaRef: NSTrackingArea?
    private var copiedHexMessage: String?
    private var copiedFlashTimer: Timer?
    private var lastShiftPressed = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(
        frame: NSRect,
        snapshot: CapturedDisplaySnapshot,
        initialCursor: ImagePoint,
        initialWindowMode: Bool,
        onComplete: @escaping @MainActor (CaptureOverlayOutcome) -> Void
    ) {
        self.snapshot = snapshot
        self.onComplete = onComplete

        let boundsRect = ImageRect(origin: .zero, size: ImageSize(frame.size))
        var initialState = CaptureSessionState(
            displayBounds: boundsRect,
            windows: snapshot.windows,
            cursorLocation: initialCursor,
            phase: .idle
        )
        if initialWindowMode {
            initialState.phase = .windowHover(initialState.window(at: initialCursor))
        }
        self.state = initialState

        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func invalidateTimers() {
        copiedFlashTimer?.invalidate()
        copiedFlashTimer = nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let tracking = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(tracking)
        trackingAreaRef = tracking
    }

    override func cursorUpdate(with event: NSEvent) {
        updateCursor()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
        updateCursor()
    }

    func updateCursor() {
        switch state.phase {
        case .windowHover:
            NSCursor.pointingHand.set()
        case .idle, .selecting, .repositioning:
            NSCursor.crosshair.set()
        }
    }

    override func mouseMoved(with event: NSEvent) {
        dispatch(.mouseMoved(to: localPoint(from: event)))
    }

    override func mouseDown(with event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        lastShiftPressed = shift
        dispatch(.mouseDown(at: localPoint(from: event), shiftPressed: shift))
    }

    override func mouseDragged(with event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        lastShiftPressed = shift
        dispatch(.mouseDragged(to: localPoint(from: event), shiftPressed: shift))
    }

    override func mouseUp(with event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        lastShiftPressed = shift
        dispatch(.mouseUp(at: localPoint(from: event), shiftPressed: shift))
    }

    override func rightMouseDown(with event: NSEvent) {
        dispatch(.escapePressed)
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case Int(kVK_Escape):
            dispatch(.escapePressed)
        case Int(kVK_Space):
            if !event.isARepeat {
                dispatch(.spaceDown)
            }
        case Int(kVK_ANSI_C):
            if !event.isARepeat,
               event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                copyColorUnderCursor()
            }
        default:
            break
        }
    }

    override func keyUp(with event: NSEvent) {
        if Int(event.keyCode) == Int(kVK_Space) {
            dispatch(.spaceUp)
        }
    }

    override func flagsChanged(with event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        guard shift != lastShiftPressed else { return }
        lastShiftPressed = shift
        if case .selecting = state.phase {
            dispatch(.mouseDragged(to: state.cursorLocation, shiftPressed: shift))
        }
    }

    private func localPoint(from event: NSEvent) -> ImagePoint {
        let pt = convert(event.locationInWindow, from: nil)
        return ImagePoint(x: pt.x, y: pt.y)
    }

    private func dispatch(_ action: CaptureOverlayAction) {
        let previousPhase = state.phase
        state = CaptureSessionReducer.reduce(state: state, action: action)

        if phaseCategoryChanged(from: previousPhase, to: state.phase) {
            updateCursor()
        }

        if let result = state.result {
            handleCompletion(result)
            return
        }

        needsDisplay = true
    }

    private func phaseCategoryChanged(from old: CaptureOverlayPhase, to new: CaptureOverlayPhase) -> Bool {
        switch (old, new) {
        case (.windowHover, .windowHover):
            return false
        case (.windowHover, _), (_, .windowHover):
            return true
        default:
            return false
        }
    }

    private func copyColorUnderCursor() {
        guard let color = sampleColorAtCursor() else { return }
        let hex = color.hexString
        ClipboardService.copyText(hex)
        copiedHexMessage = "Copied \(hex)"
        copiedFlashTimer?.invalidate()
        copiedFlashTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.copiedHexMessage = nil
                self?.needsDisplay = true
            }
        }
        needsDisplay = true
    }

    private func sampleColorAtCursor() -> RGBAColor? {
        let scale = max(1.0, snapshot.backingScale)
        let pixelPoint = ImagePoint(
            x: state.cursorLocation.x * scale,
            y: state.cursorLocation.y * scale
        )
        return PixelColorSampler.sample(image: snapshot.image, at: pixelPoint)
    }

    private func handleCompletion(_ result: CaptureSelectionResult) {
        switch result {
        case .cancelled:
            onComplete(.cancelled)

        case let .window(candidate):
            onComplete(.window(candidate))

        case let .region(rect):
            let scale = max(1.0, snapshot.backingScale)
            let pixelRect = ImageRect(
                x: rect.x * scale,
                y: rect.y * scale,
                width: rect.width * scale,
                height: rect.height * scale
            )
            let cropped = DocumentRenderer.cropImage(snapshot.image, cropRect: pixelRect)
            onComplete(.region(cropped, scale))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }

        context.interpolationQuality = .none
        DocumentRenderer.drawImageUpright(snapshot.image, in: bounds, into: context)
        context.interpolationQuality = .high

        drawDimmedScrim(into: context)

        switch state.phase {
        case let .windowHover(candidate):
            if let candidate {
                drawWindowHighlight(candidate, into: context)
            }
        case .selecting, .repositioning:
            if let rect = state.activeSelectionRect, !rect.isEmpty {
                drawRegionSelection(rect.cgRect, into: context)
            }
        case .idle:
            break
        }

        var dimensionPillRect: CGRect?
        if let activeRect = state.activeSelectionRect, activeRect.width >= 1, activeRect.height >= 1 {
            dimensionPillRect = drawDimensionPill(for: activeRect.cgRect, into: context)
        }

        switch state.phase {
        case .idle, .selecting, .repositioning:
            drawPixelLoupe(avoiding: dimensionPillRect, into: context)
        case .windowHover:
            break
        }

        drawShortcutHintBar(into: context)
    }

    private func drawDimmedScrim(into context: CGContext) {
        let path = CGMutablePath()
        path.addRect(bounds)

        if let activeRect = state.activeSelectionRect, activeRect.width >= 1, activeRect.height >= 1 {
            let cgRect = activeRect.cgRect
            if case .windowHover = state.phase {
                let radius = min(10, min(cgRect.width, cgRect.height) * 0.2)
                path.addPath(CGPath(roundedRect: cgRect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            } else {
                path.addRect(cgRect)
            }
        }

        context.saveGState()
        context.addPath(path)
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.42))
        context.fillPath(using: .evenOdd)
        context.restoreGState()
    }

    private func drawWindowHighlight(_ candidate: WindowCandidate, into context: CGContext) {
        let rect = candidate.frame.cgRect
        let radius = min(10, min(rect.width, rect.height) * 0.2)
        let roundedPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

        context.saveGState()
        context.addPath(roundedPath)
        context.setFillColor(RGBAColor.skyBlue.withAlpha(0.08).cgColor)
        context.fillPath()

        context.addPath(roundedPath)
        context.setStrokeColor(RGBAColor.skyBlue.withAlpha(0.95).cgColor)
        context.setLineWidth(2.5)
        context.strokePath()
        context.restoreGState()

        let titleAttr = NSMutableAttributedString()
        if candidate.title.isEmpty || candidate.title == candidate.ownerName {
            titleAttr.append(NSAttributedString(
                string: truncatedWindowText(candidate.ownerName, maxLength: 56),
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
                    .foregroundColor: NSColor.white
                ]
            ))
        } else {
            let ownerText = truncatedWindowText(candidate.ownerName, maxLength: 26)
            let subtitleText = truncatedWindowText(candidate.title, maxLength: 36)
            titleAttr.append(NSAttributedString(
                string: ownerText,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
                    .foregroundColor: NSColor.white
                ]
            ))
            titleAttr.append(NSAttributedString(
                string: "  \(subtitleText)",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12.5, weight: .regular),
                    .foregroundColor: NSColor.white.withAlphaComponent(0.65)
                ]
            ))
        }

        drawWindowTitlePill(attributedText: titleAttr, in: rect, into: context)
    }

    private func truncatedWindowText(_ text: String, maxLength: Int) -> String {
        text.count > maxLength ? String(text.prefix(max(1, maxLength - 1))) + "…" : text
    }

    private func drawWindowTitlePill(attributedText: NSAttributedString, in windowRect: CGRect, into context: CGContext) {
        let textSize = attributedText.size()

        let horizontalPad: CGFloat = 14
        let verticalPad: CGFloat = 7
        let pillWidth = min(bounds.width - 32, ceil(textSize.width) + horizontalPad * 2)
        let pillHeight = ceil(textSize.height) + verticalPad * 2

        let preferredY = windowRect.height > 90
            ? windowRect.minY + 18
            : windowRect.midY - pillHeight * 0.5
        let clampedX = min(max(windowRect.midX - pillWidth * 0.5, 16), bounds.maxX - pillWidth - 16)
        let clampedY = min(max(preferredY, 16), bounds.maxY - pillHeight - 16)
        let pillRect = CGRect(x: clampedX, y: clampedY, width: pillWidth, height: pillHeight)

        drawFrostedPill(in: pillRect, cornerRadius: pillHeight * 0.5, into: context)

        let textRect = CGRect(
            x: pillRect.minX + horizontalPad,
            y: pillRect.minY + (pillHeight - textSize.height) * 0.5,
            width: pillWidth - horizontalPad * 2,
            height: textSize.height
        )
        attributedText.draw(in: textRect)
    }

    private func drawRegionSelection(_ rect: CGRect, into context: CGContext) {
        let aligned = CGRect(
            x: rect.minX.rounded() + 0.5,
            y: rect.minY.rounded() + 0.5,
            width: max(0, rect.width.rounded() - 1),
            height: max(0, rect.height.rounded() - 1)
        )

        context.saveGState()
        context.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.55))
        context.setLineWidth(1.0)
        context.stroke(aligned.insetBy(dx: -1, dy: -1))

        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
        context.setLineWidth(1.0)
        context.stroke(aligned)

        if rect.width >= 28, rect.height >= 28 {
            drawCornerCropMarks(around: rect, into: context)
        }
        context.restoreGState()
    }

    private func drawCornerCropMarks(around rect: CGRect, into context: CGContext) {
        let arm: CGFloat = min(11, min(rect.width, rect.height) * 0.25)
        let minX = rect.minX.rounded()
        let maxX = rect.maxX.rounded()
        let minY = rect.minY.rounded()
        let maxY = rect.maxY.rounded()

        let path = CGMutablePath()
        path.move(to: CGPoint(x: minX, y: minY + arm))
        path.addLine(to: CGPoint(x: minX, y: minY))
        path.addLine(to: CGPoint(x: minX + arm, y: minY))
        path.move(to: CGPoint(x: maxX - arm, y: minY))
        path.addLine(to: CGPoint(x: maxX, y: minY))
        path.addLine(to: CGPoint(x: maxX, y: minY + arm))
        path.move(to: CGPoint(x: maxX, y: maxY - arm))
        path.addLine(to: CGPoint(x: maxX, y: maxY))
        path.addLine(to: CGPoint(x: maxX - arm, y: maxY))
        path.move(to: CGPoint(x: minX + arm, y: maxY))
        path.addLine(to: CGPoint(x: minX, y: maxY))
        path.addLine(to: CGPoint(x: minX, y: maxY - arm))

        context.saveGState()
        context.setLineCap(.square)
        context.setLineJoin(.miter)
        context.setShadow(
            offset: .zero,
            blur: 2.5,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.65)
        )
        context.addPath(path)
        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.setLineWidth(2.0)
        context.strokePath()
        context.restoreGState()
    }

    @discardableResult
    private func drawDimensionPill(for selectionRect: CGRect, into context: CGContext) -> CGRect {
        let widthInt = max(1, Int(selectionRect.width.rounded()))
        let heightInt = max(1, Int(selectionRect.height.rounded()))
        let label = "\(widthInt) × \(heightInt)" as NSString

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let textSize = label.size(withAttributes: attrs)
        let padX: CGFloat = 10
        let padY: CGFloat = 5
        let pillWidth = textSize.width + padX * 2
        let pillHeight = textSize.height + padY * 2
        let margin: CGFloat = 12
        let gap: CGFloat = 8

        var x = selectionRect.maxX - pillWidth
        var y = selectionRect.maxY + gap

        if y + pillHeight > bounds.maxY - margin {
            y = selectionRect.minY - pillHeight - gap
        }
        if y < margin {
            y = selectionRect.minY + gap
        }
        x = min(max(x, margin), bounds.maxX - pillWidth - margin)
        y = min(max(y, margin), bounds.maxY - pillHeight - margin)

        let pillRect = CGRect(x: x, y: y, width: pillWidth, height: pillHeight)
        drawFrostedPill(in: pillRect, cornerRadius: 7, into: context)

        let textPoint = CGPoint(
            x: pillRect.minX + padX,
            y: pillRect.minY + (pillHeight - textSize.height) * 0.5
        )
        label.draw(at: textPoint, withAttributes: attrs)
        return pillRect
    }

    private func drawPixelLoupe(avoiding avoidedRect: CGRect?, into context: CGContext) {
        let gridPixels = 17
        let magnification: CGFloat = 8
        let previewSide = CGFloat(gridPixels) * magnification
        let cardPadding: CGFloat = 8
        let footerHeight: CGFloat = 26
        let cardWidth = previewSide + cardPadding * 2
        let cardHeight = cardPadding + previewSide + footerHeight + cardPadding
        let edgeMargin: CGFloat = 14
        let cursorOffset: CGFloat = 24

        let cursor = state.cursorLocation
        var cardX = cursor.x + cursorOffset
        var cardY = cursor.y + cursorOffset

        if cardX + cardWidth > bounds.maxX - edgeMargin {
            cardX = cursor.x - cursorOffset - cardWidth
        }
        if cardY + cardHeight > bounds.maxY - edgeMargin {
            cardY = cursor.y - cursorOffset - cardHeight
        }

        cardX = min(max(cardX, edgeMargin), bounds.maxX - cardWidth - edgeMargin)
        cardY = min(max(cardY, edgeMargin), bounds.maxY - cardHeight - edgeMargin)

        var cardRect = CGRect(x: cardX.rounded(), y: cardY.rounded(), width: cardWidth, height: cardHeight)
        if let avoidedRect, cardRect.intersects(avoidedRect) {
            let altY = cursor.y - cursorOffset - cardHeight
            if altY >= edgeMargin {
                cardRect.origin.y = altY.rounded()
            }
        }

        drawFrostedPill(in: cardRect, cornerRadius: 14, into: context)

        let previewRect = CGRect(
            x: cardRect.minX + cardPadding,
            y: cardRect.minY + cardPadding,
            width: previewSide,
            height: previewSide
        )
        let previewPath = CGPath(roundedRect: previewRect, cornerWidth: 9, cornerHeight: 9, transform: nil)

        context.saveGState()
        context.addPath(previewPath)
        context.clip()

        context.setFillColor(CGColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1.0))
        context.fill(previewRect)

        drawZoomedPixels(
            in: previewRect,
            gridPixels: gridPixels,
            magnification: magnification,
            into: context
        )

        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.09))
        context.setLineWidth(0.5)
        for i in 1..<gridPixels {
            let offset = CGFloat(i) * magnification
            context.move(to: CGPoint(x: previewRect.minX + offset, y: previewRect.minY))
            context.addLine(to: CGPoint(x: previewRect.minX + offset, y: previewRect.maxY))
            context.move(to: CGPoint(x: previewRect.minX, y: previewRect.minY + offset))
            context.addLine(to: CGPoint(x: previewRect.maxX, y: previewRect.minY + offset))
        }
        context.strokePath()

        let centerIndex = gridPixels / 2
        let centerRect = CGRect(
            x: previewRect.minX + CGFloat(centerIndex) * magnification,
            y: previewRect.minY + CGFloat(centerIndex) * magnification,
            width: magnification,
            height: magnification
        )

        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.45))
        context.setLineWidth(1.0)
        context.move(to: CGPoint(x: centerRect.midX, y: previewRect.minY))
        context.addLine(to: CGPoint(x: centerRect.midX, y: previewRect.minY + 10))
        context.move(to: CGPoint(x: centerRect.midX, y: previewRect.maxY - 10))
        context.addLine(to: CGPoint(x: centerRect.midX, y: previewRect.maxY))
        context.move(to: CGPoint(x: previewRect.minX, y: centerRect.midY))
        context.addLine(to: CGPoint(x: previewRect.minX + 10, y: centerRect.midY))
        context.move(to: CGPoint(x: previewRect.maxX - 10, y: centerRect.midY))
        context.addLine(to: CGPoint(x: previewRect.maxX, y: centerRect.midY))
        context.strokePath()

        context.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.85))
        context.setLineWidth(2.0)
        context.stroke(centerRect.insetBy(dx: -0.5, dy: -0.5))
        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.98))
        context.setLineWidth(1.0)
        context.stroke(centerRect.insetBy(dx: 0.5, dy: 0.5))

        context.restoreGState()

        context.saveGState()
        context.addPath(previewPath)
        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
        context.setLineWidth(1.0)
        context.strokePath()
        context.restoreGState()

        let dividerY = previewRect.maxY + 5.5
        context.saveGState()
        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.10))
        context.setLineWidth(0.75)
        context.move(to: CGPoint(x: previewRect.minX + 2, y: dividerY))
        context.addLine(to: CGPoint(x: previewRect.maxX - 2, y: dividerY))
        context.strokePath()
        context.restoreGState()

        let footerTop = previewRect.maxY + 10
        let sampledColor = sampleColorAtCursor() ?? .inkBlack

        if let copiedMessage = copiedHexMessage {
            let dotRect = CGRect(x: previewRect.minX + 2, y: footerTop + 2.5, width: 9, height: 9)
            context.saveGState()
            context.setFillColor(RGBAColor.emeraldGreen.cgColor)
            context.fillEllipse(in: dotRect)
            context.restoreGState()

            let copiedAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold),
                .foregroundColor: NSColor(
                    srgbRed: 0.36,
                    green: 0.88,
                    blue: 0.56,
                    alpha: 1.0
                )
            ]
            (copiedMessage as NSString).draw(
                at: CGPoint(x: dotRect.maxX + 6, y: footerTop - 0.5),
                withAttributes: copiedAttrs
            )
        } else {
            let swatchRect = CGRect(x: previewRect.minX + 1, y: footerTop + 1.5, width: 11, height: 11)
            context.saveGState()
            context.setFillColor(sampledColor.cgColor)
            context.fillEllipse(in: swatchRect)
            context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.35))
            context.setLineWidth(1.0)
            context.strokeEllipse(in: swatchRect)
            context.restoreGState()

            let hexAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            (sampledColor.hexString as NSString).draw(
                at: CGPoint(x: swatchRect.maxX + 6, y: footerTop - 0.5),
                withAttributes: hexAttrs
            )

            let coordText = "\(Int(cursor.x.rounded())), \(Int(cursor.y.rounded()))" as NSString
            let coordAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .regular),
                .foregroundColor: NSColor.white.withAlphaComponent(0.55)
            ]
            let coordSize = coordText.size(withAttributes: coordAttrs)
            coordText.draw(
                at: CGPoint(x: previewRect.maxX - coordSize.width, y: footerTop + 1.0),
                withAttributes: coordAttrs
            )
        }
    }

    private func drawShortcutHintBar(into context: CGContext) {
        let hints: [(key: String, label: String)]
        switch state.phase {
        case .idle:
            hints = [
                ("Drag", "Area"),
                ("Space", "Window"),
                ("C", "Copy hex"),
                ("Esc", "Cancel")
            ]
        case .selecting, .repositioning:
            hints = [
                ("Space", "Move"),
                ("Shift", "Square"),
                ("Esc", "Cancel")
            ]
        case .windowHover:
            hints = [
                ("Click", "Capture window"),
                ("Space", "Area mode"),
                ("Esc", "Cancel")
            ]
        }

        let keyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.95)
        ]
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.76)
        ]

        let keyPadX: CGFloat = 6
        let keyPadY: CGFloat = 2.5
        let keyLabelGap: CGFloat = 5
        let itemGap: CGFloat = 14
        let barPadX: CGFloat = 12
        let barHeight: CGFloat = 32

        let measuredItems = hints.map { item -> (key: NSString, keySize: CGSize, label: NSString, labelSize: CGSize, totalW: CGFloat) in
            let k = item.key as NSString
            let l = item.label as NSString
            let ks = k.size(withAttributes: keyAttrs)
            let ls = l.size(withAttributes: labelAttrs)
            let total = ks.width + keyPadX * 2 + keyLabelGap + ls.width
            return (k, ks, l, ls, total)
        }

        let contentWidth = measuredItems.reduce(CGFloat(0)) { $0 + $1.totalW }
            + CGFloat(max(0, measuredItems.count - 1)) * itemGap
        let barWidth = contentWidth + barPadX * 2
        let barX = ((bounds.width - barWidth) * 0.5).rounded()
        let barY = (bounds.maxY - barHeight - 28).rounded()
        let barRect = CGRect(x: barX, y: barY, width: barWidth, height: barHeight)

        drawFrostedPill(in: barRect, cornerRadius: barHeight * 0.5, into: context)

        var cursorX = barRect.minX + barPadX
        for item in measuredItems {
            let capH = item.keySize.height + keyPadY * 2
            let capW = item.keySize.width + keyPadX * 2
            let capRect = CGRect(
                x: cursorX.rounded(),
                y: (barRect.midY - capH * 0.5).rounded(),
                width: capW.rounded(),
                height: capH.rounded()
            )
            let capPath = CGPath(roundedRect: capRect, cornerWidth: 5, cornerHeight: 5, transform: nil)
            context.saveGState()
            context.addPath(capPath)
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
            context.fillPath()
            context.addPath(capPath)
            context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
            context.setLineWidth(0.75)
            context.strokePath()
            context.restoreGState()

            item.key.draw(
                at: CGPoint(x: capRect.minX + keyPadX, y: capRect.minY + keyPadY),
                withAttributes: keyAttrs
            )

            cursorX = capRect.maxX + keyLabelGap
            item.label.draw(
                at: CGPoint(x: cursorX, y: barRect.midY - item.labelSize.height * 0.5),
                withAttributes: labelAttrs
            )
            cursorX += item.labelSize.width + itemGap
        }
    }

    private func drawZoomedPixels(
        in previewRect: CGRect,
        gridPixels: Int,
        magnification: CGFloat,
        into context: CGContext
    ) {
        let scale = max(1.0, snapshot.backingScale)
        let half = gridPixels / 2
        let centerPX = Int(floor(state.cursorLocation.x * scale))
        let centerPY = Int(floor(state.cursorLocation.y * scale))

        let desiredMinX = centerPX - half
        let desiredMinY = centerPY - half
        let desiredMaxX = desiredMinX + gridPixels
        let desiredMaxY = desiredMinY + gridPixels

        let clampedMinX = max(0, desiredMinX)
        let clampedMinY = max(0, desiredMinY)
        let clampedMaxX = min(snapshot.image.width, desiredMaxX)
        let clampedMaxY = min(snapshot.image.height, desiredMaxY)

        let cropWidth = clampedMaxX - clampedMinX
        let cropHeight = clampedMaxY - clampedMinY
        guard cropWidth > 0, cropHeight > 0 else { return }

        let cropRect = CGRect(x: clampedMinX, y: clampedMinY, width: cropWidth, height: cropHeight)
        guard let patch = snapshot.image.cropping(to: cropRect) else { return }

        let drawRect = CGRect(
            x: previewRect.minX + CGFloat(clampedMinX - desiredMinX) * magnification,
            y: previewRect.minY + CGFloat(clampedMinY - desiredMinY) * magnification,
            width: CGFloat(cropWidth) * magnification,
            height: CGFloat(cropHeight) * magnification
        )

        context.saveGState()
        context.interpolationQuality = .none
        DocumentRenderer.drawImageUpright(patch, in: drawRect, into: context)
        context.restoreGState()
    }

    private func drawFrostedPill(in rect: CGRect, cornerRadius: CGFloat, into context: CGContext) {
        let path = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -4),
            blur: 14,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.42)
        )
        context.addPath(path)
        context.setFillColor(CGColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 0.88))
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(path)
        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
        context.setLineWidth(1.0)
        context.strokePath()
        context.restoreGState()
    }
}
