import AppKit
import Foundation

// Local reminder schedule, delivery, and inspect line.
extension Companion3D {
    private func confirmReplaceReminder(with proposed: LocalReminder) -> Bool {
        guard let active = activeReminder else { return true }
        let alert = NSAlert()
        alert.messageText = "已有提醒"
        alert.informativeText = Polish.reminderReplacePrompt(kind: active.kind.rawValue, clock: active.targetClock,
            newKind: proposed.kind.rawValue, newClock: proposed.targetClock)
        alert.addButton(withTitle: "取代")
        alert.addButton(withTitle: "取消")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func scheduleReminder(_ r: LocalReminder) {
        guard confirmReplaceReminder(with: r) else { return }
        activeReminder = r
        reminderBanner = nil
        r.save(PetRuntime.defaults)
        if snoozeUntil != nil { scheduleActivity() }
        respond(r.kind.glyph, r.kind.color)
        syncMenu()
        settingsWindow?.reloadReminders()
    }

    @objc func remindRest25() { scheduleReminder(LocalReminder(kind: .rest, fireAt: Date(timeIntervalSinceNow: 25 * 60))) }
    @objc func remindWater45() { scheduleReminder(LocalReminder(kind: .water, fireAt: Date(timeIntervalSinceNow: 45 * 60))) }


    @objc func promptZZZBatteryReminder() {
        if let reminder = ManualEnergyInput.prompt() { scheduleReminder(reminder) }
    }

    @objc func cancelReminder() {
        activeReminder = nil
        reminderBanner = nil
        LocalReminder.clear(PetRuntime.defaults)
        if snoozeUntil != nil { scheduleActivity() }
        syncMenu()
        settingsWindow?.reloadReminders()
    }

    private func deliverReminder(_ reminder: LocalReminder, now: Double, text: String) {
        reminderBanner = (text, now + 60)
        speak(reminder.kind.rawValue, notice: text)
        if emotesEnabled {
            view.emote = EmoteParticle(
                text: reminder.kind.glyph,
                color: reminder.kind.color,
                duration: 3.2,
                startXFrac: 0.78,
                startYFrac: 0.62,
                driftX: 4
            )
        }
        if state == .idle && seat == nil && !quiet && !passThrough && status.interactive && !reduceMotionEnabled {
            let clip = reminder.kind == .zzzBattery ? "greeting" : "look"
            facingLeft = false
            enterState(.action, clip: clip, now: now, autonomous:true)
        }
        syncMenu()
    }

    var canPresentReminder: Bool {
        !desktopMonitor.isScanning && !screensAsleep && shielded == false && refuge == nil &&
            status.interactive && panel?.isVisible == true
    }

    func checkReminders(now: Double, at date: Date = Date()) {
        if let banner = reminderBanner, now >= banner.until {
            reminderBanner = nil
            settingsWindow?.reloadReminders()
        }
        guard let active = activeReminder, date >= active.fireAt else { return }
        let policy = Polish.missedReminderPolicy(kind: active.kind.rawValue,
            overdueSeconds: date.timeIntervalSince(active.fireAt), blocked: !canPresentReminder, alreadyDelivered: false)
        guard policy != .hold else { return }

        var text = active.kind.banner
        if policy == .refreshEnergyFirst && energy.linked && energy.backgroundAllowed {
            if refreshingReminder != active {
                refreshingReminder = active
                energy.refresh(force: true)
            }
            guard !energy.fetching else { return }
            if energy.confirmedFull {
                text = "絕區零電量已回滿"
            } else if energy.error == nil, energy.pause == nil, let snapshot = energy.snapshot {
                text = "手動估算到期 · 同步電量 \(snapshot.current)/\(snapshot.max)"
            }
        }
        activeReminder = nil
        LocalReminder.clear(PetRuntime.defaults)
        defer { settingsWindow?.reloadReminders() }
        guard policy != .skipStale else { return }
        if active.kind == .zzzBattery && energy.linked && energy.confirmedFull && checkHoYoLABFull() {
            // The automatic notification already played the greeting.
            reminderBanner = (text, now + 60)
            return
        }
        deliverReminder(active, now: now, text: text)
    }

    func reminderInspectLine() -> String? {
        if let active = activeReminder {
            if refreshingReminder == active && energy.fetching { return "手動估算到期 · 正在同步電量…" }
            return active.statusLine()
        }
        return reminderBanner?.text
    }

}
