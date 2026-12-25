import Foundation

@main struct DeckTreeSmoke {
    static func expect(_ decks: [Deck], _ ids: [String], _ what: String) {
        guard decks.map(\.id) != ids else { return }
        print("FAIL: \(what): \(decks.map(\.id)) != \(ids)"); failures += 1
    }
    nonisolated(unsafe) static var failures = 0
    static func main() {
        let nodes: [[String: Any]] = [
            ["deckId": "1", "name": "Parent", "collapsed": true, "newCount": 7,
             "children": [["deckId": "2", "name": "Child", "collapsed": true,
                           "children": [["deckId": "3", "name": "Grandchild", "newCount": 3]]]]],
            ["deckId": "4", "name": "Sibling", "filtered": true]
        ]
        var decks = Deck.flatten(nodes)
        precondition(decks.map(\.id) == ["1", "2", "3", "4"])
        precondition(decks.map(\.name) == ["Parent", "Child", "Grandchild", "Sibling"])
        precondition(decks.map(\.fullName) == ["Parent", "Parent::Child", "Parent::Child::Grandchild", "Sibling"])
        precondition(decks.map(\.level) == [0, 1, 2, 0])
        precondition(decks[0].newCount == 7) // Counts already include descendants.
        precondition(Deck.visible(decks).map(\.id) == ["1", "4"])
        // Searching ignores collapsed decks, matches full names and keeps the way to a match visible.
        expect(Deck.visible(decks, search: "Grandchild"), ["1", "2", "3"], "ancestors of a match")
        expect(Deck.visible(decks, search: "parent::child"), ["1", "2"], "full name; a collapsed match hides its children")
        expect(Deck.visible(decks, search: "Parent"), ["1"], "collapsed match")
        expect(Deck.visible(decks, search: "sibling"), ["4"], "unrelated decks stay hidden")
        expect(Deck.visible(decks, search: "missing"), [], "no match")
        decks[0].collapsed = false
        precondition(Deck.visible(decks).map(\.id) == ["1", "2", "4"])
        decks[1].collapsed = false
        expect(Deck.visible(decks, search: "Parent"), ["1", "2", "3"], "children of an open match")
        precondition(Deck.visible(decks).map(\.id) == ["1", "2", "3", "4"])
        precondition(!decks[2].hasChildren && decks[3].filtered)
        guard failures == 0 else { exit(1) }
        print("PASS: nested collapse, sibling visibility, hidden-child search, aggregate counts, complete picker tree")
    }
}
