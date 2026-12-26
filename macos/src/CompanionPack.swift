import AppKit

extension Companion3D {
    func rememberPack(_ url: URL) {
        let defaults = PetRuntime.defaults
        if let current = pack?.rootURL.path, current != url.path {
            defaults.set(current, forKey: "previousPackPath")
        }
        defaults.set(url.path, forKey: "packPath")
        defaults.removeObject(forKey: "preferBuiltInPack")
    }

    private func rememberBuiltIn() {
        let defaults = PetRuntime.defaults
        defaults.removeObject(forKey: "packPath")
        defaults.removeObject(forKey: "previousPackPath")
        // An explicit restore must outlast old copies in Application Support.
        defaults.set(true, forKey: "preferBuiltInPack")
        defaults.set("dereqina", forKey: "pet.activePackId")
    }

    func initialPack(defaults: UserDefaults = PetRuntime.defaults, fallback: [URL]) -> PetPack? {
        var seen = Set<String>()
        let current = defaults.string(forKey: "packPath")
        let previous = defaults.string(forKey: "previousPackPath")
        let saved = [current, previous].compactMap { $0 }.map { URL(fileURLWithPath: $0) }
        for url in saved + fallback {
            guard seen.insert(url.standardizedFileURL.path).inserted else { continue }
            do {
                let valid = try PetPack(rootURL: url)
                if !saved.isEmpty && current != url.path {
                    defaults.set(url.path, forKey: "packPath")
                    defaults.removeObject(forKey: "previousPackPath")
                    NSLog("已改用上次可讀的影格包")
                }
                return valid
            } catch {
                NSLog("影格包無法使用，嘗試下一個來源")
            }
        }
        return nil
    }

    private func packProblem(_ error: Error) -> String {
        (error as? PackIssue)?.message ?? "無法解析影格包，請確認檔案完整"
    }

