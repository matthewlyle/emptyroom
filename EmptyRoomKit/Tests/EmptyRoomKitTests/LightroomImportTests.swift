import Foundation
import Testing
@testable import EmptyRoomKit

@MainActor @Suite struct LightroomImportTests {
    static let xmp = """
    <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
    <rdf:Description xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/" crs:Exposure2012="+0.50" crs:CropLeft="0.1" crs:CropRight="0.9" crs:HasSettings="True">
    <crs:MaskGroupBasedCorrections><rdf:Seq><rdf:li><rdf:Description crs:LocalExposure2012="1.0"/></rdf:li></rdf:Seq></crs:MaskGroupBasedCorrections>
    <crs:RetouchAreas><rdf:Seq><rdf:li crs:SpotType="heal"/></rdf:Seq></crs:RetouchAreas>
    </rdf:Description></rdf:RDF></x:xmpmeta>
    """

    @Test func importsXMPWithoutTouchingItAndWritesSidecarOnFirstEdit() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let photo = dir.appendingPathComponent("A.ARW")
        try Data().write(to: photo)
        let xmpURL = dir.appendingPathComponent("A.xmp")
        try Data(Self.xmp.utf8).write(to: xmpURL)
        let before = try Data(contentsOf: xmpURL)

        let session = EditSession(photo: photo, saveDelay: .milliseconds(1))
        #expect(session.sidecar.history.map(\.label) == ["Original", "Imported from Lightroom"])
        #expect(session.settings.number("Exposure2012") == 0.5)
        #expect(session.settings.number("CropLeft") == 0.1)
        #expect(session.settings.number("LocalExposure2012") == nil)
        let info = try #require(session.sidecar.history[1].info)
        #expect(info.joined().contains("Masks") && info.joined().contains("Healing"))
        session.flush()
        #expect(!FileManager.default.fileExists(atPath: SidecarFile.url(for: photo).path))

        session.edit(session.settings.merging(DevelopSettings(["Contrast2012": .number(10)])))
        session.flush()
        #expect(FileManager.default.fileExists(atPath: SidecarFile.url(for: photo).path))
        #expect(try Data(contentsOf: xmpURL) == before)
        guard case .loaded(let reloaded) = SidecarFile.load(for: photo) else { Issue.record("not loaded"); return }
        #expect(reloaded.history.count == 3 && reloaded.history[1].info != nil)
    }
}
