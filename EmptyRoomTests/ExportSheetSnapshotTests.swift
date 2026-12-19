import EmptyRoomKit
import SwiftUI
import Testing
@testable import EmptyRoom

@MainActor
struct ExportSheetSnapshotTests {
    /// Layout, text and colour of the sheet; Liquid Glass buttons go through the Mac probe.
    @Test func exportSheet() throws {
        let dir = URL(filePath: NSTemporaryDirectory()).appending(path: "snap-\(UUID().uuidString)")
        let model = ExportModel(dataDirectory: DataDirectory(environment: ["EMPTYROOM_DATA_DIR": dir.path]))
        model.preferences = ExportPreferences(albumsPath: "/Albums", album: "Lisbon 2026")
        let photos = (1...3).map { URL(filePath: "/fixtures/DSC000\($0).ARW") }
        let sheet = ExportSheet(photos: photos, model: model) {}
            .background(Color(white: 0.14))
        try assertSnapshot(of: sheet, named: "export-sheet", size: CGSize(width: 420, height: 400))
    }
}
