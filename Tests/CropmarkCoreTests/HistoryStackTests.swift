import CropmarkCore
import Testing

@Suite("HistoryStack")
struct HistoryStackTests {
    @Test("Push, undo, and redo navigate states accurately")
    func pushUndoRedo() {
        var stack = HistoryStack(initial: "v0")
        #expect(!stack.canUndo)
        #expect(!stack.canRedo)

        stack.push("v1")
        stack.push("v2")
        #expect(stack.current == "v2")
        #expect(stack.canUndo)
        #expect(!stack.canRedo)
        #expect(stack.undoCount == 2)

        let undo1 = stack.undo()
        #expect(undo1)
        #expect(stack.current == "v1")
        #expect(stack.canUndo)
        #expect(stack.canRedo)

        let undo2 = stack.undo()
        #expect(undo2)
        #expect(stack.current == "v0")
        #expect(!stack.canUndo)
        #expect(stack.canRedo)

        let undo3 = stack.undo()
        #expect(!undo3)
        #expect(stack.current == "v0")

        let redo1 = stack.redo()
        #expect(redo1)
        #expect(stack.current == "v1")
        let redo2 = stack.redo()
        #expect(redo2)
        #expect(stack.current == "v2")
        let redo3 = stack.redo()
        #expect(!redo3)
    }

    @Test("Pushing after undo clears the redo branch")
    func pushClearsRedoBranch() {
        var stack = HistoryStack(initial: 0)
        stack.push(1)
        stack.push(2)
        stack.undo()
        #expect(stack.current == 1)
        #expect(stack.canRedo)

        stack.push(3)
        #expect(stack.current == 3)
        #expect(!stack.canRedo)
        #expect(stack.redoCount == 0)

        stack.undo()
        #expect(stack.current == 1)
    }

    @Test("Pushing an identical value is ignored as a no-op")
    func noOpPushDeduplication() {
        var stack = HistoryStack(initial: 42)
        stack.push(42)
        #expect(!stack.canUndo)
        #expect(stack.undoCount == 0)

        stack.push(99)
        stack.push(99)
        #expect(stack.undoCount == 1)
        stack.undo()
        #expect(stack.current == 42)
    }

    @Test("Max depth evicts oldest states when exceeded")
    func maxDepthEviction() {
        var stack = HistoryStack(initial: 0, maxDepth: 3)
        for value in 1...5 {
            stack.push(value)
        }
        #expect(stack.current == 5)
        #expect(stack.undoCount == 3)

        var popped: [Int] = []
        while stack.undo() {
            popped.append(stack.current)
        }
        #expect(popped == [4, 3, 2])
        #expect(!stack.canUndo)
    }
}
