import Foundation

@main struct GestureConfigurationSmoke {
    static func main() throws {
        let defaults = ReviewGestureConfiguration.load(Data("invalid".utf8))
        precondition(defaults.action(x: -200, y: 0) == .flipOrGood)
        precondition(defaults.action(x: 200, y: 0) == .flipOrAgain)
        precondition(defaults.action(x: 0, y: -200) == .none)
        precondition(defaults.action(x: -5, y: 0) == .none)
        precondition(defaults.action(x: 200, y: 200) == .none)
        var configured = defaults
        configured.up = .user9
        configured.left = .hint
        configured.right = .flag7
        configured.down = .edit
        configured.distance = 100
        let restored = ReviewGestureConfiguration.load(try JSONEncoder().encode(configured))
        precondition(restored.action(x: 0, y: -140) == .user9)
        precondition(restored.action(x: -140, y: 0) == .hint)
        precondition(restored.action(x: 140, y: 0) == .flag7)
        precondition(restored.action(x: 0, y: 140) == .edit)
        precondition(restored.action(x: 80, y: 0) == .none)
        configured.distance = -100
        precondition(configured.minimumDistance == 20)
        configured.distance = 1_000
        precondition(configured.minimumDistance == 180)
        var keyboard = ReviewKeyboardConfiguration.load(Data("invalid".utf8))
        precondition(keyboard.action(for: .space) == .flipOrGood)
        precondition(keyboard.action(for: .four) == .easy)
        precondition(keyboard.action(for: .control7) == .flag7)
        precondition(keyboard.action(for: .v) == .replayVoice)
        precondition(keyboard.action(for: .shiftV) == .recordVoice)
        precondition(keyboard.action(for: .shiftS) == .saveVoice)
        keyboard.actions[ReviewKey.space.rawValue] = ReviewGestureAction.none
        keyboard.actions[ReviewKey.r.rawValue] = .user9
        let restoredKeyboard = ReviewKeyboardConfiguration.load(try JSONEncoder().encode(keyboard))
        precondition(restoredKeyboard.action(for: .space) == .none)
        precondition(restoredKeyboard.action(for: .r) == .user9)
        precondition(restoredKeyboard.action(for: .enter) == .flipOrGood)
        precondition(keyboard.action(for: .controlZ) == .undo && keyboard.action(for: .controlShiftZ) == .redo)
        precondition(keyboard.action(for: .minus) == .bury && keyboard.action(for: .equals) == .buryNote)
        precondition(keyboard.action(for: .at) == .suspend && keyboard.action(for: .exclamation) == .suspendNote)
        precondition(keyboard.action(for: .h) == .hint && keyboard.action(for: .g) == .allHints && keyboard.action(for: .shiftA) == .autoAdvance)
        precondition(ReviewKey.controlAltI.defaultAction == .previousCardInfo && ReviewKey.f5.defaultAction == .replay)
        keyboard.custom = [CustomReviewKey(character: "k", option: true, action: .deleteNote), CustomReviewKey(character: " ", action: .easy)]
        let customKeyboard = ReviewKeyboardConfiguration.load(try JSONEncoder().encode(keyboard))
        precondition(customKeyboard.custom == keyboard.custom && customKeyboard.custom?.map(\.isValid) == [true, false])
        precondition(customKeyboard.custom?.first?.title == "Option＋K")
        precondition(ReviewKeyboardConfiguration.load(Data(#"{"actions":{"r":"user9"}}"#.utf8)).action(for: .r) == .user9, "Earlier saved keys still decode")
        precondition(Set(ReviewKey.allCases.map(\.rawValue)).count == ReviewKey.allCases.count)
        var gamepad = ReviewGamepadConfiguration.load(Data("invalid".utf8))
        precondition(!gamepad.enabled)
        precondition(gamepad.action(for: .a) == .easy && gamepad.action(for: .b) == .flipOrGood)
        precondition(gamepad.action(for: .x) == .hard && gamepad.action(for: .y) == .again)
        let earlier = ReviewGamepadConfiguration.load(Data(#"{"enabled":true,"actions":{"y":"undo"}}"#.utf8))
        precondition(earlier.enabled && earlier.action(for: .a) == .flipOrGood && earlier.action(for: .b) == .flipOrAgain && earlier.action(for: .y) == .undo,
                     "Settings saved before the layout change keep their buttons")
        gamepad.enabled = true
        gamepad.actions[ReviewGamepadButton.a.rawValue] = ReviewGestureAction.none
        gamepad.actions[ReviewGamepadButton.leftTrigger.rawValue] = .user9
        let restoredGamepad = ReviewGamepadConfiguration.load(try JSONEncoder().encode(gamepad))
        precondition(restoredGamepad.enabled)
        precondition(restoredGamepad.action(for: .a) == .none)
        precondition(restoredGamepad.action(for: .leftTrigger) == .user9)
        precondition(restoredGamepad.action(for: .rightShoulder) == .replay)
        var touch = ReviewTouchConfiguration()
        touch.question["0"] = .showAnswer
        touch.answer["8"] = .good
        precondition(touch.action(x: 0, y: 0, revealed: false) == .none)
        touch.enabled = true
        let restoredTouch = ReviewTouchConfiguration.load(try JSONEncoder().encode(touch))
        precondition(restoredTouch.action(x: 0, y: 0, revealed: false) == .showAnswer)
        precondition(restoredTouch.action(x: 1, y: 1, revealed: true) == .good)
        precondition(restoredTouch.action(x: 0, y: 0, revealed: true) == .none)
        precondition(restoredTouch.action(x: .nan, y: 0, revealed: false) == .none)
        precondition(restoredTouch.action(x: -0.1, y: 0, revealed: false) == .none)
        var toolbar = ReviewToolbarConfiguration()
        toolbar.enabled = true
        toolbar.items = [ReviewToolbarItem(action: .user9), ReviewToolbarItem(action: .recordVoice)]
        let restoredToolbar = ReviewToolbarConfiguration.load(try JSONEncoder().encode(toolbar))
        precondition(restoredToolbar.enabled)
        precondition(restoredToolbar.items.map(\.action) == [.user9, .recordVoice])
        precondition(restoredToolbar.items.map(\.id) == toolbar.items.map(\.id))
        toolbar.items.append(toolbar.items[0])
        let invalidToolbarData = try JSONEncoder().encode(toolbar)
        precondition(!ReviewToolbarConfiguration.load(invalidToolbarData).enabled)
        let newActions: [ReviewGestureAction] = [
            .setDue, .resetProgress, .cardInfo, .previousCardInfo, .deckOptions, .deleteNote, .buryNote, .suspendNote,
            .whiteboardVisibility, .whiteboardStylusOnly, .undoWhiteboard, .redoWhiteboard, .saveWhiteboard,
            .pageUp, .pageDown, .exitStudy
        ]
        for action in newActions {
            precondition(!action.title.isEmpty && action.title != action.rawValue)
            var singleToolbar = ReviewToolbarConfiguration()
            singleToolbar.enabled = true
            singleToolbar.items = [ReviewToolbarItem(action: action)]
            let decoded = ReviewToolbarConfiguration.load(try JSONEncoder().encode(singleToolbar))
            precondition(decoded.items.first?.action == action)
        }
        var previewKeyboard = PreviewKeyboardConfiguration.load(Data("invalid".utf8))
        precondition(previewKeyboard.action(for: .leftArrow) == .previousCard)
        precondition(previewKeyboard.action(for: .rightArrow) == .nextCard)
        precondition(previewKeyboard.action(for: .b) == .backSideOnly)
        precondition(previewKeyboard.action(for: .e) == .edit)
        precondition(previewKeyboard.action(for: .r) == .replay)
        precondition(previewKeyboard.action(for: .star) == .mark)
        precondition(previewKeyboard.action(for: .control0) == .flag0)
        precondition(previewKeyboard.action(for: .control7) == .flag7)
        previewKeyboard.actions[PreviewKey.leftArrow.rawValue] = .nextCard
        previewKeyboard.actions[PreviewKey.rightArrow.rawValue] = .previousCard
        previewKeyboard.actions[PreviewKey.b.rawValue] = PreviewAction.none
        let restoredPreviewKeyboard = PreviewKeyboardConfiguration.load(try JSONEncoder().encode(previewKeyboard))
        precondition(restoredPreviewKeyboard == previewKeyboard)
        precondition(restoredPreviewKeyboard.action(for: .leftArrow) == .nextCard)
        precondition(restoredPreviewKeyboard.action(for: .rightArrow) == .previousCard)
        precondition(restoredPreviewKeyboard.action(for: .b) == .none)
        print("PASS: preview keyboard configuration defaults, overrides, and serialization")
        print("PASS: toolbar order/identity persistence and duplicate identity fallback")
        print("PASS: touch zone side separation, boundaries, invalid coordinates and persistence")
        print("PASS: gamepad assignments, opt-in and explicit disabled binding serialization")
        print("PASS: keyboard assignment serialization, explicit disabled binding and defaults")
        print("PASS: actual gesture configuration serialization + assignments + direction/threshold + malformed settings fallback")
    }
}