    func loadStartupPack() -> PetPack? {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--pack"), args.indices.contains(i + 1) {
            do { return try PetPack(rootURL: URL(fileURLWithPath: args[i + 1])) }
            catch {
                fputs("ERROR: \(packProblem(error))\n", stderr)
                if testing { return nil }
            }
        }
        let user = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let legacy = [user?.appendingPathComponent("Dereqina3D/pack-pmx-0.5.11"),
                      user?.appendingPathComponent("Dereqina3D/pack")].compactMap { $0 }
        let builtin = [PetRuntime.resources?.appendingPathComponent("pack")].compactMap { $0 }
        let fallback = PetRuntime.defaults.bool(forKey: "preferBuiltInPack") ? builtin + legacy : legacy + builtin
        if testing { return fallback.lazy.compactMap { try? PetPack(rootURL: $0) }.first }
        let defaults = PetRuntime.defaults
        if defaults.string(forKey: "packPath") == nil, currentPackId != "dereqina",
           let entry = CharacterPackCatalog.scan().first(where: { $0.id == currentPackId && $0.problem.isEmpty }),
           let valid = try? PetPack(rootURL: entry.url) {
            return valid
        }
        return initialPack(fallback: fallback)
    }

    func requestStartupPack() -> PetPack? {
        if secondaryKey != nil { return nil }
        var guide = true
        while let url = promptForPackURL(showGuidance: guide) {
            guide = false
            do {
                let valid = try PetPack(rootURL: url)
                rememberPack(url)
                return valid
            } catch {
                switch packErrorChoice(error, startup: true) {
                case .alertFirstButtonReturn:
                    // finishLaunching still owns panel creation. Do not install into a nil panel.
                    if let builtin = startupBuiltInPack() { return builtin }
                    let alert = NSAlert()
                    alert.messageText = "無法還原內建影格包"
                    alert.informativeText = "請重新選擇可用的影格包，或重新安裝 App。"
                    alert.addButton(withTitle: "重新選擇…")
                    alert.addButton(withTitle: "結束")
                    if alert.runModal() != .alertFirstButtonReturn { return nil }
                case .alertSecondButtonReturn: continue
                default: return nil
                }
            }
        }
        return nil
    }

    func startupBuiltInPack() -> PetPack? {
        guard let url = PetRuntime.resources?.appendingPathComponent("pack"),
              let loaded = try? PetPack(rootURL: url) else { return nil }
        rememberBuiltIn()
        return loaded
    }

    private func packErrorChoice(_ error: Error, startup: Bool) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = startup ? "無法開啟影格包" : "未更換影格包"
        let detail = packProblem(error)
        alert.informativeText = startup ? detail : Polish.packFallbackMessage(detail)
        alert.addButton(withTitle: "回到內建素材")
        alert.addButton(withTitle: "重新選擇…")
        alert.addButton(withTitle: startup ? "結束" : "保留目前版本")
        return alert.runModal()
    }

    private func promptForPackURL(showGuidance: Bool = false) -> URL? {
        if showGuidance {
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = "尚未設定 3D 桌寵影格包"
            alert.informativeText = "請選擇有效的 3D 桌寵影格包資料夾（內含 manifest.json）。之後可隨時從選單列更換。"
            alert.addButton(withTitle: "選擇資料夾…")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        }
        let picker = NSOpenPanel()
        picker.title = "選擇 3D 桌寵影格包資料夾（含 manifest.json）"
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.allowsMultipleSelection = false
        guard picker.runModal() == .OK, let url = picker.url else { return nil }
        return url
    }

    @objc func choosePackFromMenu() {
        guard let url = promptForPackURL() else { return }
        checkPack(url)
    }

    private func rejectSelection(_ reason: String) {
        packCheck = nil
        packJob?.cancel()
        packJob = nil
        packMessage = "未切換角色包 · " + reason
        if panel != nil { showHint(packMessage, glyph: .warning, seconds: 5) }
    }

    private func verifiedID(_ candidate: PetPack, expected: PackListing?) throws -> String {
        let url = candidate.rootURL
        guard let current = CharacterPackCatalog.listing(url) else { throw PackIssue("角色包已移除或清單損壞") }
        if expected == nil, let builtin = PetRuntime.resources?.appendingPathComponent("pack"),
           builtin.standardizedFileURL.path == url.standardizedFileURL.path { return "dereqina" }
        guard current.problem.isEmpty else { throw PackIssue(current.problem) }
        guard (expected == nil || expected?.id == current.id),
              candidate.characterId == "dereqina" || candidate.characterId == current.id else {
            throw PackIssue("ID 已變更，請重新選擇")
        }
        let matches = CharacterPackCatalog.scan().filter { $0.id.lowercased() == current.id.lowercased() }
        if let conflict = matches.first(where: { !$0.problem.isEmpty }) { throw PackIssue(conflict.problem) }
        if let other = matches.first, other.url.standardizedFileURL.path != url.standardizedFileURL.path {
            throw PackIssue(other.url.lastPathComponent + " / " + url.lastPathComponent + " · ID 重複 " + current.id)
        }
        if expected != nil && matches.isEmpty { throw PackIssue("角色包已移除") }
        return current.id
    }

    func checkPack(_ url: URL, restoring: Bool = false, selection: PackListing? = nil) {
        packJob?.cancel()
        let ticket = UUID()
        packCheck = ticket
        let name = restoring ? "德蕾琪娜" : (selection?.name ?? url.lastPathComponent)
        packMessage = "正在檢查 " + name
        if panel != nil { showHint(packMessage, glyph: .info, seconds: 2) }
        let job = DispatchWorkItem { [weak self] in
            let result = Result { try PetPack(rootURL: url) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.packCheck == ticket else { return }
                self.packJob = nil
                self.packMessage = ""
                defer { if self.packCheck == ticket { self.packCheck = nil } }
                do {
                    let candidate = try result.get()
                    if !restoring && selection == nil {
                        let m = candidate.manifest
                        let alert = NSAlert()
                        alert.messageText = "改用「" + m.label + "」？"
                        alert.informativeText = "\(m.frameWidth) × \(m.frameHeight)　\(m.fps) fps　\(m.clips.count) 段\n" + candidate.stretchNote
                        alert.addButton(withTitle: "使用此影格包")
                        alert.addButton(withTitle: "取消")
                        guard alert.runModal() == .alertFirstButtonReturn, self.packCheck == ticket else { return }
                    }
                    if restoring { self.rememberBuiltIn() }
                    else {
                        let id = try self.verifiedID(candidate, expected: selection)
                        PetRuntime.defaults.set(id, forKey: "pet.activePackId")
                    }
                    self.installPack(candidate, persist: !restoring)
                    if !self.packDialogueWarning.isEmpty {
                        self.showHint(self.packDialogueWarning, glyph: .warning, seconds: 5)
                    } else {
                        self.showHint(restoring ? "已還原內建影格包" : "已切換 " + name, glyph: .check, seconds: 2)
                    }
                } catch {
                    self.rejectSelection(name + " · " + self.packProblem(error))
                    if !restoring && selection == nil {
                        switch self.packErrorChoice(error, startup: false) {
                        case .alertFirstButtonReturn: self.restoreBuiltInPack()
                        case .alertSecondButtonReturn: self.choosePackFromMenu()
                        default: break
                        }
                    }
                }
            }
        }
        packJob = job
        packQueue.async(execute: job)
    }

    func restoreBuiltInPack() {
        guard let url = PetRuntime.resources?.appendingPathComponent("pack") else {
            rejectSelection("找不到內建影格包")
            return
        }
        checkPack(url, restoring: true)
    }

    // Startup already validated the saved path on the launch queue. Do not decode it twice.
    func applySavedCharacterPack() {
        CharacterPackCatalog.ensurePacksRoot()
        guard let pack else { return }
        let id = currentPackId
        let builtin = PetRuntime.resources?.appendingPathComponent("pack").standardizedFileURL.path
        if pack.rootURL.standardizedFileURL.path == builtin {
            if id != "dereqina" { rememberBuiltIn() }
            return
        }
        do {
            let actual = try verifiedID(pack, expected: nil)
            guard id == "dereqina" || id == actual else { throw PackIssue("上次選用的角色 ID 已變更") }
            PetRuntime.defaults.set(actual, forKey: "pet.activePackId")
        } catch {
            packMessage = packProblem(error)
            if let builtin = startupBuiltInPack() { self.pack = builtin; PetSizes.adopt(builtin.manifest) }
        }
    }

    @objc func selectCharacterPack(_ sender: NSMenuItem) {
        if let item = sender.representedObject as? PackListing {
            checkPack(item.url, selection: item)
        } else if let id = sender.representedObject as? String {
            switchCharacterPack(id)
        }
    }

    @objc func openCharacterPackFolder() {
        CharacterPackCatalog.ensurePacksRoot()
        NSWorkspace.shared.open(CharacterPackCatalog.packsRoot)
    }

    func switchCharacterPack(_ id: String) {
        if id == "dereqina" { restoreBuiltInPack(); return }
        guard !id.isEmpty, let listing = CharacterPackCatalog.scan().first(where: { $0.id == id }) else {
            rejectSelection("找不到角色包")
            return
        }
        guard listing.problem.isEmpty else { rejectSelection(listing.problem); return }
        checkPack(listing.url, selection: listing)
    }
}
