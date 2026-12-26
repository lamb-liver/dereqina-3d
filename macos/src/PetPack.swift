import AppKit
import ImageIO
import CryptoKit
import zlib

struct PackClipSpec: Codable {
    let id: String
    let file: String
    let frames: Int
    let fps: Double
    let loop: Bool
    let seated: Bool
    let angle: Double
    let width: Int
    let height: Int
    let maskWidth: Int
    let maskHeight: Int
    let maskFile: String
    let frameFiles: [String]
}

struct HitZones: Codable {
    var standHeadY = 0.765
    var seatHeadY = 0.57
    var standShoeY = 0.28
    var seatShoeY = 0.30
    var shoulderY = 0.42
    var shoulderX = 0.089
    // Missing keys keep the old head band. Both values must sit above the head line.
    var standBeretY: Double? = nil
    var seatBeretY: Double? = nil

    var hasBeret: Bool {
        guard let stand = standBeretY, let seat = seatBeretY else { return false }
        return stand > standHeadY && stand < 0.95 && seat > seatHeadY && seat < 0.95
    }
}

struct CharacterManifest: Codable {
    var id: String = "dereqina"
    var label: String = "德蕾琪娜"
    var name: String?
    var version: String?
    var hitZones: HitZones?
}

struct CharacterZone {
    var name: String
    var standMinY = 0.0, standMaxY = 1.0
    var seatMinY = 0.0, seatMaxY = 1.0
    var minX = 0.0, maxX = 1.0
    var action = "click"
    var dialogue = ""
}

func matchCharacterZone(x: CGFloat, y: CGFloat, seated: Bool, zones: [CharacterZone]) -> CharacterZone? {
    zones.first { zone in
        let y0 = seated ? zone.seatMinY : zone.standMinY
        let y1 = seated ? zone.seatMaxY : zone.standMaxY
        return y + 1e-12 >= y0 && y - 1e-12 <= y1 && x + 1e-12 >= zone.minX && x - 1e-12 <= zone.maxX
    }
}

struct PackManifest: Codable {
    let schema: String
    let label: String
    let physicsMode: String
    let fps: Double
    let canonicalPt: Int
    let sizesPt: [Int]
    let frameWidth: Int
    let frameHeight: Int
    let maskWidth: Int
    let maskHeight: Int
    let alphaThreshold: UInt8
    let footYFrac: Double
    let seatYFrac: Double
    let sitXFrac: Double
    let clips: [PackClipSpec]
}

final class LoadedClip {
    let spec: PackClipSpec
    let images: [NSImage]
    let mask: Data
    init(spec: PackClipSpec, images: [NSImage], mask: Data) {
        self.spec = spec; self.images = images; self.mask = mask
    }
    func opaque(frame: Int, normX: CGFloat, normYFromBottom: CGFloat, flippedX: Bool, threshold: UInt8) -> Bool {
        guard !images.isEmpty else { return false }
        let f = max(0, min(spec.frames - 1, frame))
        let mx = flippedX ? (1.0 - normX) : normX
        let x = max(0, min(spec.maskWidth - 1, Int(mx * CGFloat(spec.maskWidth))))
        let y = max(0, min(spec.maskHeight - 1, spec.maskHeight - 1 - Int(normYFromBottom * CGFloat(spec.maskHeight))))
        let offset = (f * spec.maskHeight + y) * spec.maskWidth + x
        guard offset >= 0 && offset < mask.count else { return false }
        return mask[offset] > threshold
    }
}

struct PackIssue: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// Preserve compressed input bytes, not decoded frames. A removed or replaced folder
// cannot change this playback session or mix its images with another pack's masks.
private struct ClipSnapshot {
    let spec: PackClipSpec
    let frames: [Data]
    let compressedMask: Data
    let cropped: [Int]

    func decode() throws -> LoadedClip {
        let mask = try Self.inflateMask(compressedMask, spec)
        let images = try frames.map { data -> NSImage in
            guard let image = NSImage(data: data) else { throw PackIssue("無法解碼 PNG 影格") }
            return image
        }
        return LoadedClip(spec: spec, images: images, mask: mask)
    }

