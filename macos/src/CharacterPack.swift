import AppKit
import CryptoKit

struct PackListing {
    var id: String
    var name: String
    var url: URL
    var builtin: Bool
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
        String(raw.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    }

    static func scan() -> [PackListing] {
        ensurePacksRoot()
        let urls = (try? FileManager.default.contentsOfDirectory(at: packsRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        var found: [PackListing] = []
        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            // Only metadata here. Full PNG and mask validation runs on selection.
            guard let info = PetPack.catalogInfo(at: url) else { continue }
            var id = sanitize(info.id)
            if id.isEmpty || id == "dereqina" { id = sanitize(url.lastPathComponent) }
            if id.isEmpty || id == "dereqina" { continue }
            found.append(PackListing(id: id, name: info.name.isEmpty ? id : info.name, url: url, builtin: false))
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
