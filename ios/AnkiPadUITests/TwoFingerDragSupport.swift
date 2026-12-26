import XCTest

#if canImport(ObjectiveC)
/// XCTest has no public drag with several fingers. These are the parts of it which make one, for the tests only.
@objc private protocol TestPointerPath {
    @objc(initForTouchAtPoint:offset:) func began(at point: CGPoint, offset: Double) -> AnyObject
    @objc(moveToPoint:atOffset:) func move(to point: CGPoint, offset: Double)
    @objc(liftUpAtOffset:) func lift(offset: Double)
}
@objc private protocol TestPointerEvent {
    @objc(initWithName:interfaceOrientation:) func named(_ name: String, orientation: Int) -> AnyObject
    @objc(addPointerEventPath:) func add(_ path: AnyObject)
}
@objc private protocol TestPointerSender {
    @objc(synthesizeEvent:completion:) func send(_ event: AnyObject, completion: @escaping (Bool, NSError?) -> Void)
}
#endif

extension StudyFlowTestSupport {
    /// Drags two fingers side by side and slowly enough that the content does not run on.
    @discardableResult
    func dragTwoFingers(from start: CGPoint, by distance: CGVector, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        touch("Two-finger drag", [-40.0, 40.0].map { CGPoint(x: start.x + $0, y: start.y) }, distance: distance, file: file, line: line)
    }
    /// Taps with several fingers at a point. An element's own tap looks for a spot which nothing covers,
    /// and finds none on the whiteboard: views as large as the screen lie above it (51960701358).
    @discardableResult
    func tapFingers(_ count: Int, at point: CGPoint, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let places = (0..<count).map { CGPoint(x: point.x + (Double($0) - Double(count - 1) / 2) * 70, y: point.y) }
        return touch("Tap with \(count) fingers", places, distance: nil, file: file, line: line)
    }
    private func touch(_ name: String, _ places: [CGPoint], distance: CGVector?, file: StaticString, line: UInt) -> Bool {
        #if canImport(ObjectiveC)
        func allocate(_ name: String) -> AnyObject? {
            (NSClassFromString(name) as AnyObject?)?.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue()
        }
        guard let record = allocate("XCSynthesizedEventRecord"),
              let sender = XCUIDevice.shared.perform(NSSelectorFromString("eventSynthesizer"))?.takeUnretainedValue() else {
            XCTFail("This XCTest cannot touch with several fingers", file: file, line: line); return false
        }
        let event = unsafeBitCast(record, to: TestPointerEvent.self).named(name, orientation: UIInterfaceOrientation.portrait.rawValue)
        for point in places {
            guard let allocated = allocate("XCPointerEventPath") else { XCTFail("No pointer path", file: file, line: line); return false }
            let path = unsafeBitCast(allocated, to: TestPointerPath.self).began(at: point, offset: 0)
            let finger = unsafeBitCast(path, to: TestPointerPath.self)
            if let distance {
                for step in 1...10 {
                    let part = Double(step) / 10
                    finger.move(to: CGPoint(x: point.x + distance.dx * part, y: point.y + distance.dy * part), offset: 0.1 + part * 0.6)
                }
            }
            finger.lift(offset: distance == nil ? 0.08 : 0.9)
            unsafeBitCast(event, to: TestPointerEvent.self).add(path)
        }
        let sent = expectation(description: name + " was sent")
        var failure: String?
        unsafeBitCast(sender, to: TestPointerSender.self).send(event) { done, error in
            if !done { failure = error?.localizedDescription ?? "unknown" }
            sent.fulfill()
        }
        wait(for: [sent], timeout: 20)
        XCTAssertNil(failure, file: file, line: line)
        return failure == nil
        #else
        return false
        #endif
    }
}
