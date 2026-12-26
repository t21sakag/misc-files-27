import Foundation

@main
struct WhiteboardPreferencesSmoke {
    static func main() {
        var value = WhiteboardPreferences.load(nil, legacyStylusOnly: true)
        precondition(!value.enabled && value.visible && value.stylusOnly && !value.showsCanvas)
        precondition(WhiteboardPreferences.load(Data("broken".utf8)) == WhiteboardPreferences())

        value.toggleVisible()
        precondition(value.visible, "hiding requires an enabled whiteboard")
        value.toggleEnabled()
        precondition(value.enabled && value.visible && value.showsCanvas)
        value.toggleVisible()
        precondition(value.enabled && !value.visible && !value.showsCanvas)
        value.toggleEnabled()
        precondition(!value.enabled && !value.visible)
        value.toggleEnabled()
        precondition(value.showsCanvas, "re-enabling shows the whiteboard again")

        value.setPenColor(0xFF0000FF, dark: false)
        value.setPenColor(0x00FF00FF, dark: true)
        precondition(value.penColor(dark: false) == 0xFF0000FF && value.penColor(dark: true) == 0x00FF00FF)

        let restored = WhiteboardPreferences.load(value.encoded())
        precondition(restored == value)
        precondition(WhiteboardPreferences.key(deckID: "42") != WhiteboardPreferences.key(deckID: "43"))

        // Legacy payload without strokeWidth / brushes must decode with default strokeWidth=3 and empty brushes
        let legacyJSON = #"{"enabled":true,"visible":false,"stylusOnly":true,"lightPenColor":4278190335}"#.data(using: .utf8)!
        let fromLegacy = WhiteboardPreferences.load(legacyJSON)
        precondition(fromLegacy.enabled && !fromLegacy.visible && fromLegacy.stylusOnly)
        precondition(fromLegacy.clampedStrokeWidth == 3)
        precondition(fromLegacy.brushes(dark: false).isEmpty && fromLegacy.brushes(dark: true).isEmpty)

        // The eraser keeps its kind, and a width for each kind.
        var eraser = WhiteboardEraser.load(nil)
        precondition(eraser.kind == .strokes && eraser.width == nil)
        eraser.remember(.ink, width: 24)
        eraser.remember(.fixedInk, width: 40)
        eraser.remember(.ink, width: .nan)
        let restoredEraser = WhiteboardEraser.load(eraser.encoded())
        precondition(restoredEraser == eraser && restoredEraser.kind == .ink && restoredEraser.width == 24)

        // Per-deck brush persistence and selection (XML078 / XML108)
        value.addBrush(colorRGBA: 0x112233FF, width: 12, dark: false)
        value.addBrush(colorRGBA: 0x445566FF, width: 6, dark: false)
        precondition(value.brushes(dark: false).count == 2)
        precondition(value.penColor(dark: false) == 0x445566FF && value.clampedStrokeWidth == 6)
        value.selectBrush(0, dark: false)
        precondition(value.penColor(dark: false) == 0x112233FF && value.clampedStrokeWidth == 12)
        let brushRestored = WhiteboardPreferences.load(value.encoded())
        precondition(brushRestored == value)
        value.removeBrush(at: 0, dark: false)
        precondition(value.brushes(dark: false).count == 1)

        // A saved brush takes the current pen in place, but never becomes a duplicate.
        var pens = WhiteboardPreferences()
        pens.addBrush(colorRGBA: 0xFF0000FF, width: 3, dark: false)
        pens.addBrush(colorRGBA: 0x00FF00FF, width: 6, dark: false)
        pens.setStrokeWidth(12)
        pens.replaceBrush(at: 0, colorRGBA: 0x0000FFFF, dark: false)
        precondition(pens.brushes(dark: false).map(\.colorRGBA) == [0x0000FFFF, 0x00FF00FF] && pens.brushes(dark: false)[0].width == 12)
        pens.setStrokeWidth(6)
        pens.replaceBrush(at: 0, colorRGBA: 0x00FF00FF, dark: false)
        precondition(pens.brushes(dark: false).count == 2 && pens.brushes(dark: false)[0].width == 12)
        pens.replaceBrush(at: 5, colorRGBA: 0, dark: true)
        precondition(pens.brushes(dark: true).isEmpty)

        // Drawing, erasing and clearing share one undo/redo history.
        var strokes = ["one", "two", "three"]
        var history = WhiteboardStrokeHistory<String>()
        precondition(!history.canUndo && !history.canRedo && !history.undo(from: &strokes))
        history.record(previous: strokes)
        strokes.removeFirst() // The first stroke was erased.
        precondition(history.undo(from: &strokes) && strokes == ["one", "two", "three"], "Undo returns the erased stroke, not a later one")
        precondition(history.redo(into: &strokes) && strokes == ["two", "three"] && history.canUndo)
        history.record(previous: strokes)
        strokes = []
        precondition(!history.canRedo, "A new change clears redo")
        precondition(history.undo(from: &strokes) && strokes == ["two", "three"], "Clearing can be undone")
        precondition(history.undo(from: &strokes) && strokes == ["one", "two", "three"] && !history.canUndo)
        history.clear()
        precondition(!history.canUndo && !history.canRedo)
        var hidden = WhiteboardPreferences()
        hidden.toolPickerVisible = false
        precondition(!WhiteboardPreferences.load(hidden.encoded()).toolPickerVisible)
        precondition(WhiteboardPreferences.load(Data("{\"enabled\":true}".utf8)).toolPickerVisible)

        print("whiteboard preferences smoke passed")
    }
}
