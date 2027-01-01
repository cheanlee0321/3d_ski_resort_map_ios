import Foundation

private let metersPerDegLat = 110_950.0
private let metersPerDegLonEq = 111_320.0

struct HeightGrid: Equatable {
    let data: [UInt16]
    let width: Int
    let height: Int
    let minX: Double
    let maxX: Double
    let minZ: Double
    let maxZ: Double
    let scaleToMeters: Double

    init(
        data: [UInt16],
        width: Int,
        height: Int,
        minX: Double,
        maxX: Double,
        minZ: Double,
        maxZ: Double,
        scaleToMeters: Double = 0.1
    ) {
        self.data = data
        self.width = width
        self.height = height
        self.minX = minX
        self.maxX = maxX
        self.minZ = minZ
        self.maxZ = maxZ
        self.scaleToMeters = scaleToMeters
    }

    func sampleBilinear(x: Double, z: Double) -> Double? {
        guard x >= minX, x <= maxX, z >= minZ, z <= maxZ else { return nil }
        guard width >= 2, height >= 2, maxX > minX, maxZ > minZ else { return nil }

        let fx = ((x - minX) / (maxX - minX)) * Double(width - 1)
        let fz = ((z - minZ) / (maxZ - minZ)) * Double(height - 1)

        let c0 = min(max(Int(floor(fx)), 0), width - 2)
        let r0 = min(max(Int(floor(fz)), 0), height - 2)
        let tx = fx - Double(c0)
        let tz = fz - Double(r0)

        let h00 = Double(data[r0 * width + c0])
        let h10 = Double(data[r0 * width + (c0 + 1)])
        let h01 = Double(data[(r0 + 1) * width + c0])
        let h11 = Double(data[(r0 + 1) * width + (c0 + 1)])

        let top = h00 + (h10 - h00) * tx
        let bot = h01 + (h11 - h01) * tx
        return (top + (bot - top) * tz) * scaleToMeters
    }
}

/// Pure Swift port of Android's ResortDemGrid (src/core/projection.ts + src/core/heightSampler.ts).
final class ResortDemGrid {
    let resortId: String
    let originLat: Double
    let originLon: Double
    let near: HeightGrid
    let far: HeightGrid?
    private let metersPerDegLon: Double

    init(resortId: String, originLat: Double, originLon: Double, near: HeightGrid, far: HeightGrid? = nil) {
        self.resortId = resortId
        self.originLat = originLat
        self.originLon = originLon
        self.near = near
        self.far = far
        self.metersPerDegLon = metersPerDegLonEq * cos(originLat * .pi / 180.0)
    }

    func latLonToWorld(lat: Double, lon: Double) -> (x: Double, z: Double) {
        let x = (lon - originLon) * metersPerDegLon
        let z = (originLat - lat) * metersPerDegLat
        return (x, z)
    }

    func isInsideNear(lat: Double, lon: Double) -> Bool {
        let world = latLonToWorld(lat: lat, lon: lon)
        return world.x >= near.minX && world.x <= near.maxX && world.z >= near.minZ && world.z <= near.maxZ
    }

    func sampleElevationMeters(lat: Double, lon: Double) -> Double? {
        let world = latLonToWorld(lat: lat, lon: lon)
        if let ele = near.sampleBilinear(x: world.x, z: world.z) {
            return ele
        }
        if let farEle = far?.sampleBilinear(x: world.x, z: world.z) {
            return farEle
        }
        return nil
    }

    static func parseUint16LittleEndian(
        data: Data,
        width: Int,
        height: Int,
        radiusMeters: Double,
        scaleToMeters: Double = 0.1
    ) -> HeightGrid? {
        guard width >= 2, height >= 2 else { return nil }
        guard radiusMeters.isFinite, radiusMeters > 0.0, scaleToMeters.isFinite else { return nil }
        let expected = width * height * 2
        guard expected > 0, data.count == expected else { return nil }

        var values = [UInt16](repeating: 0, count: width * height)
        data.withUnsafeBytes { rawBuf in
            let bytes = rawBuf.bindMemory(to: UInt8.self)
            for i in 0..<(width * height) {
                let lo = UInt16(bytes[i * 2])
                let hi = UInt16(bytes[i * 2 + 1])
                values[i] = lo | (hi << 8)
            }
        }
        return HeightGrid(
            data: values,
            width: width,
            height: height,
            minX: -radiusMeters,
            maxX: radiusMeters,
            minZ: -radiusMeters,
            maxZ: radiusMeters,
            scaleToMeters: scaleToMeters
        )
    }

    static func load(resortId: String, repository: PackRepository) -> ResortDemGrid? {
        guard let manifestData = repository.readPackAsset(resortId: resortId, relativePath: "manifest.json"),
              let json = try? JSONSerialization.jsonObject(with: manifestData) as? [String: Any] else {
            return nil
        }

        let originDict = json["origin"] as? [String: Any]
        guard let originLat = (originDict?["lat"] as? NSNumber)?.doubleValue ?? (json["originLat"] as? NSNumber)?.doubleValue,
              let originLon = (originDict?["lon"] as? NSNumber)?.doubleValue ?? (json["originLon"] as? NSNumber)?.doubleValue else {
            return nil
        }

        func loadGrid(section: [String: Any]?, defaultFile: String, urlKey: String, defaultRadius: Double) -> HeightGrid? {
            guard let section else { return nil }
            let file = (section[urlKey] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedFile = (file?.isEmpty == false ? file! : defaultFile)
            let width = (section["width"] as? NSNumber)?.intValue ?? (section["size"] as? NSNumber)?.intValue ?? 513
            let height = (section["height"] as? NSNumber)?.intValue ?? width
            let radius = (section["radius"] as? NSNumber)?.doubleValue ?? (section["halfSize"] as? NSNumber)?.doubleValue ?? defaultRadius
            let scale = (section["scale"] as? NSNumber)?.doubleValue ?? 0.1
            guard width >= 2, height >= 2, radius > 0,
                  let binData = repository.readPackAsset(resortId: resortId, relativePath: resolvedFile) else {
                return nil
            }
            return parseUint16LittleEndian(data: binData, width: width, height: height, radiusMeters: radius, scaleToMeters: scale)
        }

        let terrain = json["terrain"] as? [String: Any]
        let nearSection = (terrain?["heightmap"] as? [String: Any]) ?? (json["near"] as? [String: Any])
        let farSection = (terrain?["backdrop"] as? [String: Any]) ?? (json["far"] as? [String: Any])

        guard let nearGrid = loadGrid(section: nearSection, defaultFile: "near.bin", urlKey: "url", defaultRadius: 4096.0) else {
            return nil
        }
        let farGrid = loadGrid(section: farSection, defaultFile: "far.bin", urlKey: "heightmapUrl", defaultRadius: 32000.0)
        return ResortDemGrid(resortId: resortId, originLat: originLat, originLon: originLon, near: nearGrid, far: farGrid)
    }
}
