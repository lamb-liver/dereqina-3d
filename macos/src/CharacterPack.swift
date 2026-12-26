import AppKit
import CryptoKit

struct PackListing {
    var id: String
    var name: String
    var url: URL
    var builtin: Bool
    var version = ""
    var problem = ""
    var title: String {
        if !problem.isEmpty { return problem }
        return name + (version.isEmpty ? "" : " (" + version + ")") + " [" + id + "]"
    }
}

enum CharacterPackCatalog {
    static var supportRootOverride: URL?
    static var packsRootOverride: URL?

    static var supportRoot: URL {
        supportRootOverride ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Dereqina3D")
    }

    static var packsRoot: URL {
        packsRootOverride ?? supportRoot.appendingPathComponent("packs")
    }

    static func ensurePacksRoot() {
        try? FileManager.default.createDirectory(at: packsRoot, withIntermediateDirectories: true)
    }

    static func sanitize(_ raw: String) -> String {
        guard (1...64).contains(raw.utf8.count), raw.utf8.allSatisfy({
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }) else { return "" }
        return raw
    }

    static func listing(_ url: URL) -> PackListing? {
        guard let info = PetPack.catalogInfo(at: url) else { return nil }
        let folder = url.lastPathComponent
        let id = sanitize(info.id ?? folder)
        let invalid = id.isEmpty || id.lowercased() == "dereqina"
        return PackListing(id: invalid ? "" : id, name: info.name.isEmpty ? folder : info.name,
                           url: url, builtin: false, version: info.version,
                           problem: invalid ? folder + " · ID 無效或保留，請檢查 character.json" : "")
    }

    static func scan() -> [PackListing] {
        ensurePacksRoot()
        let urls = (try? FileManager.default.contentsOfDirectory(at: packsRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        var found: [PackListing] = []
        var first: [String:Int] = [:]
        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            // Only metadata here. Full PNG and mask validation runs on selection.
            guard var item = listing(url) else { continue }
            let key = item.id.lowercased()
            if !key.isEmpty, let i = first[key] {
                item.problem = found[i].url.lastPathComponent + " / " + url.lastPathComponent + " · ID 重複 " + item.id
                if found[i].problem.isEmpty { found[i].problem = item.problem }
            } else { first[key] = found.count }
            found.append(item)
        }
        return found.sorted { $0.name == $1.name ? $0.id < $1.id : $0.name < $1.name }
    }

    static func builtinManifestHash() -> String {
        let url = PetRuntime.resources?.appendingPathComponent("pack/manifest.json")
            ?? URL(fileURLWithPath: "macos/pack/manifest.json")
        guard let data = try? Data(contentsOf: url) else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
