
private let counterLock = NSLock()
private var counts: [String: Int] = [:]

private var removal: URL?
func scheduleRemoval(_ dir: URL) {
    counterLock.withLock { removal = dir }
}

func bump(_ key: String) {
    counterLock.withLock {
        counts[key, default: 0] += 1
        if key == "decode", counts[key] == 10, let dir = removal {
            // Only the fixture created under TemporaryDirectory by run.py.
            let gone = dir.deletingLastPathComponent().appendingPathComponent("gone")
            try! FileManager.default.moveItem(at: dir, to: gone)
            removal = nil
        }
    }
}

func drainCounters() -> [String: Int] {
    counterLock.withLock {
        defer { counts = [:] }
        return counts
    }
}

extension PetPack {
    func waitForPrefetch() { prefetchQueue.sync {} }

    func metrics() -> [String: Int] {
        lock.withLock {
            var raw = 0
            for clip in cache.values {
                let s = clip.spec
                raw += s.width * s.height * 4 * s.frames + s.maskWidth * s.maskHeight * s.frames
            }
            var bytes = 0
            for item in snapshots.values {
                bytes += item.compressedMask.count + item.frames.reduce(0) { $0 + $1.count }
            }
            return ["cache": cache.count, "cacheEstimate": raw, "compressed": bytes,
                    "clips": snapshots.count, "frames": snapshots.values.reduce(0) { $0 + $1.spec.frames }]
        }
    }
}

#if MEMORY
extension PetPack {
    func witnesses() -> [Witness] {
        lock.withLock {
            var result = [Witness(object: self)]
            for item in cache.values {
                result.append(Witness(object: item))
                result += item.images.map { Witness(object: $0) }
            }
            return result
        }
    }
}
#endif
