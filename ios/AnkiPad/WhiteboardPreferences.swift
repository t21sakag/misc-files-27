import Foundation

struct WhiteboardBrush: Codable, Equatable, Identifiable {
    var colorRGBA: UInt32
    var width: Double = 3
    var clampedWidth: Double { width.isFinite ? min(40, max(1, width)) : 3 }
    var id: String { "\(colorRGBA)-\(Int((clampedWidth * 10).rounded()))" }
}

/// Undo/redo for drawing, erasing and clearing. Each entry is the complete
/// stroke list before (or after) one change, so an erased stroke returns to its
/// original position instead of removing an unrelated later stroke.
struct WhiteboardStrokeHistory<Stroke> {
    private var past: [[Stroke]] = []
    private var future: [[Stroke]] = []
    private let limit = 200

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    mutating func record(previous strokes: [Stroke]) {
        past.append(strokes)
        if past.count > limit { past.removeFirst(past.count - limit) }
        future.removeAll()
    }
    mutating func undo(from strokes: inout [Stroke]) -> Bool {
        guard let previous = past.popLast() else { return false }
        future.append(strokes)
        strokes = previous
        return true
    }
    mutating func redo(into strokes: inout [Stroke]) -> Bool {
        guard let next = future.popLast() else { return false }
        past.append(strokes)
        strokes = next
        return true
    }
    mutating func clear() {
        past.removeAll()
        future.removeAll()
    }
}

/// The eraser chosen last. As upstream, its kind and the width of each kind hold for all decks.
struct WhiteboardEraser: Codable, Equatable {
    enum Kind: String, Codable { case strokes, ink, fixedInk }
    var kind = Kind.strokes
    var widths: [String: Double] = [:]
    static let key = "whiteboardEraser"
    /// Nothing: the width the system gives to this kind.
    var width: Double? { widths[kind.rawValue].flatMap { $0.isFinite && $0 > 0 ? $0 : nil } }
    mutating func remember(_ kind: Kind, width: Double) {
        self.kind = kind
        if width.isFinite, width > 0 { widths[kind.rawValue] = width }
    }
    static func load(_ data: Data? = UserDefaults.standard.data(forKey: key)) -> Self {
        data.flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self()
    }
    func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
}

/// Per-deck whiteboard state, matching AnkiDroid's MetaDB `whiteboardState` row for the studied deck.
struct WhiteboardPreferences: Codable, Equatable {
    var enabled = false
    var visible = true
    var stylusOnly = false
    var lightPenColor: UInt32?
    var darkPenColor: UInt32?
    var strokeWidth: Double = 3
    var lightBrushes: [WhiteboardBrush] = []
    var darkBrushes: [WhiteboardBrush] = []
    var toolPickerVisible = true

    init(
        enabled: Bool = false,
        visible: Bool = true,
        stylusOnly: Bool = false,
        lightPenColor: UInt32? = nil,
        darkPenColor: UInt32? = nil,
        strokeWidth: Double = 3,
        lightBrushes: [WhiteboardBrush] = [],
        darkBrushes: [WhiteboardBrush] = []
    ) {
        self.enabled = enabled
        self.visible = visible
        self.stylusOnly = stylusOnly
        self.lightPenColor = lightPenColor
        self.darkPenColor = darkPenColor
        self.strokeWidth = Self.clampWidth(strokeWidth)
        self.lightBrushes = lightBrushes
        self.darkBrushes = darkBrushes
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, visible, stylusOnly, lightPenColor, darkPenColor, strokeWidth, lightBrushes, darkBrushes, toolPickerVisible
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        visible = try container.decodeIfPresent(Bool.self, forKey: .visible) ?? true
        stylusOnly = try container.decodeIfPresent(Bool.self, forKey: .stylusOnly) ?? false
        lightPenColor = try container.decodeIfPresent(UInt32.self, forKey: .lightPenColor)
        darkPenColor = try container.decodeIfPresent(UInt32.self, forKey: .darkPenColor)
        strokeWidth = Self.clampWidth(try container.decodeIfPresent(Double.self, forKey: .strokeWidth) ?? 3)
        lightBrushes = try container.decodeIfPresent([WhiteboardBrush].self, forKey: .lightBrushes) ?? []
        darkBrushes = try container.decodeIfPresent([WhiteboardBrush].self, forKey: .darkBrushes) ?? []
        toolPickerVisible = try container.decodeIfPresent(Bool.self, forKey: .toolPickerVisible) ?? true
    }

    static func clampWidth(_ value: Double) -> Double {
        value.isFinite ? min(40, max(1, value)) : 3
    }

    static func key(deckID: String) -> String { "whiteboard.deck." + deckID }
    static func load(_ data: Data?, legacyStylusOnly: Bool = false) -> Self {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self(stylusOnly: legacyStylusOnly) }
        return value
    }
    func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
    var showsCanvas: Bool { enabled && visible }
    var clampedStrokeWidth: Double { Self.clampWidth(strokeWidth) }
    /// Upstream ties visibility to the enabled state whenever the whiteboard itself is toggled.
    mutating func toggleEnabled() {
        enabled.toggle()
        visible = enabled
    }
    mutating func toggleVisible() {
        guard enabled else { return }
        visible.toggle()
    }
    func penColor(dark: Bool) -> UInt32? { dark ? darkPenColor : lightPenColor }
    mutating func setPenColor(_ rgba: UInt32, dark: Bool) {
        if dark { darkPenColor = rgba } else { lightPenColor = rgba }
    }
    mutating func setStrokeWidth(_ width: Double) {
        strokeWidth = Self.clampWidth(width)
    }
    func brushes(dark: Bool) -> [WhiteboardBrush] { dark ? darkBrushes : lightBrushes }
    mutating func addBrush(colorRGBA: UInt32, width: Double? = nil, dark: Bool) {
        let resolvedWidth = Self.clampWidth(width ?? strokeWidth)
        let brush = WhiteboardBrush(colorRGBA: colorRGBA, width: resolvedWidth)
        if dark {
            if let existing = darkBrushes.firstIndex(where: { $0.id == brush.id }) { darkBrushes[existing] = brush }
            else { darkBrushes.append(brush) }
        } else {
            if let existing = lightBrushes.firstIndex(where: { $0.id == brush.id }) { lightBrushes[existing] = brush }
            else { lightBrushes.append(brush) }
        }
        setPenColor(colorRGBA, dark: dark)
        setStrokeWidth(resolvedWidth)
    }
    mutating func selectBrush(_ index: Int, dark: Bool) {
        let list = brushes(dark: dark)
        guard list.indices.contains(index) else { return }
        let brush = list[index]
        setPenColor(brush.colorRGBA, dark: dark)
        setStrokeWidth(brush.clampedWidth)
    }
    /// Gives a saved brush the current pen colour and width, in the same place.
    mutating func replaceBrush(at index: Int, colorRGBA: UInt32, dark: Bool) {
        var list = brushes(dark: dark)
        guard list.indices.contains(index) else { return }
        let brush = WhiteboardBrush(colorRGBA: colorRGBA, width: clampedStrokeWidth)
        guard !list.enumerated().contains(where: { $0.offset != index && $0.element.id == brush.id }) else { return }
        list[index] = brush
        if dark { darkBrushes = list } else { lightBrushes = list }
    }
    mutating func removeBrush(at index: Int, dark: Bool) {
        if dark {
            guard darkBrushes.indices.contains(index) else { return }
            darkBrushes.remove(at: index)
        } else {
            guard lightBrushes.indices.contains(index) else { return }
            lightBrushes.remove(at: index)
        }
    }
}
