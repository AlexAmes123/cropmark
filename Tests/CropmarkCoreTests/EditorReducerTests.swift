import CoreGraphics
import CropmarkCore
import Testing

@Suite("EditorReducer")
struct EditorReducerTests {
    private func makeState(width: CGFloat = 400, height: CGFloat = 300) -> EditorState {
        let doc = CanvasDocument(sourceSize: ImageSize(width: width, height: height))
        return EditorState(document: doc)
    }

    @Test("Creates every annotation kind via tool interactions")
    func createsAllAnnotationKinds() {
        var state = makeState()

        // Arrow
        state = EditorReducer.reduce(state: state, action: .selectTool(.arrow))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 20, y: 20)))
        state = EditorReducer.reduce(state: state, action: .pointerDragged(point: ImagePoint(x: 120, y: 80)))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 120, y: 80)))
        #expect(state.document.annotations.count == 1)
        if case let .arrow(start, end, _) = state.document.annotations[0].kind {
            #expect(start == ImagePoint(x: 20, y: 20))
            #expect(end == ImagePoint(x: 120, y: 80))
        } else {
            Issue.record("Expected arrow annotation")
        }

        // Rectangle
        state = EditorReducer.reduce(state: state, action: .selectTool(.rectangle))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 10, y: 10)))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 90, y: 60)))
        #expect(state.document.annotations.count == 2)
        if case let .rectangle(rect) = state.document.annotations[1].kind {
            #expect(rect == ImageRect(x: 10, y: 10, width: 80, height: 50))
        } else {
            Issue.record("Expected rectangle annotation")
        }

        // Ellipse
        state = EditorReducer.reduce(state: state, action: .selectTool(.ellipse))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 150, y: 40)))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 210, y: 100)))
        #expect(state.document.annotations.count == 3)
        if case let .ellipse(rect) = state.document.annotations[2].kind {
            #expect(rect == ImageRect(x: 150, y: 40, width: 60, height: 60))
        } else {
            Issue.record("Expected ellipse annotation")
        }

        // Highlight
        state = EditorReducer.reduce(state: state, action: .selectTool(.highlight))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 30, y: 120)))
        state = EditorReducer.reduce(state: state, action: .pointerDragged(point: ImagePoint(x: 80, y: 120)))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 130, y: 120)))
        #expect(state.document.annotations.count == 4)
        if case let .highlight(points) = state.document.annotations[3].kind {
            #expect(points.count >= 2)
        } else {
            Issue.record("Expected highlight annotation")
        }

        // Pen
        state = EditorReducer.reduce(state: state, action: .selectTool(.pen))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 40, y: 160)))
        state = EditorReducer.reduce(state: state, action: .pointerDragged(point: ImagePoint(x: 50, y: 170)))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 70, y: 180)))
        #expect(state.document.annotations.count == 5)
        if case let .pen(points) = state.document.annotations[4].kind {
            #expect(points.count >= 2)
        } else {
            Issue.record("Expected pen annotation")
        }

        // Text
        state = EditorReducer.reduce(state: state, action: .selectTool(.text))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 60, y: 200)))
        #expect(state.document.annotations.count == 6)
        let textID = state.document.annotations[5].id
        #expect(state.interaction == .editingText(id: textID))
        state = EditorReducer.reduce(state: state, action: .updateText(id: textID, text: "Look here"))
        state = EditorReducer.reduce(state: state, action: .finishTextEditing)
        #expect(state.interaction == .idle)
        if case let .text(_, text, _, _) = state.document.annotations[5].kind {
            #expect(text == "Look here")
        } else {
            Issue.record("Expected text annotation")
        }

        // Step badge
        state = EditorReducer.reduce(state: state, action: .selectTool(.stepBadge))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 260, y: 60)))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 300, y: 60)))
        #expect(state.document.annotations.count == 8)
        #expect(state.document.nextStepNumber == 3)
        if case let .stepBadge(_, firstNum) = state.document.annotations[6].kind,
           case let .stepBadge(_, secondNum) = state.document.annotations[7].kind {
            #expect(firstNum == 1)
            #expect(secondNum == 2)
        } else {
            Issue.record("Expected sequential step badges")
        }

        // Redact
        state = EditorReducer.reduce(state: state, action: .selectTool(.redact))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 200, y: 180)))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 320, y: 230)))
        #expect(state.document.annotations.count == 9)
        if case let .redact(rect, _) = state.document.annotations[8].kind {
            #expect(rect == ImageRect(x: 200, y: 180, width: 120, height: 50))
        } else {
            Issue.record("Expected redact annotation")
        }
    }

    @Test("Shift constrains rectangle creation to a 1:1 square")
    func shiftSquareLock() {
        var state = makeState()
        state = EditorReducer.reduce(state: state, action: .selectTool(.rectangle))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 50, y: 50), shiftPressed: true))
        state = EditorReducer.reduce(state: state, action: .pointerDragged(point: ImagePoint(x: 150, y: 90), shiftPressed: true))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 150, y: 90), shiftPressed: true))

        #expect(state.document.annotations.count == 1)
        if case let .rectangle(rect) = state.document.annotations[0].kind {
            #expect(rect.width == 100)
            #expect(rect.height == 100)
        } else {
            Issue.record("Expected square rectangle")
        }
    }

    @Test("Moving, resizing, and editing arrow endpoints each record a single undo step")
    func moveResizeAndArrowEndpointsWithSingleUndo() {
        var state = makeState()

        // Create rectangle (100, 100, 80x60)
        state = EditorReducer.reduce(state: state, action: .selectTool(.rectangle))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 100, y: 100)))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 180, y: 160)))
        let rectID = state.document.annotations[0].id
        let undoBeforeMove = state.history.undoCount

        // Move via Select tool on top edge away from resize handles (topLeft is 100,100; top is 140,100)
        state = EditorReducer.reduce(state: state, action: .selectTool(.select))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 120, y: 100)))
        state = EditorReducer.reduce(state: state, action: .pointerDragged(point: ImagePoint(x: 140, y: 115)))
        state = EditorReducer.reduce(state: state, action: .pointerDragged(point: ImagePoint(x: 160, y: 130)))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 160, y: 130)))

        #expect(state.history.undoCount == undoBeforeMove + 1)
        if case let .rectangle(moved) = state.document.annotations[0].kind {
            #expect(moved == ImageRect(x: 140, y: 130, width: 80, height: 60))
        } else {
            Issue.record("Expected moved rectangle")
        }

        // Resize bottomRight handle from (220, 190) to (260, 220)
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 220, y: 190)))
        state = EditorReducer.reduce(state: state, action: .pointerDragged(point: ImagePoint(x: 240, y: 205)))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 260, y: 220)))

        #expect(state.history.undoCount == undoBeforeMove + 2)
        if case let .rectangle(resized) = state.document.annotations[0].kind {
            #expect(resized == ImageRect(x: 140, y: 130, width: 120, height: 90))
        } else {
            Issue.record("Expected resized rectangle")
        }

        // Undo resize returns to moved state
        state = EditorReducer.reduce(state: state, action: .undo)
        if case let .rectangle(restored) = state.document.annotations[0].kind {
            #expect(restored == ImageRect(x: 140, y: 130, width: 80, height: 60))
        } else {
            Issue.record("Expected undone resize")
        }

        // Undo move returns to original position
        state = EditorReducer.reduce(state: state, action: .undo)
        if case let .rectangle(orig) = state.document.annotations[0].kind {
            #expect(orig == ImageRect(x: 100, y: 100, width: 80, height: 60))
        } else {
            Issue.record("Expected undone move")
        }
        #expect(state.selectedAnnotationID == rectID)

        // Create arrow and drag its control handle to bend it, and end handle to move tip
        state = EditorReducer.reduce(state: state, action: .selectTool(.arrow))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 20, y: 200)))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 220, y: 200)))

        state = EditorReducer.reduce(state: state, action: .selectTool(.select))
        // Midpoint control handle is at (120, 200)
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 120, y: 200)))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 120, y: 170)))

        if case let .arrow(start, end, curvature) = state.document.annotations[1].kind {
            #expect(start == ImagePoint(x: 20, y: 200))
            #expect(end == ImagePoint(x: 220, y: 200))
            #expect(abs(curvature) > 40)
        } else {
            Issue.record("Expected curved arrow")
        }

        // Drag end handle to (250, 210)
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 220, y: 200)))
        state = EditorReducer.reduce(state: state, action: .pointerUp(point: ImagePoint(x: 250, y: 210)))
        if case let .arrow(_, end, _) = state.document.annotations[1].kind {
            #expect(end == ImagePoint(x: 250, y: 210))
        } else {
            Issue.record("Expected moved arrow tip")
        }
    }

    @Test("Crop apply translates existing annotations, cancel discards draft, and reset restores full bounds")
    func cropApplyCancelReset() {
        var state = makeState(width: 400, height: 300)

        // Place a step badge at (150, 120)
        state = EditorReducer.reduce(state: state, action: .selectTool(.stepBadge))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 150, y: 120)))

        // Enter crop tool and cancel
        state = EditorReducer.reduce(state: state, action: .selectTool(.crop))
        state = EditorReducer.reduce(state: state, action: .setDraftCrop(ImageRect(x: 50, y: 40, width: 200, height: 150)))
        state = EditorReducer.reduce(state: state, action: .cancelCrop)
        #expect(state.document.cropRect == nil)
        #expect(state.draftCropRect == nil)
        #expect(state.activeTool == .select)

        // Enter crop tool and apply (50, 40, 200x150)
        state = EditorReducer.reduce(state: state, action: .selectTool(.crop))
        state = EditorReducer.reduce(state: state, action: .setDraftCrop(ImageRect(x: 50, y: 40, width: 200, height: 150)))
        state = EditorReducer.reduce(state: state, action: .applyCrop)

        #expect(state.document.cropRect == ImageRect(x: 50, y: 40, width: 200, height: 150))
        #expect(state.document.croppedSize == ImageSize(width: 200, height: 150))
        if case let .stepBadge(center, _) = state.document.annotations[0].kind {
            // Badge stays pinned to the same image pixel (150 - 50, 120 - 40)
            #expect(center == ImagePoint(x: 100, y: 80))
        } else {
            Issue.record("Expected translated step badge")
        }

        // Reset crop shifts badge back to (150, 120)
        state = EditorReducer.reduce(state: state, action: .resetCrop)
        #expect(state.document.cropRect == nil)
        if case let .stepBadge(center, _) = state.document.annotations[0].kind {
            #expect(center == ImagePoint(x: 150, y: 120))
        } else {
            Issue.record("Expected restored step badge position")
        }

        // Undo brings crop back
        state = EditorReducer.reduce(state: state, action: .undo)
        #expect(state.document.cropRect == ImageRect(x: 50, y: 40, width: 200, height: 150))
    }

    @Test("Duplicate, nudge, reorder, delete, and live backdrop preview coalescing")
    func duplicateNudgeDeleteAndBackdropCoalescing() {
        var state = makeState()

        // Create step badge #1
        state = EditorReducer.reduce(state: state, action: .selectTool(.stepBadge))
        state = EditorReducer.reduce(state: state, action: .pointerDown(point: ImagePoint(x: 80, y: 80)))
        let firstID = state.document.annotations[0].id

        // Duplicate creates badge #2 offset by (20, 20)
        state = EditorReducer.reduce(state: state, action: .duplicateSelected)
        #expect(state.document.annotations.count == 2)
        let secondID = state.document.annotations[1].id
        #expect(state.selectedAnnotationID == secondID)
        if case let .stepBadge(center, number) = state.document.annotations[1].kind {
            #expect(center == ImagePoint(x: 100, y: 100))
            #expect(number == 2)
        } else {
            Issue.record("Expected duplicated step badge #2")
        }

        // Nudge selected by (-5, 10)
        state = EditorReducer.reduce(state: state, action: .nudgeSelected(dx: -5, dy: 10))
        if case let .stepBadge(center, _) = state.document.annotations[1].kind {
            #expect(center == ImagePoint(x: 95, y: 110))
        }

        // Send backward swaps z-order
        state = EditorReducer.reduce(state: state, action: .sendBackward)
        #expect(state.document.annotations.map(\.id) == [secondID, firstID])
        state = EditorReducer.reduce(state: state, action: .bringForward)
        #expect(state.document.annotations.map(\.id) == [firstID, secondID])

        // Delete removes selected annotation
        state = EditorReducer.reduce(state: state, action: .deleteSelected)
        #expect(state.document.annotations.count == 1)
        #expect(state.selectedAnnotationID == nil)

        // Live backdrop preview slider drags coalesce into 1 undo step on commit
        let undoCountBeforeSlider = state.history.undoCount
        var style = BackdropStyle.preset(.oceanDepth)
        style.padding = 40
        state = EditorReducer.reduce(state: state, action: .updateBackdrop(style, commit: false))
        style.padding = 60
        state = EditorReducer.reduce(state: state, action: .updateBackdrop(style, commit: false))
        style.padding = 80
        state = EditorReducer.reduce(state: state, action: .updateBackdrop(style, commit: true))

        #expect(state.document.backdrop.padding == 80)
        #expect(state.history.undoCount == undoCountBeforeSlider + 1)

        state = EditorReducer.reduce(state: state, action: .undo)
        #expect(!state.document.backdrop.isEnabled)
    }

    @Test("EditorTool shortcuts map all 10 tools and RGBAColor hex parsing round-trips")
    func toolShortcutsAndColorHexRoundTrip() {
        let expected: [(Character, EditorTool)] = [
            ("v", .select), ("c", .crop), ("a", .arrow), ("r", .rectangle), ("o", .ellipse),
            ("h", .highlight), ("p", .pen), ("t", .text), ("n", .stepBadge), ("b", .redact)
        ]
        for (key, tool) in expected {
            #expect(EditorTool.fromShortcut(key) == tool)
            #expect(EditorTool.fromShortcut(Character(String(key).uppercased())) == tool)
        }
        #expect(EditorTool.fromShortcut("z") == nil)

        for color in RGBAColor.palette {
            let parsed = RGBAColor(hex: color.hexString)
            #expect(parsed?.hexString == color.hexString)
        }
        #expect(RGBAColor(hex: "invalid") == nil)
    }
}