    static func inflateMask(_ data: Data, _ s: PackClipSpec) throws -> Data {
        let count = s.frames * s.maskWidth * s.maskHeight
        var buffer = Data(count: count + 1)
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
            else { throw PackIssue("無法初始化遮罩解碼器") }
        defer { inflateEnd(&stream) }
        let status = data.withUnsafeBytes { (input: UnsafeRawBufferPointer) in
            buffer.withUnsafeMutableBytes { (output: UnsafeMutableRawBufferPointer) in
                stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: UInt8.self).baseAddress)
                stream.avail_in = uInt(input.count)
                stream.next_out = output.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = uInt(output.count)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END, stream.total_out == count, stream.avail_in == 0
            else { throw PackIssue("遮罩損壞或長度不符") }
        buffer.removeLast()
        return buffer
    }
}

// Report relative pack paths without exposing absolute paths or system errors.
enum PackFile: String {
    case manifest = "manifest.json", extras = "內建互動清單", frame = "PNG 影格", mask = "壓縮遮罩"

    var limit: Int {
        switch self {
        case .manifest: return 2_000_000
        case .extras: return 200_000
        case .frame: return 8_000_000
        case .mask: return 20_000_000
        }
    }
}

struct PackBudget {
    private var bytesLeft = 192 * 1024 * 1024
    private var pixelsLeft = 300_000_000

    mutating func reserve(bytes: Int, for file: PackFile) throws {
        guard bytes > 0 else { throw PackIssue("\(file.rawValue) 是空檔案") }
        guard bytes <= file.limit else { throw PackIssue("\(file.rawValue) 超過 \(file.limit) 位元組") }
        guard bytes <= bytesLeft else { throw PackIssue("影格包檔案總量超過 192 MiB") }
        bytesLeft -= bytes
    }

    mutating func reserve(pixels: Int, maskPixels: Int) throws {
        guard pixels <= 48_000_000 else { throw PackIssue("單段影像超過 4,800 萬像素") }
        guard maskPixels <= 16_000_000 else { throw PackIssue("單段遮罩超過 1,600 萬像素") }
        guard pixels <= pixelsLeft else { throw PackIssue("影格包影像總量超過 3 億像素") }
        pixelsLeft -= pixels
    }
}

private final class PackReader {
    let root: URL
    private let lock = NSLock()
    init(root: URL) { self.root = root }
    private var budget = PackBudget()

    func validateAll(_ specs: [PackClipSpec], manifest: PackManifest) throws -> [String: ClipSnapshot] {
        let jobs = specs.sorted { $0.frames > $1.frames }
        var index = 0
        var results = [String: ClipSnapshot]()
        var failure: Error?
        func next() -> PackClipSpec? {
            lock.lock(); defer { lock.unlock() }
            guard failure == nil, index < jobs.count else { return nil }
            defer { index += 1 }
            return jobs[index]
        }
        // Bound simultaneous inflation and image decoding, including on larger Macs.
        DispatchQueue.concurrentPerform(iterations: min(4, jobs.count)) { _ in
            while let spec = next() {
                do {
                    let value = try autoreleasepool { try validate(spec, manifest: manifest) }
                    lock.lock(); results[spec.id] = value; lock.unlock()
                } catch {
                    lock.lock(); if failure == nil { failure = error }; lock.unlock()
                }
            }
        }
        if let failure { throw failure }
        return results
    }

