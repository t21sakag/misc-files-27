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
        precondition(defaults.takesNavigationSwipe)
        var free = defaults; free.right = .none
        precondition(!free.takesNavigationSwipe)
        free.separatesAnswer = true; precondition(!free.takesNavigationSwipe)
        free.answer?["up"] = .hint; precondition(free.takesNavigationSwipe)
        // The answer follows the question until it gets its own actions.
        precondition(restored.action(x: -140, y: 0, revealed: true) == .hint && !restored.separatesAnswer)
        configured.separatesAnswer = true
        configured.answer?["left"] = .good
        let separated = ReviewGestureConfiguration.load(try JSONEncoder().encode(configured))
        precondition(separated.separatesAnswer && separated.action(x: -140, y: 0, revealed: true) == .good && separated.action(x: -140, y: 0) == .hint)
        precondition(separated.action(x: 0, y: 140, revealed: true) == .edit)
        let swipesBefore = ReviewGestureConfiguration.load(Data(#"{"left":"hint","right":"easy","up":"none","down":"none","distance":60}"#.utf8))
        precondition(swipesBefore.action(x: 200, y: 0, revealed: true) == .easy)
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
        let arrow = CustomReviewKey(character: "", named: .upArrow, shift: true, action: ReviewGestureAction.undo)
        let function = CustomReviewKey(character: "", named: .f12, action: ReviewGestureAction.replay)
        precondition(arrow.isValid && arrow.title == "Shift＋↑" && !arrow.worksWhileTyping && function.title == "F12" && function.worksWhileTyping)
        precondition(NamedReviewKey.allCases.compactMap(\.functionNumber) == Array(1...12))
        keyboard.custom = [arrow, function]
        let restoredKeys = ReviewKeyboardConfiguration.load(try JSONEncoder().encode(keyboard))
        precondition(restoredKeys.custom == [arrow, function])
        let earlierKey = #"{"actions":{},"custom":[{"id":"11111111-1111-4111-8111-111111111111","character":"k","control":false,"option":true,"shift":false,"command":false,"action":"deleteNote"}]}"#
        precondition(ReviewKeyboardConfiguration.load(Data(earlierKey.utf8)).custom?.first?.title == "Option＋K", "Keys saved by earlier builds still decode")
        precondition(ReviewKeyboardConfiguration.load(Data(#"{"actions":{"r":"user9"}}"#.utf8)).action(for: .r) == .user9, "Earlier saved keys still decode")
        precondition(Set(ReviewKey.allCases.map(\.rawValue)).count == ReviewKey.allCases.count)
        var gamepad = ReviewGamepadConfiguration.load(Data("invalid".utf8))
        precondition(!gamepad.enabled)
        precondition(gamepad.action(for: .a) == .easy && gamepad.action(for: .b) == .flipOrGood)
        precondition(gamepad.action(for: .x) == .hard && gamepad.action(for: .y) == .again)
        let earlier = ReviewGamepadConfiguration.load(Data(#"{"enabled":true,"actions":{"y":"undo"}}"#.utf8))
        precondition(earlier.enabled && earlier.action(for: .a) == .flipOrGood && earlier.action(for: .b) == .flipOrAgain && earlier.action(for: .y) == .undo,
                     "Settings saved before the layout change keep their buttons")
        precondition(gamepad.previewAction(for: .left) == .previousCard && gamepad.previewAction(for: .right) == .nextCard && gamepad.previewAction(for: .a) == .none)
        precondition(earlier.previewAction(for: .left) == .previousCard, "Settings saved before preview buttons still decode")
        gamepad.preview = [ReviewGamepadButton.a.rawValue: .toggleSide]
        let restoredPad = ReviewGamepadConfiguration.load(try JSONEncoder().encode(gamepad))
        precondition(restoredPad.previewAction(for: .a) == .toggleSide)
        gamepad.enabled = true
        gamepad.actions[ReviewGamepadButton.a.rawValue] = ReviewGestureAction.none
        gamepad.actions[ReviewGamepadButton.leftTrigger.rawValue] = .user9
        let restoredGamepad = ReviewGamepadConfiguration.load(try JSONEncoder().encode(gamepad))
        precondition(restoredGamepad.enabled)
        precondition(restoredGamepad.action(for: .a) == .none)
        precondition(restoredGamepad.action(for: .leftTrigger) == .user9)
        precondition(restoredGamepad.action(for: .rightShoulder) == .replay)
        precondition(restoredGamepad.action(for: .a, revealed: true) == .none && restoredGamepad.action(for: .leftTrigger, revealed: true) == .user9, "Without its own action the answer side follows the question")
        gamepad.answer = [ReviewGamepadButton.a.rawValue: .good, ReviewGamepadButton.leftStickUp.rawValue: .easy]
        let sidedPad = ReviewGamepadConfiguration.load(try JSONEncoder().encode(gamepad))
        precondition(sidedPad.action(for: .a, revealed: false) == .none && sidedPad.action(for: .a, revealed: true) == .good)
        precondition(sidedPad.action(for: .leftStickUp, revealed: false) == .none && sidedPad.action(for: .leftStickUp, revealed: true) == .easy)
        precondition(Set(ReviewGamepadButton.allCases.map(\.title)).count == ReviewGamepadButton.allCases.count)
        var stick = StickPress()
        precondition([0.2, 0.7, 1, 0.5, 0.9, 0.2, 0.65].map { stick.pushed($0) } == [false, true, false, false, false, false, true])
        // An added key may cover one side only; the fixed key keeps the other.
        typealias Keys = SidedAction<String, ReviewGestureAction>
        let sides = Keys.collect([("added", "1", .question, .hint, true), ("fixed", "1", .both, .again, false), ("space", " ", .both, .flipOrGood, false), ("late", " ", .answer, .easy, true)])
        precondition(sides.map(\.shortcut) == ["1", " "] && sides[0].action(revealed: false) == .hint && sides[0].action(revealed: true) == .again)
        precondition(sides[1].action(revealed: false) == .flipOrGood && sides[1].action(revealed: true) == .flipOrGood)
        let half = Keys.collect([("added", "k", .answer, .mark, true)])
        precondition(half[0].action(revealed: false) == nil && half[0].action(revealed: true) == .mark)
        var sidedKey = function; sidedKey.side = .answer
        keyboard.custom = [sidedKey]
        let restoredSide = ReviewKeyboardConfiguration.load(try JSONEncoder().encode(keyboard)).custom?.first?.side
        precondition(restoredSide == .answer)
        var gestures = ReviewTouchConfiguration()
        gestures.question[ReviewCardGesture.doubleTap.rawValue] = .undo
        precondition(!gestures.uses(.doubleTap, drawing: false) && gestures.action(for: .doubleTap, revealed: false, drawing: false) == .none, "Off until touch actions are switched on")
        gestures.enabled = true
        let restoredGestures = ReviewTouchConfiguration.load(try JSONEncoder().encode(gestures))
        precondition(restoredGestures.uses(.doubleTap, drawing: false) && !restoredGestures.uses(.shake, drawing: true))
        precondition(restoredGestures.action(for: .doubleTap, revealed: false, drawing: true) == .undo && restoredGestures.action(for: .doubleTap, revealed: true, drawing: false) == .none)
        gestures.question[ReviewCardGesture.twoFingerTap.rawValue] = .showAnswer
        gestures.whiteboard = [ReviewCardGesture.twoFingerTap.rawValue: .undoWhiteboard, ReviewCardGesture.shake.rawValue: .clearWhiteboard]
        let drawingGestures = ReviewTouchConfiguration.load(try JSONEncoder().encode(gestures))
        precondition(drawingGestures.action(for: .twoFingerTap, revealed: false, drawing: true) == .undoWhiteboard
                     && drawingGestures.action(for: .twoFingerTap, revealed: false, drawing: false) == .showAnswer, "The whiteboard's own action comes first while it is shown")
        precondition(drawingGestures.uses(.shake, drawing: true) && !drawingGestures.uses(.shake, drawing: false))
        gestures.whiteboard[ReviewCardGesture.twoFingerTap.rawValue] = ReviewGestureAction.none
        precondition(gestures.action(for: .twoFingerTap, revealed: false, drawing: true) == .showAnswer, "Without one, the card's action is used")
        var shaking = ShakeRecognizer()
        func feed(_ strength: Double, from start: Double, seconds: Double) -> Int {
            stride(from: start, to: start + seconds, by: 1.0 / 16).filter { shaking.shaken(metersPerSecondSquared: strength, at: $0) }.count
        }
        precondition(feed(9.8, from: 0, seconds: 5) == 0, "Lying still")
        precondition(feed(25, from: 5, seconds: 0.2) == 0, "One knock")
        precondition(feed(9.8, from: 5.2, seconds: 2) == 0)
        precondition(feed(25, from: 8, seconds: 0.7) == 1, "One shake counts once")
        precondition(feed(9.8, from: 8.7, seconds: 2) == 0 && feed(25, from: 11, seconds: 0.5) == 1)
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
        touch.question["4"] = .replay
        // Four areas divided by the diagonals, as in upstream's simple mode.
        var diagonal = ReviewTouchConfiguration()
        diagonal.enabled = true; diagonal.diagonal = true
        diagonal.question = ["1": .hint, "3": .undo, "5": .mark, "7": .showAnswer]
        assert([(0.5, 0.1), (0.1, 0.5), (0.9, 0.5), (0.5, 0.9), (0.45, 0.4), (0.3, 0.05)].map { diagonal.action(x: $0.0, y: $0.1, revealed: false) } == [.hint, .undo, .mark, .showAnswer, .hint, .hint])
        assert(diagonal.action(x: 0.5, y: 0.1, revealed: true) == .none)
        let kept = try! JSONDecoder().decode(ReviewTouchConfiguration.self, from: JSONEncoder().encode(diagonal))
        assert(kept.diagonal && kept.enabled && kept.question["7"] == .showAnswer)
        let older = ReviewTouchConfiguration.load(Data(#"{"enabled":true,"question":{},"answer":{}}"#.utf8))
        assert(older.enabled && !older.diagonal)
        touch.applyFourZones(top: .hint, bottom: .showAnswer, left: .undo, right: .mark, revealed: false)
        precondition(touch.question["0"] == .hint && touch.question["1"] == .hint && touch.question["2"] == .hint)
        precondition(touch.question["6"] == .showAnswer && touch.question["7"] == .showAnswer && touch.question["8"] == .showAnswer)
        precondition(touch.question["3"] == .undo && touch.question["5"] == .mark)
        precondition(touch.question["4"] == .replay, "Center zone must remain untouched by 4-zone apply")
        precondition(touch.answer["0"] == nil && touch.answer["8"] == .good, "Question 4-zone apply must not touch answer side")
        let restoredFourZone = ReviewTouchConfiguration.load(try JSONEncoder().encode(touch))
        precondition(restoredFourZone.action(x: 0.5, y: 0.5, revealed: false) == .replay)
        precondition(restoredFourZone.action(x: 0.5, y: 0.1, revealed: false) == .hint)
        precondition(restoredFourZone.action(x: 0.1, y: 0.5, revealed: false) == .undo)
        precondition(restoredFourZone.action(x: 0.9, y: 0.5, revealed: false) == .mark)
        precondition(restoredFourZone.action(x: 0.5, y: 0.9, revealed: false) == .showAnswer)
        var toolbar = ReviewToolbarConfiguration()
        toolbar.enabled = true
        toolbar.items = [ReviewToolbarItem(action: .user9), ReviewToolbarItem(action: .recordVoice)]
        toolbar.replayPlacement = .menu
        toolbar.whiteboardPlacement = .disabled
        toolbar.undoPlacement = .always
        let restoredToolbar = ReviewToolbarConfiguration.load(try JSONEncoder().encode(toolbar))
        precondition(restoredToolbar.enabled)
        precondition(restoredToolbar.items.map(\.action) == [.user9, .recordVoice])
        precondition(restoredToolbar.items.map(\.id) == toolbar.items.map(\.id))
        precondition(restoredToolbar.replayPlacement == .menu)
        precondition(restoredToolbar.whiteboardPlacement == .disabled)
        precondition(restoredToolbar.undoPlacement == .always)
        let legacyToolbar = ReviewToolbarConfiguration.load(Data(#"{"enabled":true,"items":[]}"#.utf8))
        precondition(legacyToolbar.enabled && legacyToolbar.replayPlacement == .always && legacyToolbar.whiteboardPlacement == .always && legacyToolbar.undoPlacement == .always,
                     "Legacy toolbar JSON without placement fields must default to .always")
        // Every study action can move between the top bar and the menu, and keeps its order.
        let shown: [ReviewHeaderItem] = [.replay, .whiteboard, .undo, .clearWhiteboard]
        precondition(legacyToolbar.headerItems(roomy: true) == shown)
        precondition(legacyToolbar.menuItems(roomy: true) == ReviewHeaderItem.allCases.filter {
            !shown.contains($0) && !ReviewHeaderItem.drawingTools.contains($0) && ![.browse, .statistics].contains($0)
        })
        precondition(legacyToolbar.menuTools(roomy: true) == ReviewHeaderItem.drawingTools.subtracting([.clearWhiteboard]))
        var header = ReviewToolbarConfiguration()
        header.setPlacement(.ifRoom, for: .edit); header.setPlacement(.disabled, for: .delete); header.setPlacement(.always, for: .whiteboardTools)
        var moved = header.orderedItems
        moved.removeAll { $0 == .edit }; moved.insert(.edit, at: 0); header.setOrder(moved)
        let restoredHeader = ReviewToolbarConfiguration.load(try JSONEncoder().encode(header))
        precondition(restoredHeader.headerItems(roomy: true) == [.edit] + shown)
        precondition(restoredHeader.headerItems(roomy: false) == shown && restoredHeader.menuItems(roomy: false).first == .edit)
        precondition(!restoredHeader.menuItems(roomy: false).contains(.delete) && !restoredHeader.headerItems(roomy: true).contains(.delete))
        precondition(restoredHeader.menuItems(roomy: true).contains(.whiteboardTools), "The drawing tools only fit in the menu")
        precondition(restoredHeader.orderedItems.count == ReviewHeaderItem.allCases.count)
        let partial = ReviewToolbarConfiguration.load(Data(#"{"order":["flag","unknown","undo","flag"],"placements":{"mark":"elsewhere","edit":"always"}}"#.utf8))
        precondition(Set(partial.orderedItems).count == ReviewHeaderItem.allCases.count && partial.placement(.mark) == .menu && partial.placement(.edit) == .always)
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
