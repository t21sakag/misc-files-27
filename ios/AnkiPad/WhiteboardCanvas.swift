import SwiftUI
import PencilKit
import UIKit.UIGestureRecognizerSubclass

/// In Apple Pencil mode fingers belong to the card below: scrolling, links and
/// audio buttons keep working while the whiteboard is shown.
final class PassthroughCanvasView: PKCanvasView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if drawingPolicy == .pencilOnly, let touches = event?.allTouches, !touches.isEmpty,
           touches.allSatisfy({ $0.type != .pencil }) { return nil }
        return super.hitTest(point, with: event)
    }
    /// The canvas has the focus for the palette, not for typing. Without a view of its own, iPadOS 27 brings
    /// the keyboard up as soon as a menu opens over it.
    private let noKeyboard = UIView(frame: .zero)
    override var inputView: UIView? { noKeyboard }
    override init(frame: CGRect) {
        super.init(frame: frame)
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    /// The system's own gestures with three fingers give way to an action chosen for them.
    var usesThreeFingers = false
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration {
        usesThreeFingers ? .none : super.editingInteractionConfiguration
    }
}
/// Lets the whiteboard scroll the card under it, which fingers do not reach while they draw.
@MainActor final class CardScrollLink {
    weak var scrollView: UIScrollView?
    func scroll(by distance: CGFloat) {
        guard let scrollView else { return }
        let top = -scrollView.adjustedContentInset.top
        let bottom = max(top, scrollView.contentSize.height + scrollView.adjustedContentInset.bottom - scrollView.bounds.height)
        scrollView.contentOffset.y = min(bottom, max(top, scrollView.contentOffset.y + distance))
    }
}
/// Reports from the second finger on until all are lifted. It never recognizes anything itself.
final class SeveralFingersRecognizer: UIGestureRecognizer {
    /// Whether there are several fingers, and whether Apple Pencil is down too.
    var changed: (Bool, Bool) -> Void = { _, _ in }
    private var fingers: Set<UITouch> = []
    private var several = false
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        fingers.formUnion(touches)
        guard fingers.count > 1, !several else { return }
        several = true
        changed(true, event.allTouches?.contains { $0.type == .pencil && $0.phase != .ended && $0.phase != .cancelled } ?? false)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }
    private func lift(_ touches: Set<UITouch>) {
        fingers.subtract(touches)
        if fingers.isEmpty { state = .failed }
    }
    override func reset() {
        super.reset()
        fingers = []
        if several { several = false; changed(false, false) }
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
    /// Taps with two to four fingers. Without it, the canvas leaves several fingers to PencilKit.
    var fingersTapped: ((Int) -> Void)?
    var usesThreeFingers = false
    var scrolled: (CGFloat) -> Void = { _ in }
    func makeCoordinator() -> Coordinator { Coordinator(drawing: $drawing) }
    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PassthroughCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        canvas.tool = eraser ? WhiteboardEraser.load().tool : Self.pen(penColor, width: penWidth)
        canvas.usesThreeFingers = usesThreeFingers
        context.coordinator.eraser = eraser
        context.coordinator.eraserChanged = eraserChanged
        context.coordinator.fingersTapped = fingersTapped
        context.coordinator.scrolled = scrolled
        if fingersTapped != nil { context.coordinator.addFingerGestures(to: canvas) }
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
        coordinator.fingersTapped = fingersTapped
        coordinator.scrolled = scrolled
        (canvas as? PassthroughCanvasView)?.usesThreeFingers = usesThreeFingers
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        canvas.accessibilityValue = AppText.localized("\(drawing.strokes.count)本の描線")
        let nextColorRGBA = penColor?.whiteboardRGBA
        let penStyleChanged = coordinator.penColorRGBA != nextColorRGBA || abs(coordinator.penWidth - penWidth) > 0.05
        coordinator.penColorRGBA = nextColorRGBA
        coordinator.penWidth = penWidth
        if coordinator.eraser != eraser {
            coordinator.eraser = eraser
            canvas.tool = eraser ? WhiteboardEraser.load().tool : Self.pen(penColor, width: penWidth)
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
    final class Coordinator: NSObject, PKCanvasViewDelegate, PKToolPickerObserver, UIGestureRecognizerDelegate {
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
        var fingersTapped: ((Int) -> Void)?
        var scrolled: (CGFloat) -> Void = { _ in }
        /// One drag of the eraser changes the drawing several times, but undoing takes it back at once.
        private var erasedSinceTouch = false
        private var drawingTouches: [NSNumber]?
        weak var canvas: PKCanvasView?
        init(drawing: Binding<PKDrawing>) { self.drawing = drawing }
        func addFingerGestures(to canvas: PKCanvasView) {
            func add(_ recognizer: UIGestureRecognizer) {
                recognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
                recognizer.cancelsTouchesInView = false
                recognizer.delegate = self
                canvas.addGestureRecognizer(recognizer)
            }
            for fingers in 2...4 {
                let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
                tap.numberOfTouchesRequired = fingers
                add(tap)
            }
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.minimumNumberOfTouches = 2
            add(pan)
            let several = SeveralFingersRecognizer(target: nil, action: nil)
            several.changed = { [weak self] in self?.severalFingersChanged($0, pencil: $1) }
            add(several)
        }
        /// As upstream, a second finger drops the line the first one began. Apple Pencil keeps drawing beside a resting hand.
        private func severalFingersChanged(_ several: Bool, pencil: Bool) {
            guard let recognizer = canvas?.drawingGestureRecognizer else { return }
            if several {
                drawingTouches = recognizer.allowedTouchTypes
                recognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
                if !pencil {
                    recognizer.isEnabled = false
                    recognizer.isEnabled = true
                }
            } else if let touches = drawingTouches {
                drawingTouches = nil
                recognizer.allowedTouchTypes = touches
            }
        }
        @objc private func tapped(_ recognizer: UITapGestureRecognizer) { fingersTapped?(recognizer.numberOfTouchesRequired) }
        @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
            guard recognizer.state == .changed, recognizer.numberOfTouches > 1, let view = recognizer.view else { return }
            let distance = recognizer.translation(in: view).y
            recognizer.setTranslation(.zero, in: view)
            if distance != 0 { scrolled(-distance) }
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { erasedSinceTouch = false }
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            // A programmatic update can be reported later, when nothing differs any more.
            let previous = drawing.wrappedValue
            guard previous.dataRepresentation() != canvasView.drawing.dataRepresentation() else { return }
            if !suppressUserCallback {
                if !(eraser && erasedSinceTouch) { userDrawingChanged(previous) }
                erasedSinceTouch = eraser
            }
            drawing.wrappedValue = canvasView.drawing
        }
        func toolPickerSelectedToolDidChange(_ toolPicker: PKToolPicker) {
            if let ink = toolPicker.selectedTool as? PKInkingTool {
                penColorRGBA = ink.color.whiteboardRGBA
                penWidth = ink.width
                penColorChanged(ink.color)
                penWidthChanged(ink.width)
                if eraser { eraser = false; eraserChanged(false) }
            } else if let tool = toolPicker.selectedTool as? PKEraserTool {
                var remembered = WhiteboardEraser.load()
                remembered.remember(WhiteboardEraser.kind(of: tool.eraserType), width: Double(tool.width))
                if remembered != WhiteboardEraser.load() { UserDefaults.standard.set(remembered.encoded(), forKey: WhiteboardEraser.key) }
                if !eraser { eraser = true; eraserChanged(true) }
            }
        }
    }
}

extension WhiteboardEraser {
    var tool: PKEraserTool {
        let type: PKEraserTool.EraserType = switch kind { case .strokes: .vector; case .ink: .bitmap; case .fixedInk: .fixedWidthBitmap }
        return width.map { PKEraserTool(type, width: CGFloat($0)) } ?? PKEraserTool(type)
    }
    static func kind(of type: PKEraserTool.EraserType) -> Kind {
        switch type { case .bitmap: .ink; case .fixedWidthBitmap: .fixedInk; default: .strokes }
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
