import Foundation
import Testing
@testable import EmptyRoomKit

struct LightroomPresetTests {
    static let packsDir = URL(filePath: ProcessInfo.processInfo.environment["EMPTYROOM_PRESETS_DIR"]
        ?? NSHomeDirectory() + "/Photos/LR Presets")

    static func presetFiles(_ ext: String) -> [URL] {
        guard let e = FileManager.default.enumerator(at: packsDir, includingPropertiesForKeys: nil) else { return [] }
        return (e.allObjects as! [URL]).filter { $0.pathExtension == ext }.sorted { $0.path < $1.path }
    }

    @Test func lrtemplateParsesTableAndCurves() throws {
        let text = """
        s = {
        \tid = "X", -- comment
        \ttitle = "C - Test",
        \tvalue = { settings = { Contrast2012 = -20, ConvertToGrayscale = false, ProcessVersion = "6.7",
        \t\tToneCurvePV2012 = { 0, 26, 255, 215, }, Sharpness = 1.5e1, Mystery = "x" }, uuid = "U" },
        \tversion = 0,
        }
        """
        let p = try LightroomPreset.parseLrtemplate(text)
        #expect(p.name == "C - Test")
        #expect(p.settings.number("Contrast2012") == -20)
        #expect(p.settings.number("Sharpness") == 15)
        #expect(p.settings.values["ConvertToGrayscale"] == .bool(false))
        #expect(p.settings.string("ProcessVersion") == "6.7")
        #expect(p.settings.values["ToneCurvePV2012"] == .array([.array([.number(0), .number(26)]), .array([.number(255), .number(215)])]))
        #expect(p.unknownKeys == ["Mystery"])
        #expect(p.settings.values["Mystery"] == .string("x"))
    }

    @Test func xmpParsesAttributesAndSeq() throws {
        let xmp = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/" crs:HasSettings="True"
          crs:Contrast2012="-20" crs:ConvertToGrayscale="False" crs:ProcessVersion="6.7" crs:Sharpness="15">
        <crs:ToneCurvePV2012><rdf:Seq><rdf:li>0,26</rdf:li><rdf:li>255,215</rdf:li></rdf:Seq></crs:ToneCurvePV2012>
        </rdf:Description></rdf:RDF></x:xmpmeta>
        """
        let p = try LightroomPreset.parseXMP(Data(xmp.utf8), fallbackName: "n")
        #expect(p.name == "n")
        #expect(p.settings.number("Contrast2012") == -20)
        #expect(p.settings.values["ConvertToGrayscale"] == .bool(false))
        #expect(p.settings.string("ProcessVersion") == "6.7")
        #expect(p.settings.values["ToneCurvePV2012"] == .array([.array([.number(0), .number(26)]), .array([.number(255), .number(215)])]))
        #expect(p.settings.values["HasSettings"] == nil)
    }

    @Test func thirdPartyProfileFallsBackToAdobeStandard() throws {
        let p = try LightroomPreset.parseLrtemplate(
            #"s = { title = "SO - X", value = { settings = { CameraProfile = "PX-680 C" } } }"#)
        #expect(p.settings.string("CameraProfile") == "Adobe Standard")
        #expect(p.info.contains { $0.contains("PX-680 C") && $0.contains("Adobe Standard") })
        let adobe = try LightroomPreset.parseLrtemplate(
            #"s = { title = "A", value = { settings = { CameraProfile = "Adobe Portrait" } } }"#)
        #expect(adobe.settings.string("CameraProfile") == "Adobe Portrait")
        #expect(adobe.info.isEmpty)
    }

    @Test func preProcessVersion2012ToneSettingsAreSkipped() throws {
        let p = try LightroomPreset.parseLrtemplate(
            #"s = { title = "Old", value = { settings = { ProcessVersion = "5.7", Exposure = 1, Brightness = 50, FillLight = 20, Contrast2012 = 5 } } }"#)
        #expect(p.settings.values["Exposure"] == nil && p.settings.values["Brightness"] == nil && p.settings.values["FillLight"] == nil)
        #expect(p.settings.number("Contrast2012") == 5)
        #expect(!p.info.isEmpty)
    }

    /// SMAL ships the same presets in both formats: they must parse to the same settings.
    @Test func bothFormatsGiveTheSameSettings() throws {
        let xmps = Self.presetFiles("xmp").filter { $0.path.contains("SMAL") }
        var compared = 0
        for xmp in xmps {
            let sibling = Self.presetFiles("lrtemplate").first {
                $0.deletingPathExtension().lastPathComponent == xmp.deletingPathExtension().lastPathComponent
            }
            guard let lr = sibling else { continue }
            let a = try LightroomPreset.parse(contentsOf: xmp), b = try LightroomPreset.parse(contentsOf: lr)
            // The two files are exports of one look; compare every key they both set, and curves exactly.
            for (key, value) in a.settings.values where b.settings.values[key] != nil && key != "ProcessVersion" {
                #expect(b.settings.values[key] == value, "\(xmp.lastPathComponent): \(key)")
            }
            compared += 1
        }
        if !xmps.isEmpty { #expect(compared > 0, "no xmp had an lrtemplate twin") }
    }

    @Test func everyBundledPresetParses() throws {
        let files = Self.presetFiles("lrtemplate") + Self.presetFiles("xmp")
        guard !files.isEmpty else { print("preset packs not found; skipped"); return }
        var failures: [String] = [], unknown = Set<String>(), count = 0
        for url in files {
            do {
                let p = try LightroomPreset.parse(contentsOf: url)
                unknown.formUnion(p.unknownKeys)
                count += 1
            } catch { failures.append("\(url.lastPathComponent): \(error)") }
        }
        print("parsed \(count) presets; unknown keys: \(unknown.sorted())")
        #expect(failures.isEmpty, "\(failures.prefix(10))")
    }
}
