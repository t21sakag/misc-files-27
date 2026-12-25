import SwiftUI
import GameController

struct ReviewGamepadInput: UIViewRepresentable {
    let enabled: Bool
    let pressed: (ReviewGamepadButton) -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        context.coordinator.start()
        return UIView(frame: .zero)
    }
    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.enabled = enabled
        context.coordinator.pressed = pressed
    }
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) { coordinator.stop() }
    @MainActor final class Coordinator {
        var enabled = false
        var pressed: ((ReviewGamepadButton) -> Void)?
        func start() { ReviewGamepadHub.shared.add(self) }
        func stop() {
            enabled = false; pressed = nil
            ReviewGamepadHub.shared.remove(self)
        }
    }
}

/// A controller holds one handler per button, so all open screens share it.
/// The screen opened last receives the button while it accepts input.
@MainActor private final class ReviewGamepadHub {
    static let shared = ReviewGamepadHub()
    private var listeners: [ReviewGamepadInput.Coordinator] = []
    private var observers: [NSObjectProtocol] = []
    private var controllers: [ObjectIdentifier: GCController] = [:]
    func add(_ listener: ReviewGamepadInput.Coordinator) {
        listeners.append(listener)
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { if let controller = note.object as? GCController { self?.attach(controller) } }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { if let controller = note.object as? GCController { self?.detach(controller) } }
        })
        for controller in GCController.controllers() { attach(controller) }
    }
    func remove(_ listener: ReviewGamepadInput.Coordinator) {
        listeners.removeAll { $0 === listener }
        guard listeners.isEmpty else { return }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        for controller in Array(controllers.values) { detach(controller) }
    }
    private func inputs(_ controller: GCController) -> [(ReviewGamepadButton, GCControllerButtonInput)] {
        guard let pad = controller.extendedGamepad else { return [] }
        return [(.a, pad.buttonA), (.b, pad.buttonB), (.x, pad.buttonX), (.y, pad.buttonY),
            (.up, pad.dpad.up), (.down, pad.dpad.down), (.left, pad.dpad.left), (.right, pad.dpad.right),
            (.leftShoulder, pad.leftShoulder), (.rightShoulder, pad.rightShoulder), (.leftTrigger, pad.leftTrigger), (.rightTrigger, pad.rightTrigger)]
    }
    private func attach(_ controller: GCController) {
        guard controllers[ObjectIdentifier(controller)] == nil, controller.extendedGamepad != nil else { return }
        controllers[ObjectIdentifier(controller)] = controller
        controller.handlerQueue = .main
        for (button, input) in inputs(controller) {
            input.pressedChangedHandler = { [weak self] _, _, isPressed in
                guard isPressed else { return }
                MainActor.assumeIsolated { self?.listeners.last { $0.enabled }?.pressed?(button) }
            }
        }
    }
    private func detach(_ controller: GCController) {
        for (_, input) in inputs(controller) { input.pressedChangedHandler = nil }
        controllers.removeValue(forKey: ObjectIdentifier(controller))
    }
}
