import SwiftUI
import PencilKit

/// In Apple Pencil mode fingers belong to the card below: scrolling, links and
/// audio buttons keep working while the whiteboard is shown.
final class PassthroughCanvasView: PKCanvasView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if drawingPolicy == .pencilOnly, let touches = event?.allTouches, !touches.isEmpty,
           touches.allSatisfy({ $0.type != .pencil }) { return nil }
        return super.hitTest(point, with: event)
    }
}
struct WhiteboardCanvas: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    var pencilOnly = false
    var eraser = false
    var penColor: UIColor?
    var penWidth: CGFloat = 3
    var toolPickerVisible = true
    var penColorChanged: (UIColor) -> Void = { _ in }
    var penWidthChanged: (CGFloat) -> Void = { _ in }
    /// Receives the drawing as it was before the user's change.
    var userDrawingChanged: (PKDrawing) -> Void = { _ in }
    var eraserChanged: (Bool) -> Void = { _ in }
    func makeCoordinator() -> Coordinator { Coordinator(drawing: $drawing) }
    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PassthroughCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        canvas.tool = eraser ? PKEraserTool(.vector) : Self.pen(penColor, width: penWidth)
        context.coordinator.eraser = eraser
        context.coordinator.eraserChanged = eraserChanged
        canvas.delegate = context.coordinator
        canvas.isAccessibilityElement = true
        canvas.accessibilityLabel = AppText.localized("手書きキャンバス")
        canvas.accessibilityIdentifier = "whiteboard"
        canvas.drawing = drawing
        canvas.accessibilityValue = AppText.localized("\(drawing.strokes.count)本の描線")
        context.coordinator.canvas = canvas
        context.coordinator.penColorRGBA = penColor?.whiteboardRGBA
        context.coordinator.penWidth = penWidth
        context.coordinator.penColorChanged = penColorChanged
        context.coordinator.penWidthChanged = penWidthChanged
        context.coordinator.userDrawingChanged = userDrawingChanged
        context.coordinator.toolPickerVisible = toolPickerVisible
        DispatchQueue.main.async {
            let picker = PKToolPicker()
            context.coordinator.picker = picker
            picker.stateAutosaveName = "whiteboard" // Keeps the palette where it was left.
            picker.selectedTool = canvas.tool
            picker.addObserver(canvas)
            picker.addObserver(context.coordinator)
            picker.setVisible(context.coordinator.toolPickerVisible, forFirstResponder: canvas)
            canvas.becomeFirstResponder()
        }
        return canvas
    }
    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        let coordinator = context.coordinator
        coordinator.drawing = $drawing
        coordinator.penColorChanged = penColorChanged
        coordinator.penWidthChanged = penWidthChanged
        coordinator.userDrawingChanged = userDrawingChanged
        coordinator.eraserChanged = eraserChanged
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        canvas.accessibilityValue = AppText.localized("\(drawing.strokes.count)本の描線")
        let nextColorRGBA = penColor?.whiteboardRGBA
        let penStyleChanged = coordinator.penColorRGBA != nextColorRGBA || abs(coordinator.penWidth - penWidth) > 0.05
        coordinator.penColorRGBA = nextColorRGBA
        coordinator.penWidth = penWidth
        if coordinator.eraser != eraser {
            coordinator.eraser = eraser
            canvas.tool = eraser ? PKEraserTool(.vector) : Self.pen(penColor, width: penWidth)
            coordinator.picker?.selectedTool = canvas.tool
        } else if !eraser && penStyleChanged {
            let updatedPen = Self.pen(penColor, width: penWidth)
            canvas.tool = updatedPen
            coordinator.picker?.selectedTool = updatedPen
        }
        if coordinator.toolPickerVisible != toolPickerVisible {
            coordinator.toolPickerVisible = toolPickerVisible
            coordinator.picker?.setVisible(toolPickerVisible, forFirstResponder: canvas)
        }
        if canvas.drawing.dataRepresentation() != drawing.dataRepresentation() {
            coordinator.suppressUserCallback = true
            canvas.drawing = drawing
            coordinator.suppressUserCallback = false
        }
    }
    static func dismantleUIView(_ canvas: PKCanvasView, coordinator: Coordinator) {
        coordinator.picker?.setVisible(false, forFirstResponder: canvas)
        coordinator.picker?.removeObserver(canvas)
        coordinator.picker?.removeObserver(coordinator)
        canvas.resignFirstResponder()
    }
    static func pen(_ color: UIColor?, width: CGFloat = 3) -> PKInkingTool {
        PKInkingTool(.pen, color: color ?? .systemBlue, width: min(40, max(1, width)))
    }
    final class Coordinator: NSObject, PKCanvasViewDelegate, PKToolPickerObserver {
        var drawing: Binding<PKDrawing>
        var picker: PKToolPicker?
        var eraser = false
        var penColorRGBA: UInt32?
        var penWidth: CGFloat = 3
        var toolPickerVisible = true
        var suppressUserCallback = false
        var penColorChanged: (UIColor) -> Void = { _ in }
        var penWidthChanged: (CGFloat) -> Void = { _ in }
        var userDrawingChanged: (PKDrawing) -> Void = { _ in }
        var eraserChanged: (Bool) -> Void = { _ in }
        weak var canvas: PKCanvasView?
        init(drawing: Binding<PKDrawing>) { self.drawing = drawing }
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            // A programmatic update can be reported later, when nothing differs any more.
            let previous = drawing.wrappedValue
            guard previous.dataRepresentation() != canvasView.drawing.dataRepresentation() else { return }
            if !suppressUserCallback { userDrawingChanged(previous) }
            drawing.wrappedValue = canvasView.drawing
        }
        func toolPickerSelectedToolDidChange(_ toolPicker: PKToolPicker) {
            if let ink = toolPicker.selectedTool as? PKInkingTool {
                penColorRGBA = ink.color.whiteboardRGBA
                penWidth = ink.width
                penColorChanged(ink.color)
                penWidthChanged(ink.width)
                if eraser { eraser = false; eraserChanged(false) }
            } else if toolPicker.selectedTool is PKEraserTool, !eraser {
                eraser = true; eraserChanged(true)
            }
        }
    }
}

extension UIColor {
    var whiteboardRGBA: UInt32 {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func byte(_ value: CGFloat) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        return byte(red) << 24 | byte(green) << 16 | byte(blue) << 8 | byte(alpha)
    }
    convenience init(whiteboardRGBA value: UInt32) {
        func part(_ shift: UInt32) -> CGFloat { CGFloat((value >> shift) & 0xFF) / 255 }
        self.init(red: part(24), green: part(16), blue: part(8), alpha: part(0))
    }
}
