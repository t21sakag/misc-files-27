import AppIntents
import Foundation

// The system resolves these labels, so they have their own string table.

extension StudyModel {
    /// Screens and shortcuts use one collection connection; a second would be refused.
    static let shared = StudyModel()

    func performShortcut<Value>(_ operation: (Engine, String) async throws -> Value) async throws -> Value {
        guard ExternalAPIPreferences.isEnabled() else { throw ShortcutFailure(message: AppText.localized("外部連携は設定で無効になっています。")) }
        bootstrap()
        guard profilesReady else { throw ShortcutFailure(message: error ?? AppText.localized("コレクションを開けませんでした。")) }
        let deadline = ContinuousClock.now + .seconds(15)
        while busy || isSyncing {
            guard ContinuousClock.now < deadline else { throw ShortcutFailure(message: AppText.localized("ほかの処理が終わってから、もう一度実行してください。")) }
            try await Task.sleep(for: .milliseconds(100))
        }
        busy = true
        defer { busy = false }
        do { return try await operation(engine, currentProfileID) }
        catch { throw ShortcutFailure(message: error.localizedDescription) }
    }
    /// The number inside `reference`, refused when it belongs to another profile.
    static func shortcutNumber(_ reference: String?, profileID: String) throws -> String? {
        guard let reference else { return nil }
        guard let value = WidgetDeckReference(identifier: reference), value.profileID == profileID else {
            throw ShortcutFailure(message: AppText.localized("別のプロファイルの項目です。アプリでプロファイルを切り替えるか、選び直してください。"))
        }
        return value.deckID
    }
}

struct ShortcutFailure: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

struct CollectionDeckEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Deck", table: "ShortcutActions"))
    static var defaultQuery = CollectionDeckQuery()
    let id: String
    @Property(title: LocalizedStringResource("Name", table: "ShortcutActions")) var name: String
    @Property(title: LocalizedStringResource("New cards", table: "ShortcutActions")) var newCount: Int
    @Property(title: LocalizedStringResource("Learning cards", table: "ShortcutActions")) var learnCount: Int
    @Property(title: LocalizedStringResource("Cards to review", table: "ShortcutActions")) var reviewCount: Int
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    init(_ deck: Deck, profileID: String) {
        id = WidgetDeckReference(profileID: profileID, deckID: deck.id).identifier
        name = deck.fullName; newCount = deck.newCount; learnCount = deck.learnCount; reviewCount = deck.reviewCount
    }
}
struct CollectionDeckQuery: EntityQuery {
    @MainActor func all() async throws -> [CollectionDeckEntity] {
        try await StudyModel.shared.performShortcut { engine, profile in
            try await engine.decks().map { CollectionDeckEntity($0, profileID: profile) }
        }
    }
    func entities(for identifiers: [String]) async throws -> [CollectionDeckEntity] { try await all().filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [CollectionDeckEntity] { try await all() }
}

struct CollectionNoteTypeEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Note type", table: "ShortcutActions"))
    static var defaultQuery = CollectionNoteTypeQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}
struct CollectionNoteTypeQuery: EntityQuery {
    @MainActor func all() async throws -> [CollectionNoteTypeEntity] {
        try await StudyModel.shared.performShortcut { engine, profile in
            try await engine.noteTypes().map { CollectionNoteTypeEntity(id: WidgetDeckReference(profileID: profile, deckID: $0.id).identifier, name: $0.name) }
        }
    }
    func entities(for identifiers: [String]) async throws -> [CollectionNoteTypeEntity] { try await all().filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [CollectionNoteTypeEntity] { try await all() }
}

struct CollectionNoteEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Note", table: "ShortcutActions"))
    static var defaultQuery = CollectionNoteQuery()
    let id: String
    @Property(title: LocalizedStringResource("Fields", table: "ShortcutActions")) var fields: [String]
    @Property(title: LocalizedStringResource("Tags", table: "ShortcutActions")) var tags: [String]
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(fields.first ?? id)") }
    init(_ note: ShortcutNote, profileID: String) {
        id = WidgetDeckReference(profileID: profileID, deckID: note.id).identifier
        fields = note.fields; tags = note.tags
    }
}
struct CollectionNoteQuery: EntityQuery {
    @MainActor func entities(for identifiers: [String]) async throws -> [CollectionNoteEntity] {
        try await StudyModel.shared.performShortcut { engine, profile in
            let ids = identifiers.compactMap { WidgetDeckReference(identifier: $0) }.filter { $0.profileID == profile }.map(\.deckID)
            return try await engine.shortcutNotes(ids: ids).map { CollectionNoteEntity($0, profileID: profile) }
        }
    }
}

