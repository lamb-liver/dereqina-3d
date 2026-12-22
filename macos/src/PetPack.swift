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
        let images = try frames.enumerated().map { index, data -> NSImage in
            guard let image = NSImage(data: data) else { throw PackIssue(spec.frameFiles[index]) }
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
            else { throw PackIssue("遮罩損壞或長度不符 · \(s.maskFile)") }
        buffer.removeLast()
        return buffer
    }
}

private final class PackReader {
    let root: URL
    private let lock = NSLock()
    init(root: URL) { self.root = root }
    private var remaining = 192 * 1024 * 1024
    private var pixels = 0
    // All workers draw from one budget, including the manifest and masks.
    private func reserve(bytes: Int = 0, pixels count: Int = 0) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard bytes <= remaining, pixels + count <= 300_000_000 else { return false }
        remaining -= bytes
        pixels += count
        return true
    }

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

    func read(_ rel: String, limit: Int) throws -> Data {
        guard Polish.packPathSafe(rel), !rel.hasPrefix("/"), !rel.contains("\u{0}"),
              !rel.split(separator: "/").contains("..") else { throw PackIssue("路徑不合法 · \(rel)") }
        let url = root.appendingPathComponent(rel).resolvingSymlinksInPath().standardizedFileURL
        guard url.path.hasPrefix(root.path + "/"),
              let props = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              props.isRegularFile == true, let size = props.fileSize, size > 0, size <= limit, reserve(bytes: size),
              let bytes = try? Data(contentsOf: url, options: .uncached), bytes.count == size
            else { throw PackIssue("缺少檔案、無法讀取或超出容量 · \(rel)") }
        return bytes
    }

    func validate(_ s: PackClipSpec, manifest m: PackManifest) throws -> ClipSnapshot {
        guard (1...600).contains(s.frames), s.frames == s.frameFiles.count,
              (1...120).contains(s.fps), s.width == m.frameWidth, s.height == m.frameHeight,
              s.maskWidth == m.maskWidth, s.maskHeight == m.maskHeight else {
            throw PackIssue("影格數、尺寸或播放速率有誤 · \(s.id)")
        }
        guard reserve(pixels: s.width * s.height * s.frames), s.width * s.height * s.frames <= 48_000_000,
              s.maskWidth * s.maskHeight * s.frames <= 16_000_000 else {
            throw PackIssue("片段超出解碼上限 · \(s.id)")
        }
        let compressed = try read(s.maskFile, limit: 20_000_000)
        let mask = try ClipSnapshot.inflateMask(compressed, s)
        var frames: [Data] = [], cropped: [Int] = []
        for (i, rel) in s.frameFiles.enumerated() {
            let bytes = try read(rel, limit: 8_000_000)
            try autoreleasepool {
                guard bytes.starts(with: [137,80,78,71,13,10,26,10]),
                      bytes.suffix(12).elementsEqual([0,0,0,0,73,69,78,68,174,66,96,130]),
                      let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                      CGImageSourceGetCount(source) == 1,
                      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      props[kCGImagePropertyPixelWidth] as? Int == s.width,
                      props[kCGImagePropertyPixelHeight] as? Int == s.height,
                      let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
                      CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
                    else { throw PackIssue("PNG 損壞或尺寸不符 · \(rel)") }
                let start = i * s.maskWidth * s.maskHeight
                let plane = mask[start..<(start + s.maskWidth * s.maskHeight)]
                guard plane.contains(where: { $0 > m.alphaThreshold }) else {
                    throw PackIssue("遮罩全透明 · \(s.id) 第 \(i) 格")
                }
                if s.id == "stretch" {
                    guard let row = image.cropping(to: CGRect(x: 0, y: 0, width: s.width, height: 1)),
                          let ctx = CGContext(data: nil, width: s.width, height: 1, bitsPerComponent: 8,
                                              bytesPerRow: s.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                          let ptr = ctx.data else { throw PackIssue("無法檢查上緣 · \(rel)") }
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
    var specCount: Int { snapshots.count }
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

    init(rootURL: URL) throws {
        self.rootURL = rootURL
        guard !rootURL.path.isEmpty, !rootURL.path.contains("\0") else { throw PackIssue("路徑不合法") }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: rootURL.path, isDirectory: &isDir), isDir.boolValue else {
            throw PackIssue("找不到影格包資料夾")
        }
        let reader = PackReader(root: rootURL.resolvingSymlinksInPath().standardizedFileURL)
        let data = try reader.read("manifest.json", limit: 2_000_000)
        guard let m = try? JSONDecoder().decode(PackManifest.self, from: data),
              m.schema == "dereqina-3d-pack-v1", (1...120).contains(m.fps),
              (1...2048).contains(m.frameWidth), (1...2048).contains(m.frameHeight),
              (1...m.frameWidth).contains(m.maskWidth), (1...m.frameHeight).contains(m.maskHeight),
              m.frameWidth * 13 == m.frameHeight * 12,
              (0...1).contains(m.footYFrac), (0...0.88).contains(m.seatYFrac),
              (0...1).contains(m.sitXFrac), m.alphaThreshold < 255, m.clips.count <= 64
            else { throw PackIssue("manifest.json 格式、版本、尺寸、錨點或播放速率有誤") }
        manifest = m
        var ids = Set<String>()
        for s in m.clips {
            guard !s.id.isEmpty, ids.insert(s.id).inserted else { throw PackIssue("片段名稱重複或空白 · \(s.id)") }
            if ["sit","rise","start","stop"].contains(s.id) && s.loop { throw PackIssue("過渡片段不可循環 · \(s.id)") }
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
            let extra = try JSONDecoder().decode(PackManifest.self,from:reader.read("manifest.json",limit:200000))
            hasPoses = true
            let counts = ["gaze":90,"wriggle":24,"nuzzle":32,"breath":90,
                          "start":24,"stop":18,"rightstart":24,"rightwalk":18,
                          "rightstop":18,"settle":9,"flight":18,
                          "swing":75,"seatpat":24,"boot":30,"leftboot":30,"wind":240]
            guard extra.clips.count == counts.count, Set(extra.clips.map { $0.id }) == Set(counts.keys) else { throw PackIssue("缺少互動動作") }
            for spec in extra.clips {
                guard spec.frames == counts[spec.id] else { throw PackIssue("互動影格數錯誤") }
            }
            let poses = try reader.validateAll(extra.clips, manifest: m)
            checked.merge(poses) { _, pose in pose }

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
