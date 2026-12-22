import AppKit

extension Companion3D {
    func rememberPack(_ url: URL) {
        let defaults = PetRuntime.defaults
        if let current = pack?.rootURL.path, current != url.path {
            defaults.set(current, forKey: "previousPackPath")
        }
        defaults.set(url.path, forKey: "packPath")
    }

    func initialPack(defaults: UserDefaults = PetRuntime.defaults, fallback: [URL]) -> PetPack? {
        var seen = Set<String>()
        let paths = ["packPath", "previousPackPath"].compactMap { defaults.string(forKey: $0) }
        for url in paths.map({ URL(fileURLWithPath: $0) }) + fallback {
            guard seen.insert(url.standardizedFileURL.path).inserted else { continue }
            do {
                let valid = try PetPack(rootURL: url)
                if let first = paths.first, first != url.path {
                    defaults.set(url.path, forKey: "packPath")
                    defaults.removeObject(forKey: "previousPackPath")
                    NSLog("已改用上次可讀的影格包")
                }
                return valid
            } catch {
                NSLog("影格包無法使用，嘗試下一個來源")
                if url.path == paths.first {
                    defaults.removeObject(forKey: "packPath")
                }
            }
        }
        return nil
    }

    func loadStartupPack() -> PetPack? {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--pack"), args.indices.contains(i + 1) {
            do { return try PetPack(rootURL: URL(fileURLWithPath: args[i + 1])) }
            catch {
                fputs("ERROR: 無法讀取或驗證指定的影格包。\n", stderr)
                if testing { return nil }
            }
        }
        let user = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let fallback = [user?.appendingPathComponent("Dereqina3D/pack-pmx-0.5.11"),user?.appendingPathComponent("Dereqina3D/pack"), PetRuntime.resources?.appendingPathComponent("pack")].compactMap { $0 }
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
            } catch { if !retryAfterError(error, startup: true) { break } }
        }
        return nil
    }

    private func retryAfterError(_ error: Error, startup: Bool) -> Bool {
        let alert = NSAlert()
        alert.messageText = startup ? "無法開啟影格包" : "未更換影格包"
        let detail = error is PackIssue ? "影格包內容不符合規格" : "請確認檔案可讀且格式正確"
        alert.informativeText = Polish.packFallbackMessage(detail)
        alert.addButton(withTitle: "回到內建素材")
        alert.addButton(withTitle: "重新選擇…")
        alert.addButton(withTitle: startup ? "結束" : "保留目前版本")
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            restoreBuiltInPack()
            return false
        }
        return response == .alertSecondButtonReturn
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
        guard !checkingPack, let url = promptForPackURL() else { return }
        checkingPack = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try PetPack(rootURL: url) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.checkingPack = false
                switch result {
                case .success(let candidate):
                    let m = candidate.manifest
                    let alert = NSAlert()
                    alert.messageText = "改用「\(m.label)」？"
                    alert.informativeText = "\(m.frameWidth) × \(m.frameHeight)　\(m.fps) fps　\(m.clips.count) 段\n" + candidate.stretchNote
                    alert.addButton(withTitle: "使用此影格包")
                    alert.addButton(withTitle: "取消")
                    if alert.runModal() == .alertFirstButtonReturn { self.installPack(candidate) }
                case .failure(let error):
                    if self.retryAfterError(error, startup: false) { self.choosePackFromMenu() }
                }
            }
        }
    }

    func restoreBuiltInPack() {
        guard let url = PetRuntime.resources?.appendingPathComponent("pack") else {
            showHint("找不到內建影格包，請重新安裝 App。", glyph: .warning, seconds: 4)
            return
        }
        do {
            let loaded = try PetPack(rootURL: url)
            PetRuntime.defaults.removeObject(forKey: "packPath")
            PetRuntime.defaults.removeObject(forKey: "previousPackPath")
            installPack(loaded, persist: false)
            showHint("已還原內建影格包", glyph: .check, seconds: 3)
        } catch {
            showHint("無法還原內建影格包，請重新安裝 App。", glyph: .warning, seconds: 4)
        }
    }
}
