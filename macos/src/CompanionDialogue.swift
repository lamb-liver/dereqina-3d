import AppKit

extension Companion3D {
    private var dialogueURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Dereqina3D/dialogue.txt")
    }

    func loadDialoguePreferences(from url: URL? = nil) {
        if PetRuntime.defaults.bool(forKey: "pet.dialogue.builtin") { dialogue.restore() }
        else { _ = dialogue.load(url ?? dialogueURL) }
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
        PetRuntime.defaults.set(false, forKey: "pet.dialogue.builtin")
        dialogueNotice(loaded ? "已載入自訂台詞" : "台詞檔缺少或格式有誤，已改用內建台詞", error: !loaded)
    }

    @objc func restoreDialogue() {
        dialogue.restore()
        PetRuntime.defaults.set(true, forKey: "pet.dialogue.builtin")
        dialogueNotice("已恢復內建台詞，自訂檔仍保留")
    }
}
