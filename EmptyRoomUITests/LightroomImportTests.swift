import XCTest

final class LightroomImportTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// A raw with a Lightroom `.xmp` opens with its edits as the first history step.
    @MainActor
    func testHistoryShowsImportedLightroomEdits() throws {
        let source = URL(filePath: ProcessInfo.processInfo.environment["EMPTYROOM_FIXTURES_DIR"] ?? NSHomeDirectory() + "/.cache/emptyroom-fixtures")
        let name = try XCTUnwrap(try FileManager.default.contentsOfDirectory(atPath: source.path).first { $0.contains("ILCE-7M2") && $0.hasSuffix(".ARW") })
        let dir = URL(filePath: NSTemporaryDirectory()).appending(path: "emptyroom-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source.appending(path: name), to: dir.appending(path: name))
        let xmp = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/" crs:Exposure2012="+0.50" crs:Contrast2012="+20" crs:CropLeft="0.1" crs:CropTop="0.1" crs:CropRight="0.9" crs:CropBottom="0.9" crs:HasSettings="True">
        <crs:MaskGroupBasedCorrections><rdf:Seq><rdf:li><rdf:Description crs:LocalExposure2012="1.0"/></rdf:li></rdf:Seq></crs:MaskGroupBasedCorrections>
        <crs:RetouchAreas><rdf:Seq><rdf:li crs:SpotType="heal"/></rdf:Seq></crs:RetouchAreas>
        </rdf:Description></rdf:RDF></x:xmpmeta>
        """
        try Data(xmp.utf8).write(to: dir.appending(path: (name as NSString).deletingPathExtension + ".xmp"))

        let (app, _) = try launchApp(fixture: "ILCE-7M2", in: dir)
        let window = app.windows["EmptyRoom"]
        XCTAssertTrue(window.descendants(matching: .any)["adjustments-panel"].waitForExistence(timeout: 10))
        window.radioButtons["History"].click()
        sleep(3)
        let shot = XCTAttachment(screenshot: window.screenshot())
        shot.name = "history"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertEqual(window.textFields["value-Exposure2012"].value as? String, "0.50")
        app.terminate()
    }
}
