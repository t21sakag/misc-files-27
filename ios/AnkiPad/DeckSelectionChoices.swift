import Foundation

enum DeckSelectionChoices {
    static func visible(_ decks: [Deck], query: String, collapsed: Set<String>, allowsFiltered: Bool = false,
                        locale: Locale = .current) -> [Deck] {
        let eligible = decks.filter { allowsFiltered || !$0.filtered }
        let filters = DeckNameFilter.terms(query)
        if !filters.isEmpty { return eligible.filter { DeckNameFilter.accepts($0.fullName, terms: filters, locale: locale) } }
        let hiddenParents = eligible.filter { collapsed.contains($0.id) }.map { $0.fullName + "::" }
        return eligible.filter { deck in !hiddenParents.contains { deck.fullName.hasPrefix($0) } }
    }
}
