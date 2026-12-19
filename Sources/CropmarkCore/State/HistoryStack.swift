import Foundation

public struct HistoryStack<Value: Equatable & Sendable>: Equatable, Sendable {
    public let maxDepth: Int
    public private(set) var current: Value
    private var past: [Value]
    private var future: [Value]

    public init(initial: Value, maxDepth: Int = 100) {
        self.maxDepth = max(1, maxDepth)
        self.current = initial
        self.past = []
        self.future = []
    }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }
    public var undoCount: Int { past.count }
    public var redoCount: Int { future.count }

    public mutating func push(_ newValue: Value) {
        guard newValue != current else {
            return
        }
        past.append(current)
        if past.count > maxDepth {
            past.removeFirst(past.count - maxDepth)
        }
        current = newValue
        future.removeAll(keepingCapacity: true)
    }

    public mutating func replaceCurrent(_ newValue: Value) {
        current = newValue
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = past.popLast() else {
            return false
        }
        future.append(current)
        current = previous
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let next = future.popLast() else {
            return false
        }
        past.append(current)
        if past.count > maxDepth {
            past.removeFirst(past.count - maxDepth)
        }
        current = next
        return true
    }
}
