import Foundation

extension Companion3D {
    func nextLifeAction() -> String {
        let nowDate = PetRuntime.now()
        let comps = PetRuntime.calendar().dateComponents([.year, .month, .day, .hour], from: nowDate)
        let hour = comps.hour ?? 12

        // Morning (06:00-10:59): greet once on first morning appearance of the day.
        if Rules.morningHour(hour) {
            let dayKey = String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
            if PetRuntime.defaults.string(forKey: "pet.lastMorningGreetDay") != dayKey {
                PetRuntime.defaults.set(dayKey, forKey: "pet.lastMorningGreetDay")
                speak("morning")
                life.remember("greeting")
                return "greeting"
            }
        }

        return life.pick(rnd01: PetRuntime.random(0...1), hour: hour, contacts: social.contacts,
                             stretch: pack.stretchEnabled, poses: pack.hasPoses, idleAway: social.away)
    }
}
