import AppKit

enum PetRuntime {
    static let resources: URL? = URL(fileURLWithPath: CommandLine.arguments[1])
}

let builtIn = PetRuntime.resources!.appendingPathComponent("pack")
let external = URL(fileURLWithPath: CommandLine.arguments[2])
let cycles = Int(CommandLine.arguments[3])!
let exercise = CommandLine.arguments[4] == "exercise"
var current: PetPack?

struct Witness {
    weak var object: AnyObject?
}
var watches: [Witness] = []

func sample(_ n: Int, _ label: String, _ released: Int = 0) {
    var stats = malloc_statistics_t()
    malloc_zone_statistics(nil, &stats)
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    precondition(status == KERN_SUCCESS)
    var record: [String: Any] = [
        "phase":label, "n":n, "rss":info.resident_size, "footprint":info.phys_footprint,
        "reusable":info.reusable, "compressed":info.compressed, "inUse":stats.size_in_use,
        "allocated":stats.size_allocated, "blocks":stats.blocks_in_use, "relief":released,
        "time":ProcessInfo.processInfo.systemUptime, "cpu":Double(clock())/Double(CLOCKS_PER_SEC),
        "watches":watches.count, "retained":watches.filter { $0.object != nil }.count
    ]
    record["pack"] = current?.metrics()
    record["ops"] = drainCounters()
    print(String(decoding: try! JSONSerialization.data(withJSONObject: record), as: UTF8.self))
    fflush(stdout)
}

func replace(_ url: URL) throws {
    let p = try PetPack(rootURL: url)
    precondition(p.specCount == (url == builtIn ? 29 : 26))
    if exercise {
        for id in ["start","walk","stop","rightstart","rightwalk","rightstop","sit","perch","wind","idle"] {
            p.setActiveClip(id)
            if id == "start" || id == "rightstart" {
                p.prefetch(id == "start" ? "walk" : "rightwalk")
            }
            precondition(p.clip(id).spec.id == id)
            p.waitForPrefetch()
        }
    }
    current = p
}

// Inspect every resident clip and NSImage without retaining them across replacement.
func arm() {
    watches = current?.witnesses() ?? []
}

sample(-1, "empty")
try autoreleasepool { try replace(external) }
sample(0, "warm")
for n in 1...cycles {
    autoreleasepool { arm() }
    // Diagnostic counterfactual only. The application must retain the old pack on failure.
    if CommandLine.arguments[4] == "drop-first" { current = nil }
    try autoreleasepool { try replace(n % 2 == 1 ? builtIn : external) }
    autoreleasepool { sample(n, n % 2 == 1 ? "base" : "fio") }
}
sleep(2)
sample(cycles, "rest")
if exercise {
    current?.trimCache()
    sample(cycles, "trim")
}
sample(cycles, "relief", malloc_zone_pressure_relief(nil, 0))
autoreleasepool { arm() }
current = nil
sample(cycles, "empty-end")
sample(cycles, "relief-end", malloc_zone_pressure_relief(nil, 0))
sleep(1)
sample(cycles, "final")
