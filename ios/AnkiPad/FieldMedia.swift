import SwiftUI
import UniformTypeIdentifiers

/// Pictures, sounds and films which were pasted or dropped into a field.
enum FieldMedia {
    /// As upstream. Larger files can still be chosen from the field's menu.
    static let maximumBytes = 5 * 1000 * 1000
    static func requireAllowedSize(_ bytes: Int) throws {
        guard bytes <= maximumBytes else { throw EngineError(message: AppText.localized("貼り付けるファイルが大きすぎます（5MBまで）。「ファイルから画像・音声を追加」から選んでください。")) }
    }
    /// What the field shows for a file in the collection.
    static func content(_ name: String, kind: IncomingImportFile.Kind) -> String {
        let encoded = name.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
        switch kind {
        case .image: return "<img src=\"\(encoded)\">"
        case .video: return "<video controls src=\"\(encoded)\"></video>"
        default: return "[sound:\(name)]"
        }
    }
    /// A picture in the format the user asked for, or in one which every Anki client shows. Nil keeps the file as it is.
    static func converted(_ url: URL, asPNG: Bool) throws -> (data: Data, ext: String)? {
        let current = url.pathExtension.lowercased()
        guard asPNG ? current != "png" : !["png", "jpg", "jpeg", "gif", "webp", "svg"].contains(current) else { return nil }
        // Animations and vector pictures would lose what they are.
        guard MediaImagePreparation.canRasterize(url), let image = UIImage(contentsOfFile: url.path) else { return nil }
        guard let data = asPNG ? image.pngData() : image.jpegData(compressionQuality: 0.95) else { throw EngineError(message: AppText.localized("写真を変換できませんでした。")) }
        return (data, asPNG ? "png" : "jpg")
    }
}
