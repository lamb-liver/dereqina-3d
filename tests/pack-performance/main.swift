import AppKit

enum PetRuntime {
    static let resources: URL? = URL(fileURLWithPath: CommandLine.arguments[1])
}
let root = URL(fileURLWithPath: CommandLine.arguments[2])
let scenario = CommandLine.arguments[3]
let builtin = PetRuntime.resources!.appendingPathComponent("pack")
let fio = root.appendingPathComponent("fio")
CharacterPackCatalog.supportRootOverride = root
CharacterPackCatalog.packsRootOverride = root.appendingPathComponent(scenario)
var current: PetPack?

func rss() -> UInt64 {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
    }
    precondition(status == KERN_SUCCESS)
    return info.resident_size
}

let peakLock = NSLock()
var peak: UInt64 = 0
let poll = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "rss"))
poll.schedule(deadline: .now(), repeating: .milliseconds(5))
poll.setEventHandler { peakLock.withLock { peak = max(peak, rss()) } }
poll.resume()

func measure(_ label: String, _ n: Int, _ body: () throws -> Void) rethrows {
    peakLock.withLock { peak = rss() }
    let cpu = clock()
    let start = DispatchTime.now().uptimeNanoseconds
    try autoreleasepool(invoking: body)
    let elapsed = DispatchTime.now().uptimeNanoseconds - start
    let used = clock()-cpu
    let after = rss()
    let high = peakLock.withLock { max(peak, after) }
    var result: [String: Any] = ["label": label, "n": n, "ms": Double(elapsed)/1e6,
        "cpuMs": Double(used)*1000/Double(CLOCKS_PER_SEC), "rss": after, "peak": high,
        "ops": drainCounters()]
    result["metrics"] = current?.metrics()
    let bytes = try! JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
    print(String(decoding: bytes, as: UTF8.self))
    fflush(stdout)
}

func load(_ url: URL, _ name: String, _ i: Int) throws {
    weak var previous = current
    defer { previous = nil }
    try measure(name, i) {
        let loaded = try PetPack(rootURL: url)
        precondition(loaded.specCount == (url == builtin ? 29 : 26))
        current = loaded
    }
    precondition(previous == nil)
}

if let n = Int(scenario) {
    for i in 0...30 {
        measure("scan" + scenario, i) {
            precondition(CharacterPackCatalog.scan().count == abs(n))
        }
    }
} else {
    for (url, name) in [(builtin, "base"), (fio, "fio")] {
        try load(url, name, 0)
        for round in 0..<5 {
            for id in ["idle", "start", "walk", "stop", "rightstart", "rightwalk",
                       "rightstop", "sit", "perch", "wind", "idle"] {
                let pack = current!
                measure(name+"-"+id, round) {
                    pack.setActiveClip(id)
                    if id == "start" || id == "rightstart" {
                        pack.prefetch(id == "start" ? "walk" : "rightwalk")
                    }
                    let clip = pack.clip(id)
                    precondition(clip.spec.id == id)
                    pack.waitForPrefetch()
                }
            }
            measure(name+"-trim", round) { current!.trimCache() }
            measure(name+"-restore", round) { _ = current!.clip("idle") }
        }
    }
    for n in 1...Int(CommandLine.arguments[4])! {
        let isBase = n % 2 == 1
        try load(isBase ? builtin : fio, isBase ? "switch-base" : "switch-fio", n)
        measure("rest", n) { usleep(50000) }
    }
    for n in 0..<10 { measure("settle", n) { usleep(100000) } }
    for test in ["missing", "removing"] {
      if test == "removing" { scheduleRemoval(root.appendingPathComponent(test)) }
      measure(test, 0) {
        let original = current
        do {
            current = try PetPack(rootURL: root.appendingPathComponent(test))
            fatalError("missing payload accepted")
        } catch {
            precondition(current === original && error.localizedDescription.contains("PNG"))
        }
        }
    }
}
