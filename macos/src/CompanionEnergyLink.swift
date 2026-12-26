import AppKit
import Foundation

// HoYoLAB timer, full-charge notice, and energy hint.
extension Companion3D {
    func stopEnergyTimer() {
        hoyolabTimer?.invalidate()
        hoyolabTimer = nil
    }

    func startHoYoLABIfLinked() {
        guard energy.linked, !testing else { return }
        energy.updated = { [weak self] in
            self?.checkHoYoLABFull()
            self?.syncMenu()
            self?.settingsWindow?.updateEnergyStatus()
        }
        updateEnergySchedule()
    }

    func updateEnergySchedule() {
        guard energy.linked, !testing else { return }
        let wasFetching = energy.fetching
        energy.setHidden(shielded != false || refuge != nil || snoozeUntil != nil)
        if wasFetching && !energy.fetching {
            refreshingReminder = nil
            settingsWindow?.updateEnergyStatus()
        }
        guard !screensAsleep, energy.backgroundAllowed, energy.updated != nil else {
            stopEnergyTimer()
            return
        }
        guard hoyolabTimer == nil else { return }
        let t = Timer(timeInterval: 30, target: self, selector: #selector(hoyolabTick), userInfo: nil, repeats: true)
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        hoyolabTimer = t
        energy.refresh()
        settingsWindow?.updateEnergyStatus()
    }

    @objc func toggleOffline() {
        energy.setOffline(!energy.offline)
        refreshingReminder = nil
        clearEnergyHint()
        updateEnergySchedule()
        checkReminders(now:PetRuntime.uptime())
        settingsWindow?.reloadReminders()
        syncMenu()
    }

    @objc func toggleHiddenSync() {
        energy.setPauseWhenHidden(!energy.pauseWhenHidden)
        if !energy.fetching { refreshingReminder = nil }
        updateEnergySchedule()
        settingsWindow?.reloadReminders()
        syncMenu()
    }

    @objc func hoyolabTick() {
        guard energy.linked, !screensAsleep, energy.backgroundAllowed else { return }
        energy.refresh()
        checkHoYoLABFull()
        if statusItem?.button != nil { syncMenu() }
    }

    @discardableResult
    func checkHoYoLABFull() -> Bool {
        let pending = activeReminder.map { $0.kind == .zzzBattery && $0.fireAt <= Date() } ?? false
        guard let maximum = energy.consumeFullNotice(visible: canPresentReminder && !pending) else { return false }
        if emotesEnabled {
            view.emote = EmoteParticle(text: "⚡️", color: PetIcons.lime, duration: 3.2, startXFrac: 0.78, startYFrac: 0.62, driftX: 4)
        }
        speak("full", notice: "絕區零電量已回滿（\(maximum)/\(maximum)）", full: true)
        if state == .idle && seat == nil && !quiet && !passThrough && !reduceMotionEnabled {
            facingLeft = false
            enterState(.action, clip: "greeting", now: PetRuntime.uptime(), autonomous:true)
        }
        return true
    }

    @objc func refreshHoYoLABFromMenu() {
        guard !screensAsleep, energy.canRefresh else { return }
        let requiresConsent = energy.pause != nil
        if requiresConsent {
            let alert = NSAlert()
            alert.messageText = "允許桌寵讀取已儲存的連動資料？"
            alert.informativeText = "macOS 可能要求登入鑰匙圈的密碼。舊版資料可能需要多次授權。同步成功後會合併儲存並驗證，保留舊資料。取消後會暫停同步，其他桌寵功能不受影響。"
            alert.addButton(withTitle: "繼續")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        energy.refresh(userInitiated: true, confirmedKeychain: requiresConsent)
        settingsWindow?.updateEnergyStatus()
    }

    private func clearEnergyHint() {
        lastBatteryPillAt = 0
        if hintView?.glyph == .battery {
            talking = false
            hintPanel?.orderOut(nil)
            hintView?.batteryFraction = nil
            hintHideAt = 0
        }
    }

    @objc func unlinkHoYoLAB() {
        guard energy.linked || energy.needsCleanup else { return }
        if energy.linked {
            let alert = NSAlert()
            alert.messageText = "解除目前帳號 \(energy.maskedRole)？"
            alert.informativeText = energy.temporary
                ? "將清除本次連動資料和電量快照。更換帳號需重新連動。"
                : "將停止同步，清除此裝置上的連動憑證與電量快照。更換帳號或改用僅本次連動，請在清除後重新連動。"
            alert.addButton(withTitle:"取消")
            alert.addButton(withTitle:"解除並清除").hasDestructiveAction = true
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        refreshingReminder = nil
        stopEnergyTimer()
        let result = energy.unlink()
        energy.updated = nil
        clearEnergyHint()
        reminderBanner = nil
        view.emote = nil
        settingsWindow?.reloadReminders()
        if !result.ok {
            showHint(result.error, glyph: .info, seconds: 5)
        }
        syncMenu()
    }

    @objc func setupHoYoLAB() {
        guard runHoYoLABLinkForm(energy) else { return }
        clearEnergyHint()
        startHoYoLABIfLinked()
        settingsWindow?.reload()
        syncMenu()
    }

}
