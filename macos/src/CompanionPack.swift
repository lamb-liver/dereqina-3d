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
        guard packCheck == nil, let url = promptForPackURL() else { return }
        checkPack(url)
    }

    func checkPack(_ url: URL, restoring: Bool = false) {
        let ticket = UUID()
        packCheck = ticket
        packQueue.async { [weak self] in
            let result = Result { try PetPack(rootURL: url) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.packCheck == ticket else { return }
                self.packCheck = nil
                switch result {
                case .success(let candidate) where restoring:
                    self.rememberBuiltIn()
                    self.installPack(candidate, persist: false)
                    self.showHint("已還原內建影格包", glyph: .check, seconds: 3)
                case .success(let candidate):
                    let m = candidate.manifest
                    let alert = NSAlert()
                    alert.messageText = "改用「\(m.label)」？"
                    alert.informativeText = "\(m.frameWidth) × \(m.frameHeight)　\(m.fps) fps　\(m.clips.count) 段\n" + candidate.stretchNote
                    alert.addButton(withTitle: "使用此影格包")
                    alert.addButton(withTitle: "取消")
                    if alert.runModal() == .alertFirstButtonReturn {
                        let id = CharacterPackCatalog.sanitize(candidate.characterId)
                        PetRuntime.defaults.set(id.isEmpty ? "dereqina" : id, forKey: "pet.activePackId")
                        self.installPack(candidate)
                    }
                case .failure where restoring:
                    self.showHint("無法還原內建影格包，已保留目前角色。", glyph: .warning, seconds: 4)
                case .failure(let error):
                    switch self.packErrorChoice(error, startup: false) {
                    case .alertFirstButtonReturn: self.restoreBuiltInPack()
                    case .alertSecondButtonReturn: self.choosePackFromMenu()
                    default: break
                    }
                }
            }
        }
    }

    func restoreBuiltInPack() {
        guard let url = PetRuntime.resources?.appendingPathComponent("pack") else {
            showHint("找不到內建影格包，請重新安裝 App。", glyph: .warning, seconds: 4)
            return
        }
        checkPack(url, restoring: true)
    }

    func applySavedCharacterPack() {
        CharacterPackCatalog.ensurePacksRoot()
        let id = PetRuntime.defaults.string(forKey: "pet.activePackId") ?? "dereqina"
        if id.isEmpty || id == "dereqina" { return }
        if pack?.characterId == id && pack?.rootURL.deletingLastPathComponent().standardizedFileURL != CharacterPackCatalog.packsRoot.standardizedFileURL { return }
        switchCharacterPack(id, persist: false)
    }

    @objc func selectCharacterPack(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        switchCharacterPack(id, persist: true)
    }

    @objc func openCharacterPackFolder() {
        CharacterPackCatalog.ensurePacksRoot()
        NSWorkspace.shared.open(CharacterPackCatalog.packsRoot)
    }

    func switchCharacterPack(_ id: String, persist: Bool) {
        if id.isEmpty || id == "dereqina" {
            restoreBuiltInPack()
            return
        }
        let listing = CharacterPackCatalog.scan().first(where: { $0.id == id })
        let loaded: PetPack
        do {
            guard let listing else { throw PackIssue("找不到角色包") }
            loaded = try PetPack(rootURL: listing.url)
        } catch {
            if persist {
                showHint("未切換角色包 · " + packProblem(error), glyph: .warning, seconds: 5)
                return
            }
            showHint("角色包無法使用，已回到德蕾琪娜。", glyph: .warning, seconds: 4)
            if let builtin = startupBuiltInPack() {
                if panel != nil { installPack(builtin, persist: persist) }
                else { pack = builtin; PetSizes.adopt(builtin.manifest); applyPackDialogue() }
            }
            PetRuntime.defaults.set("dereqina", forKey: "pet.activePackId")
            return
        }
        // Resolve the target namespace before installPack reads any dialogue.
        PetRuntime.defaults.set(id, forKey: "pet.activePackId")
        if panel != nil { installPack(loaded, persist: persist) }
        else {
            pack = loaded
            PetSizes.adopt(loaded.manifest)
            applyPackDialogue()
        }
    }
}