    func read(_ rel: String, as kind: PackFile) throws -> Data {
        guard Polish.packPathSafe(rel), !rel.hasPrefix("/") else { throw PackIssue("檔案路徑必須相對於影格包") }
        let url = root.appendingPathComponent(rel).resolvingSymlinksInPath().standardizedFileURL
        guard url.path.hasPrefix(root.path + "/") else { throw PackIssue("檔案必須位於影格包內") }
        let unavailable = PackIssue("\(kind.rawValue) 缺少或無法讀取 · \(rel)")
        // Check and read the same open file. Never read past the reserved size plus one byte.
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw unavailable }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw unavailable }
        let size = Int(info.st_size)
        try lock.withLock { try budget.reserve(bytes: size, for: kind) }
        guard let bytes = try? file.read(upToCount: size + 1), bytes.count == size else { throw unavailable }
        return bytes
    }

    func validate(_ s: PackClipSpec, manifest m: PackManifest) throws -> ClipSnapshot {
        guard (1...600).contains(s.frames), s.frames == s.frameFiles.count,
              (1...120).contains(s.fps), s.width == m.frameWidth, s.height == m.frameHeight,
              s.maskWidth == m.maskWidth, s.maskHeight == m.maskHeight else {
            throw PackIssue("影格數、尺寸或播放速率有誤")
        }
        try lock.withLock {
            try budget.reserve(pixels: s.width * s.height * s.frames, maskPixels: s.maskWidth * s.maskHeight * s.frames)
        }
        let compressed = try read(s.maskFile, as: .mask)
        let mask = try ClipSnapshot.inflateMask(compressed, s)
        var frames: [Data] = [], cropped: [Int] = []
        for (i, rel) in s.frameFiles.enumerated() {
            let bytes = try read(rel, as: .frame)
            try autoreleasepool {
                // Reject an inconsistent IHDR before handing the image to ImageIO.
                guard bytes.count >= 45,
                      bytes.starts(with: [137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82]),
                      bytes[16..<20].reduce(0, { ($0 << 8) | Int($1) }) == s.width,
                      bytes[20..<24].reduce(0, { ($0 << 8) | Int($1) }) == s.height,
                      bytes.suffix(12).elementsEqual([0,0,0,0,73,69,78,68,174,66,96,130]),
                      let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                      CGImageSourceGetCount(source) == 1,
                      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      props[kCGImagePropertyPixelWidth] as? Int == s.width,
                      props[kCGImagePropertyPixelHeight] as? Int == s.height,
                      let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
                      image.width == s.width, image.height == s.height,
                      CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
                    else { throw PackIssue("PNG 損壞或尺寸不符 · " + rel) }
                let start = i * s.maskWidth * s.maskHeight
                let plane = mask[start..<(start + s.maskWidth * s.maskHeight)]
                guard plane.contains(where: { $0 > m.alphaThreshold }) else {
                    throw PackIssue("遮罩全透明 第 \(i + 1) 格")
                }
                if s.id == "stretch" {
                    guard let row = image.cropping(to: CGRect(x: 0, y: 0, width: s.width, height: 1)),
                          let ctx = CGContext(data: nil, width: s.width, height: 1, bitsPerComponent: 8,
                                              bytesPerRow: s.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                          let ptr = ctx.data else { throw PackIssue("無法檢查上緣") }
                    ctx.clear(CGRect(x: 0, y: 0, width: s.width, height: 1))
                    ctx.draw(row, in: CGRect(x: 0, y: 0, width: s.width, height: 1))
                    let alpha = UnsafeBufferPointer(start: ptr.assumingMemoryBound(to: UInt8.self), count: s.width * 4)
                    if stride(from: 3, to: alpha.count, by: 4).contains(where: { alpha[$0] > m.alphaThreshold }) ||
                        plane.prefix(s.maskWidth).contains(where: { $0 > m.alphaThreshold }) { cropped.append(i) }
                }
            }
            frames.append(bytes)
        }
        return ClipSnapshot(spec: s, frames: frames, compressedMask: compressed, cropped: cropped)
    }
}

final class PetPack {
    let rootURL: URL
    let manifest: PackManifest
    let characterId: String
    let characterName: String
    let characterVersion: String
    let hitZones: HitZones
    let characterZones: [CharacterZone]
    let packDialogue: String
    let dialogueWarning: String
    // An uninterrupted round trip needs idle plus three clips per direction.
    // Custom packs and unrelated animation combinations keep the six-clip limit.
    static let gaitSet: Set<String> = ["idle","start","walk","stop","rightstart","rightwalk","rightstop"]
    private static let usualLimit = 6
    var maxCachedClips: Int { hasPoses ? Self.gaitSet.count : Self.usualLimit }

    func frameData(_ id: String, at index: Int) -> Data? {
        guard let frames = snapshots[id]?.frames, frames.indices.contains(index) else { return nil }
        return frames[index]
    }

