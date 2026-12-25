import Foundation

extension Companion3D {
    func localClock() -> (year: Int, month: Int, day: Int, hour: Int, minute: Int) {
        let comps = PetRuntime.calendar().dateComponents([.year, .month, .day, .hour, .minute], from: PetRuntime.now())
        return (comps.year ?? 0, comps.month ?? 0, comps.day ?? 0, comps.hour ?? 12, comps.minute ?? 0)
    }

    func localDayKey() -> String {
        let clock = localClock()
        return String(format: "%04d-%02d-%02d", clock.year, clock.month, clock.day)
    }

    func reminderHoldsSpeech() -> Bool {
        let due = activeReminder.map { PetRuntime.now() >= $0.fireAt } ?? false
        return Rules.reminderHoldsSpeech(due: due, bannerVisible: reminderBanner != nil)
    }

    @discardableResult
    func maybeMorningGreet(now: Double) -> Bool {
        if reminderHoldsSpeech() || !status.interactive || refuge != nil { return false }
        let clock = localClock()
        let day = localDayKey()
        let last = PetRuntime.defaults.string(forKey: "pet.lastMorningGreetDay") ?? ""
        guard Rules.morningGreetDue(hour: clock.hour, minute: clock.minute, today: day, lastGreeted: last) else {
            return false
        }
        // Keep the day unmarked until the line actually appears, so cooldown
        // or a missing bubble can retry later the same morning.
        guard speak("morning") else { return false }
        PetRuntime.defaults.set(day, forKey: "pet.lastMorningGreetDay")
        life.remember("greeting")
        if state == .idle && seat == nil && canAutonomous {
            enterState(.action, clip: "greeting", now: now, autonomous: true)
        }
        return true
    }

    func nextLifeAction() -> String {
        let hour = localClock().hour
        if maybeMorningGreet(now: PetRuntime.uptime()) { return "greeting" }
        var pick = life.pick(rnd01: PetRuntime.random(0...1), hour: hour, contacts: social.contacts,
                             stretch: pack.stretchEnabled, poses: pack.hasPoses, idleAway: social.away,
                             tilt: pack.hasClip("tilt"), twirl: pack.hasClip("twirl"))
        if (pick == "tilt" && !pack.hasClip("tilt")) || (pick == "twirl" && !pack.hasClip("twirl")) { pick = "look" }
        return pick
    }
}
