import Testing
@testable import EmptyRoomKit

struct AdjustmentTests {
    @Test func mergeOverwritesOnlySetKeys() {
        var base = DevelopSettings(["exposure": .number(1), "contrast": .number(20), "whiteBalance": .string("Custom")])
        base.merge(DevelopSettings(["exposure": .number(-0.5), "tint": .number(10)]))
        #expect(base.number("exposure") == -0.5)
        #expect(base.number("contrast") == 20)
        #expect(base.string("whiteBalance") == "Custom")
        #expect(base.number("tint") == 10)
    }

    @Test func registeredParametersCoverIssueWithLightroomRanges() {
        let all = AdjustmentGroups.all.flatMap(\.parameters)
        #expect(Set(all.map(\.key)).count == all.count)
        let ranges = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0.range) })
        for key in ["contrast", "highlights", "shadows", "whites", "blacks", "clarity",
                    "texture", "dehaze", "vibrance", "saturation"] {
            #expect(ranges[key] == -100...100, "\(key)")
        }
        #expect(ranges["exposure"] == -5...5)
        #expect(ranges["temperature"] == 2000...50000)
        #expect(ranges["tint"] == -150...150)
    }

    @Test func outOfRangeValuesClamp() {
        let light = LightGroup()
        #expect(light.value("contrast", in: DevelopSettings(["contrast": .number(400)])) == 100)
        #expect(light.value("exposure", in: .default) == 0)
    }

    @Test func asShotIgnoresTemperature() {
        let wb = WhiteBalanceGroup()
        #expect(wb.custom(in: DevelopSettings(["whiteBalance": .string("As Shot"), "temperature": .number(3000)])) == nil)
        #expect(wb.custom(in: DevelopSettings(["temperature": .number(3000)]))?.temperature == 3000)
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
}
