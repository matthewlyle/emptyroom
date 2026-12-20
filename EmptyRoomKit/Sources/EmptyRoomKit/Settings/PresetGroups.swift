import Foundation

/// Which settings keys belong to which adjustment group, for choosing what a saved preset holds.
public enum PresetGroups {
    /// Groups a new preset includes unless the user changes it: everything but crop.
    public static var defaultSelection: Set<String> { Set(AdjustmentGroups.all.map(\.id)).subtracting(["crop"]) }

    public static func keys(of group: any AdjustmentGroup) -> Set<String> {
        var keys = Set(group.parameters.map(\.key)).union(group.curveKeys)
        switch group.id {
        case "crop": keys.formUnion(CropFrame.keys + [CropOrientation.key])
        case "whiteBalance": keys.insert(WhiteBalanceGroup.mode)
        case "colorMixer": keys.insert(ColorMixerGroup.grayscale)
        case "calibration": keys.insert("CameraProfile")
        default: break
        }
        return keys
    }

    /// `settings` cut down to the groups in `selection`, the way Lightroom's New Preset does: only
    /// settings the photo has set.
    public static func filter(_ settings: DevelopSettings, groups selection: Set<String>) -> DevelopSettings {
        var allowed = Set<String>()
        for group in AdjustmentGroups.all where selection.contains(group.id) { allowed.formUnion(Self.keys(of: group)) }
        return DevelopSettings(settings.values.filter { allowed.contains($0.key) })
    }

    /// Pastes `copied` onto `target` the way Lightroom's Paste Settings does: every setting of the
    /// chosen groups is replaced, so one the copy doesn't set goes back to its default; other groups are kept.
    public static func paste(_ copied: DevelopSettings, groups selection: Set<String>, onto target: DevelopSettings) -> DevelopSettings {
        let replaced = keys(in: selection)
        let cleared = target.values.filter { !replaced.contains($0.key) }
        return DevelopSettings(cleared).merging(filter(copied, groups: selection))
    }

    private static func keys(in selection: Set<String>) -> Set<String> {
        AdjustmentGroups.all.filter { selection.contains($0.id) }.reduce(into: Set<String>()) { $0.formUnion(keys(of: $1)) }
    }
}
