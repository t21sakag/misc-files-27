import Foundation

// Shape of the app sources that the UI test target also compiles.
@MainActor final class CardAudio {
    var isPlaying = false, isPreparing = false
    func play(_ tags: [[String: Any]], media: URL, completion: (() -> Void)? = nil) {}
    func stop() {}
}
