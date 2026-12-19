import AppKit
import CoreGraphics
import CropmarkCore
import Foundation
import ScreenCaptureKit

public enum ScreenCaptureError: Error, LocalizedError, Sendable {
    case permissionDenied
    case displayNotFound
    case captureFailed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording permission is required. Enable Cropmark in System Settings > Privacy & Security > Screen Recording."
        case .displayNotFound:
            return "The target display could not be found."
        case let .captureFailed(reason):
            return "Screen capture failed: \(reason)"
        }
    }
}

public struct CapturedDisplaySnapshot: Sendable {
    public let displayID: CGDirectDisplayID
    public let screenFrame: CGRect
    public let backingScale: CGFloat
    public let image: CGImage
    public let windows: [WindowCandidate]

    public init(
        displayID: CGDirectDisplayID,
        screenFrame: CGRect,
        backingScale: CGFloat,
        image: CGImage,
        windows: [WindowCandidate]
    ) {
        self.displayID = displayID
        self.screenFrame = screenFrame
        self.backingScale = backingScale
        self.image = image
        self.windows = windows
    }
}

public struct CapturedResult: Sendable {
    public let image: CGImage
    public let backingScale: CGFloat
    public let sourceName: String

    public init(image: CGImage, backingScale: CGFloat, sourceName: String) {
        self.image = image
        self.backingScale = backingScale
        self.sourceName = sourceName
    }
}

extension NSScreen {
    public var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map {
            CGDirectDisplayID($0.uint32Value)
        }
    }
}

public enum ScreenCaptureService {
    private static let ignoredOwnerNames: Set<String> = [
        "Window Server",
        "Dock",
        "Wallpaper",
        "Notification Center"
    ]

    public static func hasScreenRecordingPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    public static func requestPermissionIfNeeded() -> Bool {
        if hasScreenRecordingPermission() {
            return true
        }
        return CGRequestScreenCaptureAccess()
    }

    @MainActor
    public static func openSystemSettingsPrivacyPane() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    @MainActor
    public static func captureDisplaySnapshot(for screen: NSScreen) async throws -> CapturedDisplaySnapshot {
        guard let displayID = screen.displayID else {
            throw ScreenCaptureError.displayNotFound
        }

        let screenFrame = screen.frame
        let backingScale = max(1.0, screen.backingScaleFactor)
        return try await performDisplaySnapshotCapture(
            displayID: displayID,
            screenFrame: screenFrame,
            backingScale: backingScale
        )
    }

    private static func performDisplaySnapshotCapture(
        displayID: CGDirectDisplayID,
        screenFrame: CGRect,
        backingScale: CGFloat
    ) async throws -> CapturedDisplaySnapshot {
        let shareableContent: SCShareableContent
        do {
            shareableContent = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw mapCaptureError(error)
        }

        guard let scDisplay = shareableContent.displays.first(where: { $0.displayID == displayID }) else {
            throw ScreenCaptureError.displayNotFound
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excludedApps = shareableContent.applications.filter { $0.processID == ownPID }
        let contentFilter = SCContentFilter(
            display: scDisplay,
            excludingApplications: excludedApps,
            exceptingWindows: []
        )

        let config = SCStreamConfiguration()
        config.width = max(1, Int((scDisplay.frame.width * backingScale).rounded()))
        config.height = max(1, Int((scDisplay.frame.height * backingScale).rounded()))
        config.showsCursor = false
        config.scalesToFit = false
        config.captureResolution = .best
        config.colorSpaceName = CGColorSpace.sRGB

        let windows = extractWindowCandidates(
            from: shareableContent.windows,
            display: scDisplay,
            ownPID: ownPID
        )

        let image: CGImage
        do {
            image = try await SCScreenshotManager.captureImage(
                contentFilter: contentFilter,
                configuration: config
            )
        } catch {
            throw mapCaptureError(error)
        }

        return CapturedDisplaySnapshot(
            displayID: displayID,
            screenFrame: screenFrame,
            backingScale: backingScale,
            image: image,
            windows: windows
        )
    }

    public static func captureWindow(
        windowID: UInt32,
        backingScale: CGFloat,
        fallbackSnapshot: CapturedDisplaySnapshot? = nil
    ) async throws -> CapturedResult {
        let safeScale = max(1.0, backingScale)

        let shareableContent: SCShareableContent?
        do {
            shareableContent = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        } catch {
            if let fallback = fallbackWindowCapture(windowID: windowID, snapshot: fallbackSnapshot) {
                return fallback
            }
            throw mapCaptureError(error)
        }

        if let scWindow = shareableContent?.windows.first(where: { $0.windowID == windowID }) {
            let filter = SCContentFilter(desktopIndependentWindow: scWindow)
            let contentRect = filter.contentRect.width > 0 && filter.contentRect.height > 0
                ? filter.contentRect
                : scWindow.frame

            let config = SCStreamConfiguration()
            config.width = max(1, Int((contentRect.width * safeScale).rounded()))
            config.height = max(1, Int((contentRect.height * safeScale).rounded()))
            config.showsCursor = false
            config.scalesToFit = false
            config.captureResolution = .best
            config.ignoreShadowsSingleWindow = false
            config.colorSpaceName = CGColorSpace.sRGB

            let owner = scWindow.owningApplication?.applicationName ?? "Window"
            let title = scWindow.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let sourceName = formatWindowSourceName(owner: owner, title: title)

            do {
                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                )
                return CapturedResult(image: image, backingScale: safeScale, sourceName: sourceName)
            } catch {
                if let fallback = fallbackWindowCapture(windowID: windowID, snapshot: fallbackSnapshot) {
                    return fallback
                }
                throw mapCaptureError(error)
            }
        }

        if let fallback = fallbackWindowCapture(windowID: windowID, snapshot: fallbackSnapshot) {
            return fallback
        }

        throw ScreenCaptureError.captureFailed("The selected window is no longer available.")
    }

