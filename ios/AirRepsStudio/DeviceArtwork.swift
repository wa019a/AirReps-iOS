import Foundation

/// Picks the case and earbud artwork for the connected model.
/// Returns nil for models without dedicated artwork, so the SF Symbol fallback still shows.
enum DeviceArtwork {
    struct Set {
        /// Asset name for the earbud pair (or the headset).
        let bud: String
        /// Asset name for the charging case, or nil when the model has no case.
        let caseImage: String?
        /// True for over-ear headsets, which get a larger image and a "Headset" label.
        let isHeadset: Bool
    }

    static func forModel(_ name: String?) -> Set? {
        guard let name = name?.lowercased() else { return nil }
        if name.contains("max") {
            return Set(bud: "max", caseImage: nil, isHeadset: true)
        }
        if name.contains("pro") {
            return Set(bud: "airpro-buds", caseImage: "airpro-case", isHeadset: false)
        }
        if name.range(of: #"airpods (3|4|5)\b"#, options: .regularExpression) != nil {
            return Set(bud: "air3-buds", caseImage: "air3-case", isHeadset: false)
        }
        return nil
    }
}

extension DeviceArtwork {
    /// SF Symbol for the connected model: AirPods Max, AirPods Pro, or plain AirPods.
    static func headerSymbol(_ name: String?) -> String {
        let n = name?.lowercased() ?? ""
        if n.contains("max") { return "airpods.max" }
        if n.contains("pro") { return "airpods.pro" }
        return "airpods"
    }
}
