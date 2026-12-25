import XCTest

final class ReviewDeleteNoteFlowTests: TypographyTestSupport {
    func testDeletingStudiedNoteAsksFirst() throws {
        let app = application()
        let front = "Delete only after asking"
        try addNote(front: front, in: app)
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        let reveal = app.buttons.matching(identifier: "reveal")
        _ = try XCTUnwrap(waitForTestControl(reveal, in: app, purpose: .observation))

        let prompt = app.alerts.matching(identifier: "ノートを削除しますか？")
        func askToDelete() throws {
            tapTestControl(app.buttons.matching(identifier: "reviewer-menu"), in: app)
            tapTestMenuAction(titles: ["ノートを削除"], in: app)
            _ = try XCTUnwrap(waitForTestControl(prompt, in: app, keyboard: .keep, purpose: .observation))
        }
        try askToDelete()
        requireTestCondition("The question names the note", in: app) {
            prompt.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", front)).count == 1
        }
        capture("Delete note confirmation", in: app)
        tapTestAlertAction(titles: ["キャンセル"], in: prompt, application: app)
        requireTestCondition("Cancelling keeps the card on screen", in: app) { prompt.count == 0 && reveal.count == 1 }

        try askToDelete()
        tapTestAlertAction(titles: ["削除"], in: prompt, application: app)
        requireTestCondition("Deleting the only note finishes the deck", in: app) {
            prompt.count == 0 && reveal.count == 0 && app.buttons.matching(identifier: "finished-deck-options").count == 1
        }
        capture("Deck after deleting its only note", in: app)
    }
}