struct AddNoteAction: AppIntent {
    static var title: LocalizedStringResource = LocalizedStringResource("Add note", table: "ShortcutActions")
    static var description: IntentDescription? = IntentDescription(LocalizedStringResource("Adds a note without opening the app. Fields are filled in order and may contain HTML.", table: "ShortcutActions"))
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: LocalizedStringResource("Fields in order", table: "ShortcutActions")) var fields: [String]
    @Parameter(title: LocalizedStringResource("Deck", table: "ShortcutActions")) var deck: CollectionDeckEntity?
    @Parameter(title: LocalizedStringResource("Note type", table: "ShortcutActions")) var noteType: CollectionNoteTypeEntity?
    @Parameter(title: LocalizedStringResource("Tags separated by spaces", table: "ShortcutActions")) var tags: String?
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<CollectionNoteEntity> {
        let model = StudyModel.shared
        let (deckReference, typeReference, contents) = (deck?.id, noteType?.id, fields)
        let words = (tags ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        let added = try await model.performShortcut { engine, profile in
            let id = try await engine.addShortcutNote(typeID: StudyModel.shortcutNumber(typeReference, profileID: profile),
                                                      deckID: StudyModel.shortcutNumber(deckReference, profileID: profile), fields: contents, tags: words)
            // Only the counts change; the card on screen stays as it is.
            if let decks = try? await engine.decks() { model.decks = decks }
            return CollectionNoteEntity(ShortcutNote(id: id, fields: contents, tags: words), profileID: profile)
        }
        return .result(value: added)
    }
}

struct ListDecksAction: AppIntent {
    static var title: LocalizedStringResource = LocalizedStringResource("Get decks", table: "ShortcutActions")
    static var description: IntentDescription? = IntentDescription(LocalizedStringResource("Returns every deck with today's card counts.", table: "ShortcutActions"))
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[CollectionDeckEntity]> {
        .result(value: try await CollectionDeckQuery().all())
    }
}

struct CreateDeckAction: AppIntent {
    static var title: LocalizedStringResource = LocalizedStringResource("Create deck", table: "ShortcutActions")
    static var description: IntentDescription? = IntentDescription(LocalizedStringResource("Creates a deck. Write Parent::Child for a deck inside another one.", table: "ShortcutActions"))
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: LocalizedStringResource("Name", table: "ShortcutActions")) var name: String
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<CollectionDeckEntity> {
        let model = StudyModel.shared
        let wanted = name
        let created = try await model.performShortcut { engine, profile in
            let id = try await engine.createDeckForSelection(wanted)
            let decks = try await engine.decks()
            model.decks = decks
            guard let deck = decks.first(where: { $0.id == id }) else { throw EngineError(message: AppText.localized("作成したデッキを確認できませんでした。")) }
            return CollectionDeckEntity(deck, profileID: profile)
        }
        return .result(value: created)
    }
}

