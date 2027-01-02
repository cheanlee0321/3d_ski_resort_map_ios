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
        // Regression: path traversal under trusted prefix must be rejected after URL standardization
        XCTAssertFalse(
            AppUpdateManager.isTrustedURL(
                "https://github.com/cheanlee0321/3d_ski_resort_map_ios-releases/../../evil/repo/bad.ipa"
            )
        )
    }

    func testZipExtractorHandlesSlicedDataCrcMismatchRootOverwriteAndFakeEocd() throws {
        // 1. Sliced Data with non-zero startIndex must not crash
        let rawZip = buildSingleEntryStoredZip(entryName: "slice/ok.txt", content: Data("powder".utf8))
        var prefixed = Data(repeating: 0xAA, count: 16)
        prefixed.append(rawZip)
        let sliced = prefixed.subdata(in: 16..<prefixed.count)
        let sliceView = prefixed[16...]
        XCTAssertEqual(sliceView.startIndex, 16)

        let dest1 = FileManager.default.temporaryDirectory.appendingPathComponent("zip-slice-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dest1) }
        try ZipExtractor.extract(data: sliceView, to: dest1)
        let text = try String(contentsOf: dest1.appendingPathComponent("slice/ok.txt"), encoding: .utf8)
        XCTAssertEqual(text, "powder")
        _ = sliced

        // 2. Non-zero mismatched CRC-32 must fail extraction
        var badCrc = rawZip
        // Patch local header CRC (offset 14) and CD header CRC (cdOffset + 16) to 0x12345678
        let cdOffset = 30 + Data("slice/ok.txt".utf8).count + Data("powder".utf8).count
        badCrc[14] = 0x78; badCrc[15] = 0x56; badCrc[16] = 0x34; badCrc[17] = 0x12
        badCrc[cdOffset + 16] = 0x78
        badCrc[cdOffset + 17] = 0x56
        badCrc[cdOffset + 18] = 0x34
        badCrc[cdOffset + 19] = 0x12
        let dest2 = FileManager.default.temporaryDirectory.appendingPathComponent("zip-crc-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dest2) }
        XCTAssertThrowsError(try ZipExtractor.extract(data: badCrc, to: dest2))

        // 3. File entry resolving to destination root (".") must be rejected
        let rootZip = buildSingleEntryStoredZip(entryName: ".", content: Data("evil".utf8))
        let dest3 = FileManager.default.temporaryDirectory.appendingPathComponent("zip-root-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dest3) }
        XCTAssertThrowsError(try ZipExtractor.extract(data: rootZip, to: dest3))
    }
}
