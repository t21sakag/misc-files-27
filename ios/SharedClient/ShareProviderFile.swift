import Foundation
import UniformTypeIdentifiers

/// NSItemProvider may delete its temporary file as soon as its callback returns.
/// Copy within that callback; the composer owns this lease until publication.
final class ShareProviderFile: @unchecked Sendable {
    let file: SharedIncomingFile
    private let directory: URL
    private init(file: SharedIncomingFile, directory: URL) { self.file = file; self.directory = directory }
    deinit { try? FileManager.default.removeItem(at: directory) }

    static func preferredType(_ provider: NSItemProvider) -> String? {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) { return UTType.fileURL.identifier }
        let types = provider.registeredTypeIdentifiers
        if let media = types.first(where: { identifier in
            guard let type = UTType(identifier) else { return false }
            return type.conforms(to: .image) || type.conforms(to: .audio) || type.conforms(to: .movie)
        }) { return media }
        // A string/remote URL should remain a text draft, rather than its
        // interchangeable data representation becoming an imported document.
        guard !provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
              !provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) else { return nil }
        return types.first { UTType($0)?.conforms(to: .data) == true }
    }
    private static func isMedia(_ type: UTType) -> Bool { type.conforms(to: .image) || type.conforms(to: .audio) || type.conforms(to: .movie) }
    /// A picture, sound or film to put into a field.
    static func mediaType(_ provider: NSItemProvider) -> String? {
        let types = provider.registeredTypeIdentifiers.compactMap { identifier in UTType(identifier).map { (identifier, $0) } }
        // Text wins: copied table cells also offer a picture of themselves. An SVG picture is both.
        guard !types.contains(where: { $0.1.conforms(to: .text) && !isMedia($0.1) }) else { return nil }
        let media = types.filter { isMedia($0.1) }
        // One picture is often offered in several formats; prefer those every Anki client shows.
        let common: [UTType] = [.png, .jpeg, .gif, .webP, .svg]
        return (media.first { common.contains($0.1) } ?? media.first)?.0
    }
    /// A document which was dropped on the app. Plain text counts only when it is a file.
    static func documentType(_ provider: NSItemProvider) -> String? {
        if let type = preferredType(provider) { return type }
        guard ["txt", "csv", "tsv"].contains(((provider.suggestedName ?? "") as NSString).pathExtension.lowercased()) else { return nil }
        return provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .text) == true }
    }
    static func load(_ provider: NSItemProvider, type: String) async throws -> ShareProviderFile {
        try await withCheckedThrowingContinuation { continuation in start(provider, type: type) { continuation.resume(with: $0) } }
    }
    /// Dropped items can only be requested before the drop handler returns, so this starts at once.
    static func start(_ provider: NSItemProvider, type: String, completion: @escaping @Sendable (Result<ShareProviderFile, Error>) -> Void) {
        let suggestedName = provider.suggestedName
        if type == UTType.fileURL.identifier {
            provider.loadItem(forTypeIdentifier: type, options: nil) { value, error in
                if let error { completion(.failure(error)); return }
                let url: URL?
                if let direct = value as? URL { url = direct }
                else if let data = value as? Data, let string = String(data: data, encoding: .utf8) {
                    url = URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines))
                } else if let string = value as? String { url = URL(string: string) }
                else { url = nil }
                guard let url, url.isFileURL else { completion(.failure(CocoaError(.fileReadUnsupportedScheme))); return }
                completion(Result { try copy(url, name: suggestedName, type: nil) })
            }
        } else {
            provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                if let error { completion(.failure(error)); return }
                guard let url else { completion(.failure(CocoaError(.fileReadUnknown))); return }
                completion(Result { try copy(url, name: suggestedName, type: type) })
            }
        }
    }
    private static func copy(_ source: URL, name: String?, type: String?) throws -> ShareProviderFile {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result: Result<ShareProviderFile, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: source, options: .withoutChanges, error: &coordinationError) { readable in
            result = Result {
                guard try readable.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw CocoaError(.fileReadUnsupportedScheme) }
                let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Share-" + UUID().uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                do {
                    let declared = type.flatMap { UTType($0) }
                    let original = (name?.isEmpty == false ? name! : source.lastPathComponent)
                    let namedExtension = (original as NSString).pathExtension
                    let ext = !namedExtension.isEmpty ? namedExtension : (!source.pathExtension.isEmpty ? source.pathExtension : declared?.preferredFilenameExtension)
                    let local = directory.appendingPathComponent(ext?.isEmpty == false ? "source." + ext! : "source")
                    try FileManager.default.copyItem(at: readable, to: local)
                    let displayName = (original as NSString).pathExtension.isEmpty && ext?.isEmpty == false ? original + "." + ext! : original
                    return ShareProviderFile(file: SharedIncomingFile(url: local, name: displayName, typeIdentifier: type, preferredExtension: ext), directory: directory)
                } catch { try? FileManager.default.removeItem(at: directory); throw error }
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}