    private let snapshots: [String: ClipSnapshot]
    private let lock = NSCondition()
    private let idle: LoadedClip
    private let prefetchQueue = DispatchQueue(label: "local.dereqina.pet3d.prefetch", qos: .utility)
    private var cache = [String: LoadedClip]()
    private var lruOrder = [String]()
    private var pinnedIDs: Set<String> = ["idle"]
    private var failed = Set<String>()
    private(set) var hasPoses=false
    private(set) var externalGrab = false
    private(set) var builtInPoses = false
    var specCount: Int { snapshots.count }
    var hasRightGait: Bool { hasClip("rightstart") && hasClip("rightwalk") && hasClip("rightstop") }
    var hasDragWind: Bool { snapshots["wind"]?.spec.frames == 240 }
    func hasClip(_ id: String) -> Bool { snapshots[id] != nil }
    var croppedFrames: [Int] { snapshots["stretch"]?.cropped ?? [] }
    // Only the existing clip is played. Keep one frame of clearance before contact.
    var stretchLimit: Int? { croppedFrames.first.map { $0 - 2 } }
    var stretchEnabled: Bool { (stretchLimit ?? 6) >= 6 }
    var stretchNote: String {
        guard let first = croppedFrames.first, let last = croppedFrames.last else { return "" }
        let mode = stretchEnabled ? "僅往返播放完整前段" : "已暫停播放"
        return "伸懶腰第 \(first)–\(last) 格有 \(croppedFrames.count) 格觸頂，\(mode)。"
    }
    var cachedClipCount: Int {
        lock.lock(); defer { lock.unlock() }
        return cache.count
    }

