import Carbon.HIToolbox
import Foundation

public enum HotKeyAction: UInt32, CaseIterable, Sendable {
    case captureArea = 1
    case captureWindow = 2
    case openClipboard = 3

    public var keyCode: UInt32 {
        switch self {
        case .captureArea:
            return UInt32(kVK_ANSI_6)
        case .captureWindow:
            return UInt32(kVK_ANSI_7)
        case .openClipboard:
            return UInt32(kVK_ANSI_8)
        }
    }

    public var modifiers: UInt32 {
        UInt32(cmdKey | shiftKey)
    }

    public var shortcutLabel: String {
        switch self {
        case .captureArea: "⌘⇧6"
        case .captureWindow: "⌘⇧7"
        case .openClipboard: "⌘⇧8"
        }
    }
}

private final class CarbonHotKeyHandles: @unchecked Sendable {
    var hotKeyRefs: [EventHotKeyRef] = []
    var eventHandlerRef: EventHandlerRef?

    func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()

        if let handlerRef = eventHandlerRef {
            RemoveEventHandler(handlerRef)
            eventHandlerRef = nil
        }
    }

    deinit {
        unregisterAll()
    }
}

private func fourCharCode(_ string: String) -> OSType {
    string.utf8.reduce(0) { ($0 << 8) | OSType($1) }
}

@MainActor
public final class HotKeyManager {
    private static let crpmSignature: OSType = fourCharCode("CRPM")

    private let handles = CarbonHotKeyHandles()
    private var actionHandler: (@MainActor (HotKeyAction) -> Void)?

    public init() {}

    public func registerAll(onAction: @escaping @MainActor (HotKeyAction) -> Void) {
        unregisterAll()
        self.actionHandler = onAction

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, eventRef, userData in
            guard let eventRef, let userData else {
                return OSStatus(eventNotHandledErr)
            }

            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )

            guard status == noErr,
                  hotKeyID.signature == HotKeyManager.crpmSignature,
                  let action = HotKeyAction(rawValue: hotKeyID.id) else {
                return OSStatus(eventNotHandledErr)
            }

            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            Task { @MainActor [weak manager] in
                manager?.dispatch(action)
            }
            return noErr
        }

        var handlerRef: EventHandlerRef?
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            userData,
            &handlerRef
        )
        guard installStatus == noErr, let handlerRef else {
            return
        }
        handles.eventHandlerRef = handlerRef

        for action in HotKeyAction.allCases {
            var hotKeyRef: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: Self.crpmSignature, id: action.rawValue)
            let registerStatus = RegisterEventHotKey(
                action.keyCode,
                action.modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )
            if registerStatus == noErr, let hotKeyRef {
                handles.hotKeyRefs.append(hotKeyRef)
            }
        }
    }

    public func unregisterAll() {
        handles.unregisterAll()
        actionHandler = nil
    }

    private func dispatch(_ action: HotKeyAction) {
        actionHandler?(action)
    }
}