struct CreateNoteTypeAction: AppIntent {
    static var title: LocalizedStringResource = LocalizedStringResource("Create note type", table: "ShortcutActions")
    static var description: IntentDescription? = IntentDescription(LocalizedStringResource("Creates a note type with these fields. Without templates, the first field asks for the second.", table: "ShortcutActions"))
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: LocalizedStringResource("Name", table: "ShortcutActions")) var name: String
    @Parameter(title: LocalizedStringResource("Field names in order", table: "ShortcutActions")) var fields: [String]
    @Parameter(title: LocalizedStringResource("Front templates in order", table: "ShortcutActions")) var fronts: [String]?
    @Parameter(title: LocalizedStringResource("Back templates in order", table: "ShortcutActions")) var backs: [String]?
    @Parameter(title: LocalizedStringResource("Styling (CSS)", table: "ShortcutActions")) var css: String?
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<CollectionNoteTypeEntity> {
        let (wanted, names, questions, answers, styling) = (name, fields, fronts ?? [], backs ?? [], css)
        let created = try await StudyModel.shared.performShortcut { engine, profile in
            let type = try await engine.createShortcutNoteType(name: wanted, fields: names, fronts: questions, backs: answers, css: styling)
            return CollectionNoteTypeEntity(id: WidgetDeckReference(profileID: profile, deckID: type.id).identifier, name: type.name)
        }
        return .result(value: created)
    }
}

struct FindNotesAction: AppIntent {
    static var title: LocalizedStringResource = LocalizedStringResource("Find notes", table: "ShortcutActions")
    static var description: IntentDescription? = IntentDescription(LocalizedStringResource("Searches as the card browser does and returns the newest notes first.", table: "ShortcutActions"))
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: LocalizedStringResource("Search text", table: "ShortcutActions")) var search: String
    @Parameter(title: LocalizedStringResource("Maximum number of notes", table: "ShortcutActions"), default: 20, inclusiveRange: (1, 200)) var limit: Int
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[CollectionNoteEntity]> {
        let (text, maximum) = (search, limit)
        let notes = try await StudyModel.shared.performShortcut { engine, profile in
            try await engine.shortcutNotes(search: text, limit: maximum).map { CollectionNoteEntity($0, profileID: profile) }
        }
        return .result(value: notes)
    }
}

struct UpdateNoteAction: AppIntent {
    static var title: LocalizedStringResource = LocalizedStringResource("Update note", table: "ShortcutActions")
    static var description: IntentDescription? = IntentDescription(LocalizedStringResource("Replaces the first fields of a note, its tags, or both. What is left out stays as it is.", table: "ShortcutActions"))
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: LocalizedStringResource("Note", table: "ShortcutActions")) var note: CollectionNoteEntity
    @Parameter(title: LocalizedStringResource("Fields in order", table: "ShortcutActions")) var fields: [String]?
    @Parameter(title: LocalizedStringResource("Tags separated by spaces", table: "ShortcutActions")) var tags: String?
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<CollectionNoteEntity> {
        let model = StudyModel.shared
        let (reference, contents) = (note.id, fields)
        let words = tags.map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
        let updated = try await model.performShortcut { engine, profile in
            guard let id = try StudyModel.shortcutNumber(reference, profileID: profile) else { throw EngineError(message: AppText.localized("ノートがありません。")) }
            let stored = try await engine.updateShortcutNote(id, fields: contents, tags: words)
            if model.card?.noteID == id { try? await model.reloadAfterEditing() }
            return CollectionNoteEntity(stored, profileID: profile)
        }
        return .result(value: updated)
    }
}

struct CollectionCardEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Card", table: "ShortcutActions"))
    static var defaultQuery = CollectionCardQuery()
    let id: String
    @Property(title: LocalizedStringResource("Question", table: "ShortcutActions")) var question: String
    @Property(title: LocalizedStringResource("Answer", table: "ShortcutActions")) var answer: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(question)") }
    init(_ card: ShortcutCard, profileID: String) {
        id = WidgetDeckReference(profileID: profileID, deckID: card.id).identifier
        question = card.question; answer = card.answer
    }
}
struct CollectionCardQuery: EntityQuery {
    @MainActor func entities(for identifiers: [String]) async throws -> [CollectionCardEntity] {
        try await StudyModel.shared.performShortcut { engine, profile in
            var cards: [CollectionCardEntity] = []
            for reference in identifiers.compactMap({ WidgetDeckReference(identifier: $0) }) where reference.profileID == profile {
                cards.append(CollectionCardEntity(try await engine.shortcutCard(reference.deckID), profileID: profile))
            }
            return cards
        }
    }
}

