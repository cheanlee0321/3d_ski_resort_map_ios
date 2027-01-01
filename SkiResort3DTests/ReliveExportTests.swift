import XCTest
@testable import SkiResort3D

final class ReliveExportTests: XCTestCase {
    private func makeTempDir() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("relive-export-test-\(UUID().uuidString)", isDirectory: true)
    }

    func testSanitizeFileNameRejectsPathTraversalAndBadChars() {
        XCTAssertEqual(ReliveExportBridge.sanitizeFileName("../../evil/my clip?.mp4", fallback: "replay.mp4"), "my_clip_.mp4")
        XCTAssertEqual(ReliveExportBridge.sanitizeFileName("...", fallback: "replay.mp4"), "replay.mp4")
        XCTAssertEqual(ReliveExportBridge.sanitizeFileName("", fallback: "track.gpx"), "track.gpx")
    }

    func testStreamingBase64ExportWithOptionalGpx() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let bridge = ReliveExportBridge(baseDirectory: dir)
        let gpxSample = "<gpx version=\"1.1\"></gpx>"
        let meta = """
        {"filename":"trip.mp4","mimeType":"video/mp4","gpxXml":"<gpx version=\\"1.1\\"></gpx>","gpxFilename":"trip.gpx"}
        """
        bridge.start(metaJson: meta)

        let part1 = Data("HELLO_".utf8)
        let part2 = Data("MP4_WORLD".utf8)
        bridge.appendBase64Chunk(part1.base64EncodedString())
        bridge.appendBase64Chunk(part2.base64EncodedString())

        let result = bridge.finish()
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.mimeType, "video/mp4")
        XCTAssertEqual(result?.files.count, 2)

        let videoBytes = try Data(contentsOf: result!.files[0])
        XCTAssertEqual(videoBytes, Data("HELLO_MP4_WORLD".utf8))
        let gpxText = try String(contentsOf: result!.files[1], encoding: .utf8)
        XCTAssertEqual(gpxText, gpxSample)
    }

    func testAbortCleansUpPartialFile() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let bridge = ReliveExportBridge(baseDirectory: dir)
        bridge.start(metaJson: "{\"filename\":\"partial.mp4\"}")
        bridge.appendBytes(Data("incomplete".utf8))
        bridge.abort()

        let partialPath = dir.appendingPathComponent("partial.mp4").path
        XCTAssertFalse(FileManager.default.fileExists(atPath: partialPath))
        XCTAssertNil(bridge.finish())
    }
}
