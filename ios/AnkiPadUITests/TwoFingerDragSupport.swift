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
    func dragTwoFingers(in app: XCUIApplication, from start: CGPoint, by distance: CGVector, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        #if canImport(ObjectiveC)
        func allocate(_ name: String) -> AnyObject? {
            (NSClassFromString(name) as AnyObject?)?.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue()
        }
        guard let record = allocate("XCSynthesizedEventRecord"),
              let sender = XCUIDevice.shared.perform(NSSelectorFromString("eventSynthesizer"))?.takeUnretainedValue() else {
            XCTFail("This XCTest cannot make a drag with two fingers", file: file, line: line); return false
        }
        let event = unsafeBitCast(record, to: TestPointerEvent.self).named("Two-finger drag", orientation: UIInterfaceOrientation.portrait.rawValue)
        for side in [-40.0, 40.0] {
            guard let allocated = allocate("XCPointerEventPath") else { XCTFail("No pointer path", file: file, line: line); return false }
            let point = CGPoint(x: start.x + side, y: start.y)
            let path = unsafeBitCast(allocated, to: TestPointerPath.self).began(at: point, offset: 0)
            let finger = unsafeBitCast(path, to: TestPointerPath.self)
            for step in 1...10 {
                let part = Double(step) / 10
                finger.move(to: CGPoint(x: point.x + distance.dx * part, y: point.y + distance.dy * part), offset: 0.1 + part * 0.6)
            }
            finger.lift(offset: 0.9)
            unsafeBitCast(event, to: TestPointerEvent.self).add(path)
        }
        let sent = expectation(description: "Two-finger drag was sent")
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
