import SwiftUI
import CoreMotion

/// Listens to the accelerometer only while shaking the iPad does something.
struct ReviewShakeInput: UIViewRepresentable {
    let enabled: Bool
    let shaken: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView { UIView(frame: .zero) }
    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.shaken = shaken
        context.coordinator.listen(enabled)
    }
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) { coordinator.listen(false) }
    @MainActor final class Coordinator {
        var shaken: () -> Void = {}
        private let motion = CMMotionManager()
        private var recognizer = ShakeRecognizer()
        func listen(_ enabled: Bool) {
            guard motion.isAccelerometerAvailable, motion.isAccelerometerActive != enabled else { return }
            guard enabled else { motion.stopAccelerometerUpdates(); return }
            recognizer = ShakeRecognizer()
            motion.accelerometerUpdateInterval = 1 / 16
            motion.startAccelerometerUpdates(to: .main) { [weak self] sample, _ in
                guard let sample else { return }
                let value = sample.acceleration, time = sample.timestamp
                let strength = (value.x * value.x + value.y * value.y + value.z * value.z).squareRoot() * 9.80665
                MainActor.assumeIsolated {
                    if self?.recognizer.shaken(metersPerSecondSquared: strength, at: time) == true { self?.shaken() }
                }
            }
        }
    }
}
