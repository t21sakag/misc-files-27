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
