import AppKit

extension Companion3D {
    var currentPackId: String {
        let stored = PetRuntime.defaults.string(forKey: "pet.activePackId") ?? "dereqina"
        return stored.isEmpty ? "dereqina" : stored
    }

    var dialoguePreferenceKey: String {
        currentPackId == "dereqina" ? "pet.dialogue.builtin" : "pet.pack.\(CharacterPackCatalog.sanitize(currentPackId)).dialogue.builtin"
    }

    private var dialogueURL: URL {
        if currentPackId == "dereqina" {
            return CharacterPackCatalog.supportRoot.appendingPathComponent("dialogue.txt")
        }
        return CharacterPackCatalog.supportRoot
            .appendingPathComponent("characters")
            .appendingPathComponent(CharacterPackCatalog.sanitize(currentPackId))
            .appendingPathComponent("dialogue.txt")
    }

    func applyPackDialogue() {
        let events = (pack?.characterZones ?? []).map { $0.dialogue.isEmpty ? $0.name : $0.dialogue }
        dialogue.usePackDefault(pack?.packDialogue ?? "", builtin: currentPackId == "dereqina", events: events)
        loadDialoguePreferences()
    }

    func loadDialoguePreferences(from url: URL? = nil) {
        dialogue.restore()
        packDialogueWarning = pack?.dialogueWarning ?? ""
        if PetRuntime.defaults.bool(forKey: dialoguePreferenceKey) { return }
        _ = dialogue.load(url ?? dialogueURL)
        if !dialogue.loadIssue.isEmpty { packDialogueWarning = dialogue.loadIssue }
    }

    private func dialogueNotice(_ message: String, error: Bool = false) {
        if panel?.isVisible == true && status.interactive {
            showHint(message, glyph: error ? .warning : .check, seconds: 5)
        } else {
            let alert = NSAlert()
            alert.messageText = message
            alert.runModal()
        }
    }

    @objc func openDialogueFile() {
        let file = dialogueURL
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: file.path) {
                try Data(dialogue.template.utf8).write(to: file, options: .withoutOverwriting)
            }
            let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            if info.isRegularFile == true && info.isSymbolicLink != true && NSWorkspace.shared.open(file) { return }
        } catch {}
        dialogueNotice("無法開啟台詞檔，請檢查檔案與權限", error: true)
    }

    @objc func reloadDialogue() {
        let loaded = dialogue.load(dialogueURL)
        PetRuntime.defaults.set(false, forKey: dialoguePreferenceKey)
        let message = dialogue.usingCustom ? "已載入自訂台詞" : "尚未填寫自訂台詞"
        packDialogueWarning = dialogue.loadIssue.isEmpty ? (pack?.dialogueWarning ?? "") : dialogue.loadIssue
        let reason = dialogue.loadIssue.isEmpty ? "缺少 dialogue.txt" : dialogue.loadIssue
        dialogueNotice(loaded ? message : reason + "，已回到角色預設", error: !loaded)
    }

    @objc func restoreDialogue() {
        dialogue.restore()
        packDialogueWarning = pack?.dialogueWarning ?? ""
        PetRuntime.defaults.set(true, forKey: dialoguePreferenceKey)
        dialogueNotice("已恢復角色預設台詞，自訂檔仍保留")
    }
}
