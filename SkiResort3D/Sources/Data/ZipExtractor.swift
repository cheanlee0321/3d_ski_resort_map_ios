import Foundation
import Compression

enum ZipExtractionError: Error, LocalizedError {
    case invalidArchive(String)
    case unsafeEntryPath(String)
    case unsupportedCompression(UInt16)
    case decompressionFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidArchive(let msg): return "Invalid ZIP archive: \(msg)"
        case .unsafeEntryPath(let path): return "Unsafe ZIP entry path: \(path)"
        case .unsupportedCompression(let method): return "Unsupported ZIP compression method: \(method)"
        case .decompressionFailed(let msg): return "ZIP decompression failed: \(msg)"
        }
    }
}

/// Pure Swift ZIP extractor supporting Stored (0) and Deflate (8) using Apple's Compression framework.
/// Validates every entry path against zip-slip traversal before writing to disk.
enum ZipExtractor {
    private static let eocdSignature: UInt32 = 0x06054b50
    private static let centralDirSignature: UInt32 = 0x02014b50
    private static let localHeaderSignature: UInt32 = 0x04034b50

    static func extract(archiveURL: URL, to destinationURL: URL) throws {
        let data = try Data(contentsOf: archiveURL, options: .mappedIfSafe)
        try extract(data: data, to: destinationURL)
    }

    static func extract(data input: Data, to destinationURL: URL) throws {
        let data = input.startIndex == 0 ? input : Data(input)
        let fm = FileManager.default
        try fm.createDirectory(at: destinationURL, withIntermediateDirectories: true)
        let rootURL = destinationURL.standardizedFileURL.resolvingSymlinksInPath()
        let rootPrefix = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"

        guard let eocdOffset = findEndOfCentralDirectory(in: data) else {
            throw ZipExtractionError.invalidArchive("End of central directory not found")
        }

        let totalEntries = Int(readUInt16LE(data, at: eocdOffset + 10))
        let centralDirOffset = Int(readUInt32LE(data, at: eocdOffset + 16))
        guard centralDirOffset >= 0, centralDirOffset <= data.count else {
            throw ZipExtractionError.invalidArchive("Central directory offset out of bounds")
        }

        var cursor = centralDirOffset
        for _ in 0..<totalEntries {
            guard cursor + 46 <= data.count else {
                throw ZipExtractionError.invalidArchive("Truncated central directory header")
            }
            let sig = readUInt32LE(data, at: cursor)
            guard sig == centralDirSignature else {
                throw ZipExtractionError.invalidArchive("Invalid central directory signature")
            }

            let method = readUInt16LE(data, at: cursor + 10)
            let expectedCrc = readUInt32LE(data, at: cursor + 16)
            let compressedSize = Int(readUInt32LE(data, at: cursor + 20))
            let uncompressedSize = Int(readUInt32LE(data, at: cursor + 24))
            let nameLength = Int(readUInt16LE(data, at: cursor + 28))
            let extraLength = Int(readUInt16LE(data, at: cursor + 30))
            let commentLength = Int(readUInt16LE(data, at: cursor + 32))
            let localHeaderOffset = Int(readUInt32LE(data, at: cursor + 42))

            let nameStart = cursor + 46
            guard nameStart + nameLength <= data.count else {
                throw ZipExtractionError.invalidArchive("Truncated entry filename")
            }
            let nameData = data.subdata(in: nameStart..<(nameStart + nameLength))
            guard let entryName = String(data: nameData, encoding: .utf8) else {
                throw ZipExtractionError.invalidArchive("Non-UTF8 entry filename")
            }

            cursor = nameStart + nameLength + extraLength + commentLength

            // Reject absolute paths, backslashes escaping, and parent directory traversal
            if entryName.hasPrefix("/") || entryName.hasPrefix("\\") {
                throw ZipExtractionError.unsafeEntryPath(entryName)
            }
            let normalizedName = entryName.replacingOccurrences(of: "\\", with: "/")
            let segments = normalizedName.split(separator: "/", omittingEmptySubsequences: false)
            if segments.contains("..") {
                throw ZipExtractionError.unsafeEntryPath(entryName)
            }

            let outputURL = rootURL.appendingPathComponent(normalizedName).standardizedFileURL
            let outPath = outputURL.path
            if normalizedName.hasSuffix("/") {
                guard outPath == rootURL.path || outPath.hasPrefix(rootPrefix) else {
                    throw ZipExtractionError.unsafeEntryPath(entryName)
                }
                try fm.createDirectory(at: outputURL, withIntermediateDirectories: true)
                continue
            }
            guard outPath.hasPrefix(rootPrefix) else {
                throw ZipExtractionError.unsafeEntryPath(entryName)
            }

            guard localHeaderOffset + 30 <= data.count else {
                throw ZipExtractionError.invalidArchive("Local file header out of bounds")
            }
            guard readUInt32LE(data, at: localHeaderOffset) == localHeaderSignature else {
                throw ZipExtractionError.invalidArchive("Invalid local file header signature")
            }
            let localNameLen = Int(readUInt16LE(data, at: localHeaderOffset + 26))
            let localExtraLen = Int(readUInt16LE(data, at: localHeaderOffset + 28))
            let payloadStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            let payloadEnd = payloadStart + compressedSize
            guard payloadStart >= 0, payloadEnd <= data.count else {
                throw ZipExtractionError.invalidArchive("Compressed payload out of bounds")
            }

            let payload = data.subdata(in: payloadStart..<payloadEnd)
            let fileBytes: Data
            switch method {
            case 0:
                guard payload.count == uncompressedSize else {
                    throw ZipExtractionError.decompressionFailed(entryName)
                }
                fileBytes = payload
            case 8:
                fileBytes = try inflateRawDeflate(payload, expectedSize: uncompressedSize, name: entryName)
            default:
                throw ZipExtractionError.unsupportedCompression(method)
            }
            if expectedCrc != 0 && crc32(fileBytes) != expectedCrc {
                throw ZipExtractionError.decompressionFailed("CRC mismatch for \(entryName)")
            }

            try fm.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileBytes.write(to: outputURL, options: .atomic)
        }
    }