    private static func characterMetadata(at root: URL) -> [String:Any]? {
        let file = root.appendingPathComponent("character.json")
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? 0) <= 20000,
              let bytes = try? Data(contentsOf: file), bytes.count <= 20000 else { return nil }
        return try? JSONSerialization.jsonObject(with: bytes) as? [String:Any]
    }

    static func catalogInfo(at url: URL) -> (id: String?, name: String, version: String)? {
        let root = url.resolvingSymlinksInPath().standardizedFileURL
        let reader = PackReader(root: root)
        guard let data = try? reader.read("manifest.json", as: .manifest),
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              manifest["schema"] as? String == "dereqina-3d-pack-v1" else { return nil }
        guard let meta = characterMetadata(at: root) else { return (nil, "", "") }
        let name = meta["name"] as? String ?? ""
        let id: String? = meta["id"] == nil ? nil : (meta["id"] as? String ?? "")
        let legacy = id == "dereqina" && meta["hitZones"] is [String:Any] && meta["zones"] == nil
        return (legacy ? nil : id, name.isEmpty ? (meta["label"] as? String ?? "") : name, meta["version"] as? String ?? "")
    }

    init(rootURL: URL) throws {
        self.rootURL = rootURL
        guard !rootURL.path.isEmpty, !rootURL.path.contains("\0") else { throw PackIssue("路徑不合法") }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: rootURL.path, isDirectory: &isDir), isDir.boolValue else {
            throw PackIssue("找不到影格包資料夾")
        }
        let reader = PackReader(root: rootURL.resolvingSymlinksInPath().standardizedFileURL)
        let data = try reader.read("manifest.json", as: .manifest)
        guard let m = try? JSONDecoder().decode(PackManifest.self, from: data),
              m.schema == "dereqina-3d-pack-v1", (1...120).contains(m.fps),
              (1...2048).contains(m.frameWidth), (1...2048).contains(m.frameHeight),
              (1...m.frameWidth).contains(m.maskWidth), (1...m.frameHeight).contains(m.maskHeight),
              (0...1).contains(m.footYFrac), (0...0.88).contains(m.seatYFrac),
              (0...1).contains(m.sitXFrac), m.alphaThreshold < 255
            else { throw PackIssue("manifest.json 格式、版本、尺寸、錨點或播放速率有誤") }
        guard m.clips.count <= 64 else { throw PackIssue("基礎清單超過 64 段動作") }
        manifest = m
        var parsedZones: [CharacterZone] = []
        var parsedName = "德蕾琪娜"
        var parsedVersion = ""
        if let object = Self.characterMetadata(at: rootURL) {
            let decodedId = object["id"] as? String ?? ""
            characterId = decodedId.isEmpty ? "dereqina" : decodedId
            var zones = HitZones()
            if let raw = object["hitZones"] as? [String: Any] {
                func take(_ key: String, _ fallback: Double) -> Double {
                    let value = (raw[key] as? NSNumber)?.doubleValue ?? fallback
                    return (value > 0.05 && value < 0.95) ? value : fallback
                }
                zones.standHeadY = take("standHeadY", zones.standHeadY)
                zones.seatHeadY = take("seatHeadY", zones.seatHeadY)
                zones.standShoeY = take("standShoeY", zones.standShoeY)
                zones.seatShoeY = take("seatShoeY", zones.seatShoeY)
                zones.shoulderY = take("shoulderY", zones.shoulderY)
                zones.shoulderX = take("shoulderX", zones.shoulderX)
                if raw["standBeretY"] != nil && raw["seatBeretY"] != nil {
                    zones.standBeretY = take("standBeretY", 0)
                    zones.seatBeretY = take("seatBeretY", 0)
                    if !zones.hasBeret {
                        zones.standBeretY = nil
                        zones.seatBeretY = nil
                    }
                }
            }
            if let name = (object["name"] as? String).flatMap({ $0.isEmpty ? nil : $0 })
                ?? (object["label"] as? String).flatMap({ $0.isEmpty ? nil : $0 }) {
                parsedName = name
            } else if characterId != "dereqina" {
                parsedName = characterId
            }
            parsedVersion = object["version"] as? String ?? ""
                if let rawZones = object["zones"] as? [[String: Any]] {
                    for item in rawZones {
                        guard let name = item["name"] as? String, !name.isEmpty else { continue }
                        func bound(_ key: String, _ fallback: Double) -> Double {
                            let value = (item[key] as? NSNumber)?.doubleValue ?? fallback
                            return (0...1).contains(value) ? value : fallback
                        }
                        var zone = CharacterZone(name: name)
                        zone.standMinY = bound("standMinY", (item["standY"] as? NSNumber)?.doubleValue ?? 0)
                        zone.standMaxY = bound("standMaxY", 1)
                        zone.seatMinY = bound("seatMinY", (item["seatY"] as? NSNumber)?.doubleValue ?? 0)
                        zone.seatMaxY = bound("seatMaxY", 1)
                        zone.minX = bound("minX", 0)
                        zone.maxX = bound("maxX", 1)
                        zone.action = item["action"] as? String ?? "click"
                        zone.dialogue = item["dialogue"] as? String ?? name
                        if zone.standMinY > zone.standMaxY { swap(&zone.standMinY, &zone.standMaxY) }
                        if zone.seatMinY > zone.seatMaxY { swap(&zone.seatMinY, &zone.seatMaxY) }
                        parsedZones.append(zone)
                    }
                    if let head = parsedZones.first(where: { $0.name == "head" }) {
                        zones.standHeadY = head.standMinY
                        zones.seatHeadY = head.seatMinY
                    }
                    if let beret = parsedZones.first(where: { $0.name == "beret" }) {
                        zones.standBeretY = beret.standMinY
                        zones.seatBeretY = beret.seatMinY
                    }
                    if let shoe = parsedZones.first(where: { $0.name == "leftShoe" }) {
                        zones.standShoeY = shoe.standMaxY
                        zones.seatShoeY = shoe.seatMaxY
                    }
                    if let shoulder = parsedZones.first(where: { $0.name == "shoulder" }) {
                        zones.shoulderY = shoulder.standMinY
                    }
                }
            hitZones = zones
        } else {
            characterId = "dereqina"
            hitZones = HitZones()
        }
        characterName = parsedName
        characterVersion = parsedVersion
        characterZones = parsedZones
        let file = rootURL.appendingPathComponent("dialogue.json")
        packDialogue = Self.loadPackDialogue(file)
        dialogueWarning = packDialogue.isEmpty && FileManager.default.fileExists(atPath: file.path)
            ? "dialogue.json 無法讀取或沒有有效台詞" : ""
        var ids = Set<String>()
        for s in m.clips {
            guard !s.id.isEmpty, ids.insert(s.id).inserted else { throw PackIssue("片段名稱重複或空白") }
            if ["sit","rise","start","stop"].contains(s.id) && s.loop { throw PackIssue("過渡片段不可循環") }
        }
        let required: Set<String> = ["idle","walk","start","stop","sit","perch","rise","greeting","tuck","drowsy","look","stretch"]
        let missing = required.subtracting(ids).sorted()
        guard missing.isEmpty else { throw PackIssue("缺少片段 · " + missing.joined(separator: "、")) }
        var checked = try reader.validateAll(m.clips, manifest: m)
        // Only mix poses rendered against this exact base manifest. Alternate
        // packs keep their own appearance and the original gesture set.
        let key = SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
        if key == "1a90fe627dd028e0fa062be83a3400f8ae04bcd5c8799b110595fa13c58dd16b",
           let resources = PetRuntime.resources {
            let reader = PackReader(root:resources.appendingPathComponent("Extras").resolvingSymlinksInPath().standardizedFileURL)
            let extra = try JSONDecoder().decode(PackManifest.self,from:reader.read("manifest.json", as: .extras))
            hasPoses = true
            builtInPoses = rootURL.resolvingSymlinksInPath().standardizedFileURL.path ==
                resources.appendingPathComponent("pack").resolvingSymlinksInPath().standardizedFileURL.path
            let counts = ["gaze":90,"wriggle":24,"nuzzle":32,"breath":90,
                          "start":24,"stop":18,"rightstart":24,"rightwalk":18,
                          "rightstop":18,"settle":9,"flight":18,
                          "swing":75,"seatpat":24,"boot":30,"leftboot":30,"wind":240,
                          "stretch":69,"greeting":60]
            // New idle clips are optional so an older Extras folder still loads.
            let optional = ["tilt":36,"seattilt":36,"twirl":48]
            let ids = extra.clips.map(\.id)
            guard Set(ids).count == ids.count else { throw PackIssue("缺少互動動作") }
            let byId = Dictionary(uniqueKeysWithValues: extra.clips.map { ($0.id, $0) })
            for (id, frames) in counts {
                guard let spec = byId[id], spec.frames == frames else { throw PackIssue(byId[id] == nil ? "缺少互動動作" : "互動影格數錯誤") }
            }
            let required = extra.clips.filter { counts[$0.id] != nil }
            let poses = try reader.validateAll(required, manifest: m)
            checked.merge(poses) { _, pose in pose }
            for spec in extra.clips {
                guard let frames = optional[spec.id], spec.frames == frames else { continue }
                if let pose = try? reader.validateAll([spec], manifest: m)[spec.id] {
                    checked[spec.id] = pose
                }
            }

            // Existing installations may have selected the original pack. Only upgrade
            // the exact shipped clip in memory; keep custom and damaged packs independent.
            if let old = checked["stretch"], !old.cropped.isEmpty {
                var digest = SHA256()
                for bytes in old.frames { digest.update(data: bytes) }
                digest.update(data: old.compressedMask)
                if digest.finalize().map({ String(format:"%02x",$0) }).joined() == "bba97238a525e3e0b35222dabf7fd2e510e25a4cf6e871edb5cf895351b5fc41" {
                    let builtin = PackReader(root: resources.appendingPathComponent("pack").resolvingSymlinksInPath().standardizedFileURL)
                    if let fixed = try? builtin.validate(old.spec, manifest: m), fixed.cropped.isEmpty {
                        checked["stretch"] = fixed
                    }
                }
            }
        }
        if !hasPoses {
            let extraRoot = rootURL.appendingPathComponent("Extras")
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: extraRoot.path, isDirectory: &isDir), isDir.boolValue,
               let extraData = try? Data(contentsOf: extraRoot.appendingPathComponent("manifest.json")),
               let extra = try? JSONDecoder().decode(PackManifest.self, from: extraData), extra.clips.count <= 64 {
                let extraReader = PackReader(root: extraRoot.resolvingSymlinksInPath().standardizedFileURL)
                if let poses = try? extraReader.validateAll(extra.clips.filter { checked[$0.id] == nil }, manifest: m) {
                    checked.merge(poses) { current, _ in current }
                    externalGrab = checked["wriggle"] != nil
                    hasPoses = externalGrab || checked["nuzzle"] != nil
                }
            }
        }
        snapshots = checked
        idle = try checked["idle"]!.decode()
        cache["idle"] = idle
        lruOrder = ["idle"]
    }

    private func touchLocked(_ id: String) {
        if let idx = lruOrder.firstIndex(of: id) { lruOrder.remove(at: idx) }
        lruOrder.append(id)
    }

    private func evictIfNeededLocked() {
        while cache.count > Self.usualLimit {
            if hasPoses && cache.count == Self.gaitSet.count && cache.keys.allSatisfy(Self.gaitSet.contains) {
                break
            }
            guard let victim = lruOrder.first(where: { !pinnedIDs.contains($0) }) else { break }
            cache.removeValue(forKey: victim)
            if let idx = lruOrder.firstIndex(of: victim) { lruOrder.remove(at: idx) }
        }
    }

    func setActiveClip(_ id: String) {
        lock.lock()
        pinnedIDs = ["idle", id]
        evictIfNeededLocked()
        lock.unlock()
    }

    // Each clip has at most one producer. A cold prefetch does not block a hit
    // for a different clip or the playback timer.
    private var loading = Set<String>()
    private var scheduled = Set<String>()
    private var generation = 0

    func clip(_ id: String) -> LoadedClip {
        fetch(id, background: nil)
    }

    private func fetch(_ id: String, background: Int?) -> LoadedClip {
        lock.lock()
        if let ticket = background {
            guard ticket == generation else { lock.unlock(); return idle }
            scheduled.remove(id)
            if loading.contains(id) { lock.unlock(); return idle }
        } else {
            while loading.contains(id) { lock.wait() }
        }
        if let hit = cache[id] {
            if lruOrder.last != id { touchLocked(id) }
            lock.unlock()
            return hit
        }
        guard !failed.contains(id), let item = snapshots[id] else {
            lock.unlock()
            return idle
        }
        loading.insert(id)
        lock.unlock()
        let decoded = autoreleasepool { try? item.decode() }
        lock.lock()
        defer { loading.remove(id); lock.broadcast(); lock.unlock() }
        guard let decoded else { failed.insert(id); return idle }
        if background == nil || background == generation || pinnedIDs.contains(id) {
            cache[id] = decoded
            touchLocked(id)
            evictIfNeededLocked()
        }
        return decoded
    }

    static func loadPackDialogue(_ url: URL) -> String {
        guard let info = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? 0) <= 65536,
              let data = try? Data(contentsOf: url), data.count <= 65536,
              let object = try? JSONSerialization.jsonObject(with: data) else { return "" }
        var rows: [String] = []
        func append(_ event: String, _ period: String, _ text: String) {
            guard !event.isEmpty, !text.isEmpty, text.utf8.count <= 96,
                  ["*", "morning", "day", "evening", "night"].contains(period),
                  !text.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else { return }
            rows.append("\(event)|\(period)|\(text)")
        }
        func take(_ node: Any, event: String = "general") {
            if let lines = node as? [Any] {
                for item in lines {
                    if let text = item as? String { append(event, "*", text) }
                    else if let row = item as? [String: Any] {
                        append(row["event"] as? String ?? event, row["period"] as? String ?? "*", row["text"] as? String ?? "")
                    }
                }
            }
        }
        if let array = object as? [Any] { take(array) }
        else if let dict = object as? [String: Any] {
            if let lines = dict["lines"] { take(lines) }
            for (key, value) in dict where key != "lines" { take(value, event: key) }
        }
        return rows.joined(separator: "\n")
    }

    func prefetch(_ id: String) {
        lock.lock()
        let enqueue = snapshots[id] != nil && cache[id] == nil && !failed.contains(id)
            && !loading.contains(id) && scheduled.insert(id).inserted
        let ticket = generation
        lock.unlock()
        if enqueue { prefetchQueue.async { [weak self] in _ = self?.fetch(id, background: ticket) } }
    }

    func trimCache() {
        lock.lock()
        generation &+= 1
        scheduled.removeAll()
        lruOrder.removeAll { !pinnedIDs.contains($0) }
        cache = cache.filter { pinnedIDs.contains($0.key) }
        lock.unlock()
    }
}
