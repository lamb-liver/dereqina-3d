import CryptoKit
import zlib

func characterPackChecks() throws {
    let packRoot = URL(fileURLWithPath: CommandLine.arguments[1])
    let manifest = try Data(contentsOf: packRoot.appendingPathComponent("manifest.json"))
    let hash = SHA256.hash(data: manifest).map { String(format: "%02x", $0) }.joined()
    check(hash == "1a90fe627dd028e0fa062be83a3400f8ae04bcd5c8799b110595fa13c58dd16b", "builtin manifest hash unchanged")

    let builtin = try PetPack(rootURL: packRoot)
    check(builtin.manifest.frameWidth == 288 && builtin.manifest.frameHeight == 312, "builtin size")
    check(builtin.characterId == "dereqina" && builtin.hitZones.hasBeret, "builtin character")
    check(builtin.specCount == 29 && builtin.hasClip("tilt") && builtin.hasClip("seattilt") && builtin.hasClip("twirl"),
          "builtin pack keeps 19 extras and 29 clips")
    check(builtin.clip("tilt").images.count == 36 && builtin.clip("seattilt").images.count == 36 &&
          builtin.clip("twirl").images.count == 48, "builtin idle extras frames")
    check(PetTouch.zone(x: 0.5, y: 0.90, seated: false, pack: builtin).0 == .beret, "builtin beret hit")
    PetSizes.adopt(builtin.manifest)
    check(PetSizes.size(144).height == 156, "builtin panel stays 12:13")

    func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffffffff
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc >> 1) ^ (0xedb88320 & (~(crc & 1) &+ 1)) }
        }
        return crc ^ 0xffffffff
    }
    func adler32(_ data: Data) -> UInt32 {
        var a: UInt32 = 1, b: UInt32 = 0
        for byte in data { a = (a + UInt32(byte)) % 65521; b = (b + a) % 65521 }
        return (b << 16) | a
    }
    func rawDeflate(_ data: Data) -> Data {
        var out = Data()
        var offset = 0
        repeat {
            let chunk = min(65535, data.count - offset)
            let last = offset + chunk >= data.count
            out.append(last ? 1 : 0)
            out.append(UInt8(chunk & 255)); out.append(UInt8(chunk >> 8))
            let n = UInt16(chunk)
            out.append(UInt8((~n) & 255)); out.append(UInt8((~n) >> 8))
            if chunk > 0 { out.append(data.subdata(in: offset..<(offset + chunk))) }
            offset += chunk
        } while offset < data.count
        return out
    }
    func writePNG(_ url: URL, w: Int, h: Int) throws {
        var raw = Data()
        for y in 0..<h {
            raw.append(0)
            for x in 0..<w {
                let body = x > w / 4 && x < 3 * w / 4 && y > h / 8 && y < 7 * h / 8
                raw.append(contentsOf: body ? [200, 80, 90, 255] : [0, 0, 0, 0])
            }
        }
        var zlib = Data([0x78, 0x01])
        zlib.append(rawDeflate(raw))
        let sum = adler32(raw)
        zlib.append(contentsOf: [UInt8(sum >> 24), UInt8((sum >> 16) & 255), UInt8((sum >> 8) & 255), UInt8(sum & 255)])
        func chunk(_ type: String, _ data: Data) -> Data {
            var out = Data()
            var n = UInt32(data.count).bigEndian
            withUnsafeBytes(of: &n) { out.append(contentsOf: $0) }
            var body = Data(type.utf8)
            body.append(data)
            out.append(body)
            var crc = crc32(body).bigEndian
            withUnsafeBytes(of: &crc) { out.append(contentsOf: $0) }
            return out
        }
        var ihdr = Data(count: 13)
        ihdr[0] = UInt8(w >> 24); ihdr[1] = UInt8((w >> 16) & 255); ihdr[2] = UInt8((w >> 8) & 255); ihdr[3] = UInt8(w & 255)
        ihdr[4] = UInt8(h >> 24); ihdr[5] = UInt8((h >> 16) & 255); ihdr[6] = UInt8((h >> 8) & 255); ihdr[7] = UInt8(h & 255)
        ihdr[8] = 8; ihdr[9] = 6
        var png = Data([137, 80, 78, 71, 13, 10, 26, 10])
        png.append(chunk("IHDR", ihdr)); png.append(chunk("IDAT", zlib)); png.append(chunk("IEND", Data()))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: url)
    }
    func writePack(_ dir: URL, w: Int, h: Int, character: String?, dialogue: String?) throws {
        let clips: [(String, Bool, Bool)] = [
            ("idle", true, false), ("walk", true, false), ("start", false, false), ("stop", false, false),
            ("sit", false, true), ("perch", true, true), ("rise", false, true), ("greeting", false, false),
            ("tuck", false, false), ("drowsy", true, false), ("look", false, false), ("stretch", false, false)
        ]
        let mw = max(1, w / 2), mh = max(1, h / 2)
        var clipJSON: [String] = []
        for (id, loop, seated) in clips {
            try writePNG(dir.appendingPathComponent("frames/\(id)/000.png"), w: w, h: h)
            var mask = Data(count: mw * mh)
            for y in (mh / 8)..<(7 * mh / 8) {
                for x in (mw / 4)..<(3 * mw / 4) { mask[y * mw + x] = 255 }
            }
            try FileManager.default.createDirectory(at: dir.appendingPathComponent("masks"), withIntermediateDirectories: true)
            try rawDeflate(mask).write(to: dir.appendingPathComponent("masks/\(id).deflate"))
            clipJSON.append("{\"id\":\"\(id)\",\"file\":\"\(id).vmd\",\"frames\":1,\"fps\":15,\"loop\":\(loop),\"seated\":\(seated),\"angle\":0,\"width\":\(w),\"height\":\(h),\"maskWidth\":\(mw),\"maskHeight\":\(mh),\"maskFile\":\"masks/\(id).deflate\",\"frameFiles\":[\"frames/\(id)/000.png\"]}")
        }
        let manifest = """
        {"schema":"dereqina-3d-pack-v1","label":"測試包","physicsMode":"both","fps":15,"canonicalPt":144,"sizesPt":[108,144,216],"frameWidth":\(w),"frameHeight":\(h),"maskWidth":\(mw),"maskHeight":\(mh),"alphaThreshold":24,"footYFrac":0.03,"seatYFrac":0.32,"sitXFrac":0.48,"clips":[\(clipJSON.joined(separator: ","))]}
        """
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try manifest.write(to: dir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        if let character { try character.write(to: dir.appendingPathComponent("character.json"), atomically: true, encoding: .utf8) }
        if let dialogue { try dialogue.write(to: dir.appendingPathComponent("dialogue.json"), atomically: true, encoding: .utf8) }
    }

    let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("dereqina-packfw-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let square = root.appendingPathComponent("square")
    try writePack(square, w: 24, h: 32, character: """
    {"id":"squarecat","name":"方塊貓","version":"1","zones":[
      {"name":"hat","standMinY":0.82,"standMaxY":1,"seatMinY":0.70,"seatMaxY":1,"action":"headPat","dialogue":"hat"},
      {"name":"head","standMinY":0.60,"standMaxY":0.82,"seatMinY":0.50,"seatMaxY":0.70,"action":"headPat","dialogue":"head"}
    ]}
    """, dialogue: "{\"hat\":[\"帽子專用句\"],\"general\":[\"方塊貓在這裡\"]}")
    let loaded = try PetPack(rootURL: square)
    check(loaded.manifest.frameWidth == 24 && loaded.manifest.frameHeight == 32, "non 12:13 pack loads")
    check(loaded.characterId == "squarecat" && loaded.characterName == "方塊貓", "character metadata")
    check(loaded.characterZones.count == 2, "data driven zones")
    check(PetTouch.zone(x: 0.5, y: 0.90, seated: false, pack: loaded).1 == "hat", "custom hat dialogue key")
    check(loaded.packDialogue.contains("帽子專用句"), "pack dialogue loaded")
    check(loaded.specCount == 12 && !loaded.hasClip("tilt") && !loaded.hasClip("twirl"),
          "custom pack stays independent of builtin extras")
    PetSizes.adopt(loaded.manifest)
    check(PetSizes.size(144).height == 192, "dynamic panel height")
    PetSizes.adopt(builtin.manifest)

    let legacy = root.appendingPathComponent("legacy")
    try FileManager.default.copyItem(at: packRoot, to: legacy)
    try """
    {"id":"dereqina","hitZones":{"standHeadY":0.765,"seatHeadY":0.57,"standBeretY":0.80,"seatBeretY":0.63,"standShoeY":0.28,"seatShoeY":0.30,"shoulderY":0.42,"shoulderX":0.089}}
    """.write(to: legacy.appendingPathComponent("character.json"), atomically: true, encoding: .utf8)
    let old = try PetPack(rootURL: legacy)
    check(old.hitZones.hasBeret && old.characterZones.isEmpty, "legacy zones stay compatible")
    check(old.specCount == 29 && old.hasClip("tilt") && old.hasClip("seattilt") && old.hasClip("twirl"),
          "legacy character.json still loads 29 clips")
    check(PetTouch.zone(x: 0.5, y: 0.90, seated: false, pack: old).0 == .beret, "legacy beret hit")

    let bad = root.appendingPathComponent("baddialogue")
    try writePack(bad, w: 24, h: 24, character: "{\"id\":\"baddialogue\",\"name\":\"壞台詞\"}", dialogue: "{not json")
    let badLines = try PetPack(rootURL: bad)
    check(badLines.packDialogue.isEmpty && !badLines.dialogueWarning.isEmpty, "broken dialogue falls back")

    func finishSelection() {
        let limit = Date().addingTimeInterval(12)
        while p.packCheck != nil && Date() < limit {
            RunLoop.current.run(until: Date().addingTimeInterval(0.005))
        }
        check(p.packCheck == nil, "background selection finished")
    }
    let oldRoot = CharacterPackCatalog.packsRootOverride
    let oldSupport = CharacterPackCatalog.supportRootOverride
    defer {
        CharacterPackCatalog.packsRootOverride = oldRoot
        CharacterPackCatalog.supportRootOverride = oldSupport
    }
    let catalog = root.appendingPathComponent("catalog")
    CharacterPackCatalog.packsRootOverride = catalog
    for n in 1...10 {
        let dir = catalog.appendingPathComponent(n == 1 ? "中文" : "Legacy\(n)")
        try FileManager.default.createDirectory(at:dir, withIntermediateDirectories:true)
        try FileManager.default.copyItem(at:square.appendingPathComponent("manifest.json"), to:dir.appendingPathComponent("manifest.json"))
        if let id = [1:"Test-A", 3:"test-a", 4:"test.a"][n] {
            try JSONSerialization.data(withJSONObject:["id":id, "version":"1"]).write(to:dir.appendingPathComponent("character.json"))
        }
        if ![1,3,10].contains(n) { continue }
        for pass in 0..<2 {
            let started = DispatchTime.now().uptimeNanoseconds
            let entries = CharacterPackCatalog.scan()
            print("catalog \(n) pass \(pass + 1) µs", (DispatchTime.now().uptimeNanoseconds - started) / 1000)
            check(entries.count == n && entries.filter { !$0.problem.isEmpty }.count == (n == 1 ? 0 : n == 3 ? 2 : 3), "metadata-only catalog")
            if n == 1 { check(entries.first?.id == "Test-A" && entries.first?.version == "1", "preserve ID") }
            else { check(entries.contains { $0.id == "Legacy2" }, "folder ID") }
        }
    }
    CharacterPackCatalog.packsRootOverride = root
    CharacterPackCatalog.supportRootOverride = root.appendingPathComponent("settings")
    let folder = CharacterPackCatalog.supportRoot.appendingPathComponent("characters/squarecat")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let target = folder.appendingPathComponent("dialogue.txt")
    try "general|*|prior".write(to: CharacterPackCatalog.supportRoot.appendingPathComponent("dialogue.txt"), atomically:true, encoding:.utf8)
    try "hat|*|target".write(to:target, atomically:true, encoding:.utf8)
    prefs.set("dereqina", forKey:"pet.activePackId")
    p.switchCharacterPack("squarecat")
    p.switchCharacterPack("baddialogue")
    check(p.currentPackId == "dereqina", "no early preference change")
    p.switchCharacterPack("squarecat")
    finishSelection()
    let hit = PetTouch.zone(x:0.5, y:0.9, seated:false, pack:p.pack)
    check(hit.0 == .head && hit.1 == "hat", "headPat action with independent event")
    check(p.dialogue.candidate("hat",hour:12,now:1e12) == "target", "first switch loads target custom event")
    check(p.dialogue.template.contains("帽子專用句"), "pack template")
    try "# comment\r\n\r\nhat|bad|oops".write(to:target,atomically:true,encoding:.utf8)
    p.loadDialoguePreferences()
    check(p.packDialogueWarning.contains("dialogue.txt 第 3 行") && p.dialogue.candidate("hat",hour:12,now:1e12) == "帽子專用句", "custom issue and fallback")
    try FileManager.default.removeItem(at:target)
    let character = square.appendingPathComponent("character.json")
    let original = try String(contentsOf:character, encoding:.utf8)
    for action in ["click","unknown"] {
        try original.replacingOccurrences(of:"headPat", with:action).write(to:character,atomically:true,encoding:.utf8)
        let changed = try PetPack(rootURL:square)
        let click = PetTouch.zone(x:0.5,y:0.9,seated:false,pack:changed)
        check(click.0 == .coat && click.1 == "hat", "ordinary click keeps hat event")
    }
    try original.write(to:character,atomically:true,encoding:.utf8)
    try FileManager.default.removeItem(at:square.appendingPathComponent("dialogue.json"))
    let extra = square.appendingPathComponent("Extras")
    try FileManager.default.createDirectory(at: extra, withIntermediateDirectories:true)
    for dir in ["frames","masks"] {
        try FileManager.default.copyItem(at:square.appendingPathComponent(dir),to:extra.appendingPathComponent(dir))
    }
    var meta = try JSONSerialization.jsonObject(with: Data(contentsOf:square.appendingPathComponent("manifest.json"))) as! [String:Any]
    var wriggle = (meta["clips"] as! [[String:Any]])[0]
    for bits in 0..<8 {
        for other in ["","wriggle","nuzzle"] {
            var ids = other.isEmpty ? [] : [other]
            for (index, id) in ["rightstart","rightwalk","rightstop"].enumerated() where bits & (1 << index) != 0 {
                ids.append(id)
            }
            meta["clips"] = ids.map { id -> [String:Any] in
                var clip = wriggle
                clip["id"] = id
                return clip
            }
            try JSONSerialization.data(withJSONObject:meta).write(to:extra.appendingPathComponent("manifest.json"))
            let candidate = try PetPack(rootURL:square)
            check(candidate.hasRightGait == (bits == 7), "right gait matrix")
            p.installPack(candidate, persist:false)
            for left in [true, false, true] {
                p.facingLeft = left
                for (state,id) in [(PetState.startWalk,"start"),(.walk,"walk"),(.stopWalk,"stop")] {
                    p.enterState(state,clip:id,now:PetRuntime.uptime())
                    check(p.playbackID(id) == (!left && bits == 7 ? "right" + id : id) &&
                          p.view.sample?.flipped == (!left && bits != 7), "direction and sample")
                }
            }
        }
    }
    wriggle["id"] = "wriggle"
    meta["clips"] = [wriggle]
    try JSONSerialization.data(withJSONObject:meta).write(to:extra.appendingPathComponent("manifest.json"))
    p.switchCharacterPack("squarecat")
    finishSelection()
    check(p.dialogue.candidate("beret",hour:12,now:1e12) == nil, "silent external pack")
    let blank = p.dialogue.template
    check(blank.contains("#hat|") && blank.contains("#general|") && !blank.contains("貝雷帽"), "only commented examples")
    try blank.write(to:target,atomically:true,encoding:.utf8)
    check(p.dialogue.load(target) && !p.dialogue.usingCustom, "blank template stays quiet")
    p.facingLeft = false
    check(p.pack.hasClip("wriggle") && !p.pack.hasRightGait, "partial extras")
    check(p.pack.externalGrab && !p.pack.hasDragWind && !builtin.externalGrab, "external grab provenance")
    for tick in 0..<360 {
        let time = Double(tick) / 30
        let frame = CompanionSchedule.heldFrame
        check(frame(time, 15, 1, nil, true) == 0, "one frame held fallback")
        check(frame(time, 15, 24, nil, true) == tick / 2 % 24, "continuous external hold")
        check(frame(time, 15, 240, 9, true) == 216 + tick / 2 % 24, "wind shares held phase")
        let bundled = min(time, 2.4) + max(0, time - 2.4) * 0.36
        check(frame(time, 15, 24, nil, false) == Int(bundled * 15) % 24, "bundled reaction timing")
    }
    for (state,id) in [(PetState.startWalk,"start"),(.walk,"walk"),(.stopWalk,"stop")] {
        p.enterState(state,clip:id,now:PetRuntime.uptime())
        check(p.playbackID(id) == id && p.view.sample?.flipped == true, "mirrored " + id)
    }
    let png = square.appendingPathComponent("frames/walk/000.png")
    let intact = try Data(contentsOf:png)
    let live = p.pack
    try Data("broken".utf8).write(to:png)
    p.switchCharacterPack("squarecat")
    finishSelection()
    check(p.pack === live && p.packMessage.contains("000.png"), "invalid PNG rejected")
    try intact.write(to:png)
    p.switchCharacterPack("squarecat")
    finishSelection()
    check(p.pack !== live && p.packMessage.isEmpty, "retry after repair")
    try FileManager.default.removeItem(at:png)
    check(CharacterPackCatalog.scan().contains { $0.id == "squarecat" }, "metadata scan skips PNG")
    check((try? PetPack(rootURL:square)) == nil, "selection validates PNG")
    let previous = p.pack
    p.switchCharacterPack("squarecat")
    finishSelection()
    check(p.pack === previous && p.currentPackId == "squarecat" && p.packMessage.contains("000.png"), "failed selection keeps active pack")
    print("PASS character pack framework")
}
try characterPackChecks()
