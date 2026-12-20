import Foundation

/// Names a history step from the change it made, e.g. `Exposure +0.35`.
public enum HistoryLabel {
    public static func describe(from old: DevelopSettings, to new: DevelopSettings) -> String {
        let keys = changedKeys(from: old, to: new)
        if keys.contains(LUTGroup.file) {
            return new.string(LUTGroup.file).map { "LUT: \(LUTLibrary.displayName($0))" } ?? "LUT Off"
        }
        let groups = AdjustmentGroups.all
        let params = groups.flatMap { g in g.parameters.filter { keys.contains($0.key) }.map { (g, $0) } }
        guard !params.isEmpty else {
            let owners = groups.filter { g in g.curveKeys.contains { keys.contains($0) } }
            return owners.count == 1 ? owners[0].title : "Edit"
        }
        if params.count == 1 {
            let p = params[0].1
            let v = new.number(p.key).map(p.clamped) ?? p.defaultValue
            return "\(p.label) \(format(v, p))"
        }
        let owners = Set(params.map { $0.0.id })
        if owners.count == 1, let g = params.first?.0 { return g.title }
        return "Edit"
    }

    public static func changedKeys(from old: DevelopSettings, to new: DevelopSettings) -> Set<String> {
        Set(old.values.keys).union(new.values.keys).filter { old.values[$0] != new.values[$0] }
    }

    private static func format(_ v: Double, _ p: AdjustmentParameter) -> String {
        v.formatted(.number.grouping(.never).precision(.fractionLength(p.decimals))
            .sign(strategy: p.range.lowerBound < 0 ? .always(includingZero: false) : .automatic))
    }
}
