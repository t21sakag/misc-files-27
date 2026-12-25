import Foundation

struct Deck: Identifiable {
    let id: String
    let name: String
    let fullName: String
    let newCount: Int
    let learnCount: Int
    let reviewCount: Int
    let level: Int
    var filtered = false
    var collapsed = false
    var hasChildren = false
    var isSelected = false

    init(id: String, name: String, fullName: String? = nil, newCount: Int, learnCount: Int, reviewCount: Int,
         level: Int, filtered: Bool = false, collapsed: Bool = false, hasChildren: Bool = false, isSelected: Bool = false) {
        self.id = id
        self.name = name
        self.fullName = fullName ?? name
        self.newCount = newCount
        self.learnCount = learnCount
        self.reviewCount = reviewCount
        self.level = level
        self.filtered = filtered
        self.collapsed = collapsed
        self.hasChildren = hasChildren
        self.isSelected = isSelected
    }
}
extension Deck {
    // Retain the complete tree for deck pickers and searches. Only the home
    // list hides descendants; counts already include children and limits.
    static func flatten(_ nodes: [[String: Any]], level: Int = 0, prefix: String = "") -> [Deck] {
        nodes.flatMap { node in
            let children = node["children"] as? [[String: Any]] ?? []
            let name = node["name"] as? String ?? ""
            let fullName = prefix.isEmpty ? name : prefix + "::" + name
            let deck = Deck(id: node["deckId"] as? String ?? "0", name: name, fullName: fullName,
                newCount: node["newCount"] as? Int ?? 0, learnCount: node["learnCount"] as? Int ?? 0,
                reviewCount: node["reviewCount"] as? Int ?? 0, level: level,
                filtered: node["filtered"] as? Bool ?? false,
                collapsed: node["collapsed"] as? Bool ?? false, hasChildren: !children.isEmpty)
            return [deck] + flatten(children, level: level + 1, prefix: fullName)
        }
    }

    /// As upstream's filterAndFlattenDisplay: a match brings its ancestors and the
    /// children it currently shows. Collapsed decks above a match are ignored.
    private static func matching(_ decks: [Deck], terms: [String]) -> [Deck] {
        var shown = Set<Int>(), ancestors: [Int] = [], index = 0
        while index < decks.count {
            while let last = ancestors.last, decks[last].level >= decks[index].level { ancestors.removeLast() }
            guard DeckNameFilter.accepts(decks[index].fullName, terms: terms) else {
                ancestors.append(index); index += 1
                continue
            }
            let end = decks[(index + 1)...].firstIndex { $0.level <= decks[index].level } ?? decks.count
            let subtree = Array(decks[index..<end])
            let ids = Set(visible(subtree).map(\.id))
            shown.formUnion(ancestors)
            shown.formUnion((index..<end).filter { ids.contains(decks[$0].id) })
            index = end
        }
        return shown.sorted().map { decks[$0] }
    }

    static func visible(_ decks: [Deck], search: String = "") -> [Deck] {
        let terms = DeckNameFilter.terms(search)
        if !terms.isEmpty { return matching(decks, terms: terms) }
        var hiddenBelow: Int?
        return decks.filter { deck in
            if let level = hiddenBelow {
                if deck.level > level { return false }
                hiddenBelow = nil
            }
            if deck.collapsed && deck.hasChildren { hiddenBelow = deck.level }
            return true
        }
    }
}

// Filter behavior adapted from AnkiDroid DeckFilters.kt.
// Copyright (c) 2026 Arthur Milchior. SPDX-License-Identifier: GPL-3.0-or-later.
enum DeckNameFilter {
    static func terms(_ query: String) -> [String] {
        query.lowercased().components(separatedBy: CharacterSet(charactersIn: " \t\n\r\u{000B}\u{000C}"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    static func accepts(_ fullName: String, terms: [String], locale: Locale = .current) -> Bool {
        terms.allSatisfy { matchesName(fullName, filter: $0, locale: locale) }
            && terms.contains { matchesLeaf(fullName, filter: $0, locale: locale) }
    }

    private static func contains(_ name: String, _ filter: String) -> Bool {
        (name as NSString).range(of: filter, options: .literal).location != NSNotFound
    }
    private static func matchesName(_ name: String, filter: String, locale: Locale) -> Bool {
        let trimmed = filter.hasSuffix(":") && !filter.hasSuffix("::") ? String(filter.dropLast()) : filter
        return [name.lowercased(with: locale), name.lowercased()].contains {
            contains($0, filter) || ($0 as NSString).range(of: trimmed, options: [.literal, .anchored, .backwards]).location != NSNotFound
        }
    }
    private static func matchesLeaf(_ name: String, filter: String, locale: Locale) -> Bool {
        let part = (filter as NSString).range(of: "::", options: .backwards)
        guard part.location != NSNotFound else {
            return matchesName(name.components(separatedBy: "::").last ?? name, filter: filter, locale: locale)
        }
        let target = (name as NSString).range(of: "::", options: .backwards)
        guard target.location != NSNotFound else { return false }
        let trimmed = filter.hasSuffix(":") && !filter.hasSuffix("::") ? String(filter.dropLast()) : filter
        let range = NSRange(location: target.location - part.location, length: (trimmed as NSString).length)
        guard range.location >= 0, NSMaxRange(range) <= (name as NSString).length else { return false }
        let candidate = (name as NSString).substring(with: range)
        return (candidate as NSString).compare(trimmed, options: [.caseInsensitive, .literal]) == .orderedSame
    }
}
