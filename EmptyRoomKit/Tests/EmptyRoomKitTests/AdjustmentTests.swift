import Testing
@testable import EmptyRoomKit

struct AdjustmentTests {
    @Test func mergeOverwritesOnlySetKeys() {
        var base = DevelopSettings(["Exposure2012": .number(1), "Contrast2012": .number(20), "WhiteBalance": .string("Custom")])
        base.merge(DevelopSettings(["Exposure2012": .number(-0.5), "Tint": .number(10)]))
        #expect(base.number("Exposure2012") == -0.5)
        #expect(base.number("Contrast2012") == 20)
        #expect(base.string("WhiteBalance") == "Custom")
        #expect(base.number("Tint") == 10)
    }

    @Test func registeredParametersCoverIssueWithLightroomRanges() {
        let all = AdjustmentGroups.all.flatMap(\.parameters)
        #expect(Set(all.map(\.key)).count == all.count)
        let ranges = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0.range) })
        for key in ["Contrast2012", "Highlights2012", "Shadows2012", "Whites2012", "Blacks2012", "Clarity2012",
                    "Texture", "Dehaze", "Vibrance", "Saturation"] {
            #expect(ranges[key] == -100...100, "\(key)")
        }
        #expect(ranges["Exposure2012"] == -5...5)
        #expect(ranges["Temperature"] == 2000...50000)
        #expect(ranges["Tint"] == -150...150)
    }

    @Test func outOfRangeValuesClamp() {
        let light = LightGroup()
        #expect(light.value("Contrast2012", in: DevelopSettings(["Contrast2012": .number(400)])) == 100)
        #expect(light.value("Exposure2012", in: .default) == 0)
    }

    @Test func asShotIgnoresTemperature() {
        let wb = WhiteBalanceGroup()
        #expect(wb.custom(in: DevelopSettings(["WhiteBalance": .string("As Shot"), "Temperature": .number(3000)])) == nil)
        #expect(wb.custom(in: DevelopSettings(["Temperature": .number(3000)]))?.temperature == 3000)
        #expect(wb.custom(in: .default) == nil)
    }

    @Test func toneCurveIsIdentityAtZeroAndMonotonicAtExtremes() {
        #expect(ToneCurve.table(contrast: 0, highlights: 0, shadows: 0, whites: 0, blacks: 0) == nil)
        for s in [-100.0, 100] {
            for pick in 0..<5 {
                var v = [0.0, 0, 0, 0, 0]
                v[pick] = s
                let t = ToneCurve.table(contrast: v[0], highlights: v[1], shadows: v[2], whites: v[3], blacks: v[4])!
                #expect(zip(t, t.dropFirst()).allSatisfy { $0 <= $1 })
                #expect(t.allSatisfy { $0 >= 0 && $0 <= 1 })
            }
        }
    }

    @Test func exposureTableIsMonotonicAndKeepsBlack() throws {
        for ev in [-5.0, -1, 1, 5] {
            let t = try #require(ToneCurve.table(exposure: ev, contrast: 0, highlights: 0, shadows: 0, whites: 0, blacks: 0))
            #expect(zip(t, t.dropFirst()).allSatisfy { $0 <= $1 })
            #expect(t.allSatisfy { $0 >= 0 && $0 <= 1 })
            #expect(ev > 0 ? t[100] > Float(100) / 255 : t[100] < Float(100) / 255)
        }
        #expect(try #require(ToneCurve.table(exposure: -5, contrast: 0, highlights: 0, shadows: 0, whites: 0, blacks: 0))[0] == 0)
    }
}
