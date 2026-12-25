import Foundation

/// The mask and picture fields of an image occlusion note type.
/// The engine also names the first fields of any other type with four or more,
/// so the type's own record decides, as upstream does.
struct OcclusionFields: Equatable {
    let occlusions: Int
    let image: Int
    init?(noteType: [String: Any], engineFields: [String: Any]?) {
        guard let engineFields,
              (noteType["config"] as? [String: Any])?["originalStockKind"] as? String == "ORIGINAL_STOCK_KIND_IMAGE_OCCLUSION" else { return nil }
        occlusions = engineFields["occlusions"] as? Int ?? 0
        image = engineFields["image"] as? Int ?? 0
    }
}