    private static func findEndOfCentralDirectory(in data: Data) -> Int? {
        let minSize = 22
        guard data.count >= minSize else { return nil }
        let searchStart = max(0, data.count - 65_557)
        var i = data.count - minSize
        while i >= searchStart {
            if readUInt32LE(data, at: i) == eocdSignature {
                let commentLen = Int(readUInt16LE(data, at: i + 20))
                if i + 22 + commentLen == data.count {
                    return i
                }
            }
            i -= 1
        }
        return nil
    }

    private static func inflateRawDeflate(_ compressed: Data, expectedSize: Int, name: String) throws -> Data {
        if expectedSize == 0 {
            return Data()
        }
        let maxAllowedSize = 256 * 1024 * 1024
        guard expectedSize > 0, expectedSize <= maxAllowedSize else {
            throw ZipExtractionError.decompressionFailed(name)
        }
        let destinationCapacity = expectedSize + 1
        var output = Data(count: destinationCapacity)
        let decodedSize = compressed.withUnsafeBytes { srcRaw -> Int in
            output.withUnsafeMutableBytes { dstRaw -> Int in
                guard let srcPtr = srcRaw.bindMemory(to: UInt8.self).baseAddress,
                      let dstPtr = dstRaw.bindMemory(to: UInt8.self).baseAddress else {
                    return 0
                }
                return compression_decode_buffer(
                    dstPtr,
                    destinationCapacity,
                    srcPtr,
                    compressed.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard decodedSize == expectedSize else {
            throw ZipExtractionError.decompressionFailed(name)
        }
        output.removeSubrange(decodedSize..<output.count)
        return output
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask = UInt32(bitPattern: -Int32(crc & 1))
                crc = (crc >> 1) ^ (0xEDB8_8320 & mask)
            }
        }
        return ~crc
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