struct NextCardAction: AppIntent {
    static var title: LocalizedStringResource = LocalizedStringResource("Get next card", table: "ShortcutActions")
    static var description: IntentDescription? = IntentDescription(LocalizedStringResource("Returns the card to study next, or nothing when today's cards are finished.", table: "ShortcutActions"))
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: LocalizedStringResource("Deck", table: "ShortcutActions")) var deck: CollectionDeckEntity?
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<CollectionCardEntity?> {
        let reference = deck?.id
        let card = try await StudyModel.shared.performShortcut { engine, profile in
            try await engine.nextShortcutCard(deckID: StudyModel.shortcutNumber(reference, profileID: profile)).map { CollectionCardEntity($0, profileID: profile) }
        }
        return .result(value: card)
    }
}

enum CardAnswerOption: String, AppEnum {
    case again, hard, good, easy, bury, suspend
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Card answer", table: "ShortcutActions"))
    static var caseDisplayRepresentations: [CardAnswerOption: DisplayRepresentation] = [
        .again: DisplayRepresentation(title: LocalizedStringResource("Again", table: "ShortcutActions")),
        .hard: DisplayRepresentation(title: LocalizedStringResource("Hard", table: "ShortcutActions")),
        .good: DisplayRepresentation(title: LocalizedStringResource("Good", table: "ShortcutActions")),
        .easy: DisplayRepresentation(title: LocalizedStringResource("Easy", table: "ShortcutActions")),
        .bury: DisplayRepresentation(title: LocalizedStringResource("Bury until tomorrow", table: "ShortcutActions")),
        .suspend: DisplayRepresentation(title: LocalizedStringResource("Suspend", table: "ShortcutActions"))
    ]
}

struct AnswerCardAction: AppIntent {
    static var title: LocalizedStringResource = LocalizedStringResource("Answer card", table: "ShortcutActions")
    static var description: IntentDescription? = IntentDescription(LocalizedStringResource("Records an answer for a card, buries it, or suspends it.", table: "ShortcutActions"))
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: LocalizedStringResource("Card", table: "ShortcutActions")) var card: CollectionCardEntity
    @Parameter(title: LocalizedStringResource("Card answer", table: "ShortcutActions")) var choice: CardAnswerOption
    @Parameter(title: LocalizedStringResource("Seconds spent", table: "ShortcutActions"), default: 0, inclusiveRange: (0, 60)) var seconds: Int
    @MainActor func perform() async throws -> some IntentResult {
        let model = StudyModel.shared
        let (reference, answer, time) = (card.id, choice.rawValue, seconds)
        try await model.performShortcut { engine, profile in
            guard let id = try StudyModel.shortcutNumber(reference, profileID: profile), let value = ShortcutCardChoice(rawValue: answer) else {
                throw EngineError(message: AppText.localized("カードがありません。"))
            }
            try await engine.answerShortcutCard(id, value, seconds: time)
            // An open study screen must not answer the same state again.
            try? await model.reloadAfterEditing()
        }
        return .result()
    }
}

struct AddMediaAction: AppIntent {
    static var title: LocalizedStringResource = LocalizedStringResource("Add media file", table: "ShortcutActions")
    static var description: IntentDescription? = IntentDescription(LocalizedStringResource("Stores an image or a sound and returns the name to use in a field.", table: "ShortcutActions"))
    static var openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: LocalizedStringResource("File", table: "ShortcutActions")) var file: IntentFile
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let (name, data) = (file.filename, file.data)
        let stored = try await StudyModel.shared.performShortcut { engine, _ in try await engine.addShortcutMedia(name: name, data: data) }
        return .result(value: stored)
    }
}