    @MainActor
    public static func captureFullDisplay(for screen: NSScreen) async throws -> CapturedResult {
        let snapshot = try await captureDisplaySnapshot(for: screen)
        let name = screen.localizedName.isEmpty ? "Display" : screen.localizedName
        return CapturedResult(
            image: snapshot.image,
            backingScale: snapshot.backingScale,
            sourceName: name
        )
    }

    private static func extractWindowCandidates(
        from scWindows: [SCWindow],
        display: SCDisplay,
        ownPID: pid_t
    ) -> [WindowCandidate] {
        let displayOrigin = display.frame.origin
        let displayLocalBounds = ImageRect(
            x: 0,
            y: 0,
            width: display.frame.width,
            height: display.frame.height
        )

        var candidates: [WindowCandidate] = []
        candidates.reserveCapacity(scWindows.count)

        for window in scWindows {
            guard window.isOnScreen, window.windowLayer == 0 else {
                continue
            }
            guard let app = window.owningApplication, app.processID != ownPID else {
                continue
            }
            let ownerName = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ownerName.isEmpty, !ignoredOwnerNames.contains(ownerName) else {
                continue
            }
            guard window.frame.width >= 32, window.frame.height >= 32 else {
                continue
            }

            let localRect = ImageRect(
                x: window.frame.origin.x - displayOrigin.x,
                y: window.frame.origin.y - displayOrigin.y,
                width: window.frame.width,
                height: window.frame.height
            )
            guard localRect.intersects(displayLocalBounds) else {
                continue
            }

            let clamped = localRect.clamped(to: displayLocalBounds)
            guard clamped.width >= 24, clamped.height >= 24 else {
                continue
            }

            let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            candidates.append(
                WindowCandidate(
                    id: window.windowID,
                    title: title,
                    ownerName: ownerName,
                    frame: clamped
                )
            )
        }

        return candidates
    }

    private static func fallbackWindowCapture(
        windowID: UInt32,
        snapshot: CapturedDisplaySnapshot?
    ) -> CapturedResult? {
        guard let snapshot,
              let candidate = snapshot.windows.first(where: { $0.id == windowID }) else {
            return nil
        }

        let scale = max(1.0, snapshot.backingScale)
        let pixelCrop = ImageRect(
            x: candidate.frame.x * scale,
            y: candidate.frame.y * scale,
            width: candidate.frame.width * scale,
            height: candidate.frame.height * scale
        )
        let cropped = DocumentRenderer.cropImage(snapshot.image, cropRect: pixelCrop)
        let sourceName = formatWindowSourceName(owner: candidate.ownerName, title: candidate.title)
        return CapturedResult(image: cropped, backingScale: scale, sourceName: sourceName)
    }

    private static func formatWindowSourceName(owner: String, title: String) -> String {
        if title.isEmpty || title == owner {
            return owner
        }
        return "\(owner) — \(title)"
    }

    private static func mapCaptureError(_ error: Error) -> ScreenCaptureError {
        if let captureError = error as? ScreenCaptureError {
            return captureError
        }
        let nsError = error as NSError
        if nsError.domain == SCStreamErrorDomain,
           nsError.code == SCStreamError.userDeclined.rawValue {
            return .permissionDenied
        }
        if !hasScreenRecordingPermission() {
            return .permissionDenied
        }
        return .captureFailed(error.localizedDescription)
    }
}
