import AppKit
import Security

private final class HoYoLABServerBinder: NSObject, NSTextFieldDelegate {
    weak var uid: NSTextField?
    weak var server: NSPopUpButton?
    private var userPicked = false
    init(uid: NSTextField, server: NSPopUpButton) {
        self.uid = uid
        self.server = server
    }
    func applyGuess() {
        guard !userPicked, let uid, let server else { return }
        let role = uid.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = (server.selectedItem?.representedObject as? String) ?? "prod_gf_jp"
        let suggested = ZZZServer.suggested(uid: role, current: current, userPicked: false)
        if let idx = ZZZServer.all.firstIndex(where: { $0.code == suggested }) { server.selectItem(at: idx) }
    }
    func controlTextDidChange(_ obj: Notification) { applyGuess() }
    @objc func serverChanged(_ sender: NSPopUpButton) { userPicked = true }
}

// Only a saved link should start background sync. Testing or cancelling leaves it untouched.
func runHoYoLABLinkForm(_ energy: EnergySession, recovering: Bool = false) -> Bool {
    guard (recovering ? energy.canRecover : energy.canLink) else { return false }
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "連動 HoYoLAB 即時電量"
    alert.informativeText = """
    這是非官方工具，連動可能涉及服務條款與帳號風險。也可改用手動電量估算。請勿輸入密碼。

    「測試連線」和「驗證並連動」都會將 UID、伺服器及 Cookie 憑證 ltuid_v2、ltoken_v2 傳給 HoYoLAB（sg-act-public-api.hoyolab.com）。取消無法撤回已送出的資料。

    測試不儲存。連動成功後，憑證存入鑰匙圈，角色資料與電量存入本機偏好。勾選「僅本次連動」只在記憶體保留資料，退出後即解除。
    """
    if recovering {
        alert.messageText = "重新驗證 HoYoLAB 連動"
        alert.informativeText = """
        無法讀取原憑證。請確認 Mac 已解鎖，或填入同一帳號的兩個 Cookie。請勿輸入 Mac 或遊戲密碼。

        這是非官方工具，連動涉及帳號風險。測試與驗證都會將原角色 UID、伺服器、ltuid_v2 和 ltoken_v2 傳給 HoYoLAB（sg-act-public-api.hoyolab.com）。取消無法撤回已送出的資料。

        測試不儲存。驗證成功後會另存一筆鑰匙圈資料，讀回核對後才切換，保留舊憑證。
        """
    }
    let grid = NSGridView(numberOfColumns: 2, rows: 0)
    grid.rowSpacing = 8
    grid.columnSpacing = 8
    let uid = NSTextField(string: "")
    uid.placeholderString = "遊戲內 UID，例如 13xxxxxxxx"
    let server = NSPopUpButton(frame: .zero, pullsDown: false)
    for s in ZZZServer.all { server.addItem(withTitle: s.title); server.lastItem?.representedObject = s.code }
    if let idx = ZZZServer.all.firstIndex(where: { $0.code == energy.server }) { server.selectItem(at: idx) }
    let ltuid = NSSecureTextField(string: "")
    ltuid.placeholderString = "ltuid_v2"
    let ltoken = NSSecureTextField(string: "")
    ltoken.placeholderString = "ltoken_v2"
    for field in [uid, ltuid, ltoken] { field.widthAnchor.constraint(equalToConstant: 260).isActive = true }
    grid.addRow(with: [NSTextField(labelWithString: "UID（role_id）"), uid])
    grid.addRow(with: [NSTextField(labelWithString: "伺服器"), server])
    grid.addRow(with: [NSTextField(labelWithString: "ltuid_v2"), ltuid])
    grid.addRow(with: [NSTextField(labelWithString: "ltoken_v2"), ltoken])
    let statusLabel = NSTextField(wrappingLabelWithString: " ")
    statusLabel.textColor = .secondaryLabelColor
    statusLabel.widthAnchor.constraint(equalToConstant: 360).isActive = true
    let sessionOnly = NSButton(checkboxWithTitle: "僅本次連動（不存鑰匙圈，退出後即解除）", target: nil, action: nil)
    let stack = NSStackView(views: [grid, sessionOnly, statusLabel])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    stack.frame = NSRect(x: 0, y: 0, width: 410, height: 214)
    alert.accessoryView = stack
    alert.addButton(withTitle: "驗證並連動")
    alert.addButton(withTitle: "測試連線")
    alert.addButton(withTitle: "取消")
    alert.window.initialFirstResponder = recovering ? ltuid : uid
    if recovering {
        uid.stringValue = energy.maskedRole
        uid.isEnabled = false
        server.isEnabled = false
        sessionOnly.isHidden = true
    }

    let binder = HoYoLABServerBinder(uid: uid, server: server)
    defer { withExtendedLifetime(binder) {} }
    uid.delegate = binder
    server.target = binder
    server.action = #selector(HoYoLABServerBinder.serverChanged(_:))
    if !recovering { binder.applyGuess() }

    func inputs() -> (String, String, String, String)? {
        let role = recovering ? energy.role : uid.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !role.isEmpty, role.allSatisfy({ $0.isASCII && $0.isNumber }),
              let (finalID, token) = HoYoLABZZZ.credentials(id: ltuid.stringValue, token: ltoken.stringValue)
        else { return nil }
        let code = ZZZServer.saved((server.selectedItem?.representedObject as? String) ?? "prod_gf_jp")
        return (role, code, finalID, token)
    }

    var controls: [NSControl] = [ltuid, ltoken, alert.buttons[0], alert.buttons[1]]
    if !recovering { controls += [uid, server, sessionOnly] }
    var pending = false
    var cancelVerification: (() -> Void)?
    var saved = false
    defer {
        if pending {
            pending = false
            cancelVerification?()
        }
        ltuid.stringValue = ""
        ltoken.stringValue = ""
    }
    while true {
        let response = alert.runModal()
        if saved { return true }
        guard !pending, response == .alertFirstButtonReturn || response == .alertSecondButtonReturn else { return false }
        guard let (role, code, id, token) = inputs() else {
            statusLabel.stringValue = "請檢查數字 UID 和兩個連動欄位，不需輸入密碼。"
            statusLabel.textColor = .systemRed
            continue
        }
        pending = true
        controls.forEach { $0.isEnabled = false }
        statusLabel.stringValue = "正在驗證 HoYoLAB…"
        statusLabel.textColor = .secondaryLabelColor
        cancelVerification = energy.verify(role: role, server: code, id: id, token: token, recovering: recovering) { [weak energy] result in
            guard pending, let energy else { return }
            defer {
                pending = false
                controls.forEach { $0.isEnabled = true }
            }
            do {
                let note = try result.get()
                if response == .alertSecondButtonReturn {
                    statusLabel.stringValue = "連線成功 · 電量 \(note.current)/\(note.max)（尚未儲存）"
                    statusLabel.textColor = .systemGreen
                    return
                }
                if recovering {
                    try energy.recover(role: role, server: code, id: id, token: token, verified: note)
                } else {
                    try energy.link(role: role, server: code, id: id, token: token, verified: note, remember: sessionOnly.state != .on)
                }
                saved = true
                if NSApp.modalWindow === alert.window { NSApp.stopModal(withCode: .OK) }
            } catch {
                switch error {
                case _ where recovering && !(error is ZZZNoteError):
                    statusLabel.stringValue = "未能儲存並核對新憑證。原連動資料已保留，請稍後再試。"
                case PetKeychain.Failure.status(errSecUserCanceled):
                    statusLabel.stringValue = "HoYoLAB 驗證成功。已取消儲存，可勾選「僅本次連動」。"
                case PetKeychain.Failure.status(errSecAuthFailed), PetKeychain.Failure.status(errSecInteractionNotAllowed):
                    statusLabel.stringValue = "HoYoLAB 驗證成功。Mac 鑰匙圈未授權，可勾選「僅本次連動」。"
                case is PetKeychain.Failure:
                    statusLabel.stringValue = "HoYoLAB 驗證成功，鑰匙圈未儲存。可勾選「僅本次連動」。"
                default:
                    statusLabel.stringValue = (error as? ZZZNoteError ?? .network).localizedDescription
                }
                statusLabel.textColor = .systemRed
            }
        }
    }
}
