import XCTest
@testable import SkiResort3D

final class ZipAndUpdateTests: XCTestCase {
    private func buildSingleEntryStoredZip(entryName: String, content: Data) -> Data {
        let nameData = Data(entryName.utf8)
        var out = Data()

        func appendU16(_ v: UInt16) {
            out.append(UInt8(v & 0xFF))
            out.append(UInt8((v >> 8) & 0xFF))
        }
        func appendU32(_ v: UInt32) {
            out.append(UInt8(v & 0xFF))
            out.append(UInt8((v >> 8) & 0xFF))
            out.append(UInt8((v >> 16) & 0xFF))
            out.append(UInt8((v >> 24) & 0xFF))
        }

        // Local file header
        appendU32(0x04034b50)
        appendU16(20) // version needed
        appendU16(0)  // flags
        appendU16(0)  // stored
        appendU16(0); appendU16(0) // time/date
        appendU32(0)  // crc32 (unchecked)
        appendU32(UInt32(content.count))
        appendU32(UInt32(content.count))
        appendU16(UInt16(nameData.count))
        appendU16(0)  // extra len
        out.append(nameData)
        out.append(content)

        // Central directory header
        let cdOffset = UInt32(out.count)
        appendU32(0x02014b50)
        appendU16(20); appendU16(20)
        appendU16(0); appendU16(0)
        appendU16(0); appendU16(0)
        appendU32(0)
        appendU32(UInt32(content.count))
        appendU32(UInt32(content.count))
        appendU16(UInt16(nameData.count))
        appendU16(0); appendU16(0) // extra, comment
        appendU16(0); appendU16(0); appendU32(0) // disk, attrs
        appendU32(0) // local header offset
        out.append(nameData)
        let cdSize = UInt32(out.count) - cdOffset

        // End of central directory
        appendU32(0x06054b50)
        appendU16(0); appendU16(0)
        appendU16(1); appendU16(1)
        appendU32(cdSize)
        appendU32(cdOffset)
        appendU16(0)
        return out
    }

    func testZipExtractorExtractsStoredFile() throws {
        let zip = buildSingleEntryStoredZip(entryName: "hello/world.txt", content: Data("niseko".utf8))
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("zip-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dest) }
        try ZipExtractor.extract(data: zip, to: dest)
        let extracted = try String(contentsOf: dest.appendingPathComponent("hello/world.txt"), encoding: .utf8)
        XCTAssertEqual(extracted, "niseko")
    }

    func testZipExtractorRejectsZipSlip() {
        let zip = buildSingleEntryStoredZip(entryName: "../escape.txt", content: Data("bad".utf8))
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("zip-slip-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dest) }
        XCTAssertThrowsError(try ZipExtractor.extract(data: zip, to: dest))
    }

    func testAppUpdateManagerParsesAndComparesVersion() throws {
        let json = """
        {
          "schemaVersion": 1,
          "tag": "v1.0.2",
          "buildNumber": 3,
          "versionName": "1.0.2",
          "ipaUrl": "https://github.com/cheanlee0321/3d_ski_resort_map_ios-releases/releases/download/v1.0.2/SkiResort3D-unsigned.ipa",
          "releaseUrl": "https://github.com/cheanlee0321/3d_ski_resort_map_ios-releases/releases/tag/v1.0.2",
          "sizeBytes": 12345678,
          "sha256": "abc123",
          "releaseNotes": "Bug fixes",
          "distributionMode": "unsigned"
        }
        """.data(using: .utf8)!
        let parsed = try AppUpdateManager.parseVersionJSON(json)
        XCTAssertEqual(parsed.buildNumber, 3)
        XCTAssertTrue(AppUpdateManager.isUpdateAvailable(remote: parsed, currentBuildNumber: 2))
        XCTAssertFalse(AppUpdateManager.isUpdateAvailable(remote: parsed, currentBuildNumber: 3))
        XCTAssertTrue(AppUpdateManager.isTrustedURL(parsed.ipaUrl))
        XCTAssertFalse(AppUpdateManager.isTrustedURL("https://evil.example.com/app.ipa"))
    }
}
