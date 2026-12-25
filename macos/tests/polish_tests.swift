import Foundation

@main
enum PolishTests {
    static func check(_ ok: Bool, _ message: String) {
        if !ok {
            fputs("ERROR: \(message)\n", stderr)
            exit(1)
        }
    }

    static func main() {
        check(!Polish.allowCrossfade(prevFlip: true, nextFlip: false, prevClip: "walk", nextClip: "walk",
                                     instantImpact: false, reduceMotion: false), "opposing walk crossfade blocked")
        check(Polish.allowCrossfade(prevFlip: true, nextFlip: true, prevClip: "walk", nextClip: "stop",
                                    instantImpact: false, reduceMotion: false), "same facing walk can blend")
        check(!Polish.allowCrossfade(prevFlip: false, nextFlip: false, prevClip: "idle", nextClip: "idle",
                                     instantImpact: true, reduceMotion: false), "landing stays instant")
        check(Polish.allowCrossfade(prevFlip: true, nextFlip: true, prevClip: "idle", nextClip: "start",
                                    instantImpact: false, reduceMotion: true), "reduce motion still records a same-facing switch")

        let tiny = Polish.landingCurve(height: 3, impactSpeed: 40, scale: 1)
        check(tiny.skipDrop && tiny.crouch == 0, "2-4 pt drop skips crouch")
        let low = Polish.landingCurve(height: 24, impactSpeed: 80, scale: 1)
        let high = Polish.landingCurve(height: 220, impactSpeed: 640, scale: 1)
        check(low.crouch < high.crouch && low.squash < high.squash, "landing scales with height and speed")
        let a = Polish.landingCurve(height: 109, impactSpeed: 400, scale: 1)
        let b = Polish.landingCurve(height: 111, impactSpeed: 400, scale: 1)
        check(abs(a.flightBlend - b.flightBlend) < 0.12, "no jump across 110 pt")
        check(a.flightBlend < 0.55 && b.flightBlend < 0.70, "flight blend stays continuous")

        var queue = Polish.ActionQueue()
        check(queue.offer("greeting", priority: .user, busy: .autonomous), "user queues over autonomy")
        check(queue.offer("stretch", priority: .user, busy: .autonomous), "pending user action is replaceable")
        check(queue.pending == "stretch", "latest user action wins")
        check(!queue.offer("look", priority: .autonomous, busy: .user), "autonomy cannot override user")
        queue.clear()
        check(queue.pending == nil, "drag hide pack switch clears pending")
        check(Polish.quietAllowsUserClick(quiet: true, interactive: true, passThrough: false), "quiet keeps clicks")
        check(Polish.reduceMotionActive(userPreference: false, systemPreference: true), "system reduce motion honored")
        check(Polish.reduceMotionActive(userPreference: true, systemPreference: false), "user reduce motion honored")
        check(Polish.clampFrameDt(0.125) == 0.125, "8 Hz playback")
        check(!Polish.allowCrossfade(prevFlip: false, nextFlip: false, prevClip: "rightwalk", nextClip: "stop",
                                     instantImpact: false, reduceMotion: false), "native right to left blocked")
        check(Polish.clampFrameDt(2.5) == Polish.maxFrameDt, "sleep dt is clamped")
        check(Polish.clampFrameDt(0.04) == 0.04, "normal dt passes")
        check(Polish.largePoseChange(prevClip: "idle", nextClip: "tuck"), "tuck is a head turn")
        check(!Polish.largePoseChange(prevClip: "idle", nextClip: "look"), "look start stays a small pose")
        check(!Polish.largePoseChange(prevClip: "idle", nextClip: "tilt"), "tilt start stays a small pose")
        check(!Polish.largePoseChange(prevClip: "tilt", nextClip: "idle"), "tilt returns without a large pose cut")
        check(!Polish.largePoseChange(prevClip: "twirl", nextClip: "idle"), "twirl returns without a large pose cut")
        check(Polish.seatedClip("seattilt") && !Polish.largePoseChange(prevClip: "perch", nextClip: "seattilt"),
              "seated tilt stays in the perch pose family")
        check(Polish.largePoseChange(prevClip: "seattilt", nextClip: "idle"), "leaving the sill remains a large pose change")
        check(Polish.dissimilarPose(0.017) && !Polish.dissimilarPose(0.0006), "pose diff shortens blend")

        var vis = Polish.VisibilitySources(asleep: false, manualHide: true, appHide: true, avoidance: false)
        var pass = Polish.PassLayer(manual: true, timed: true, rule: true)
        var life = Polish.AutonomySources(preference: true, quiet: true, batterySaver: true, reduceMotion: false)
        var rules = Polish.resolveRules(vis, pass, life)
        check(!rules.visible && rules.clickThrough && !rules.autonomous, "three layers resolve independently")
        vis.manualHide = false
        rules = Polish.resolveRules(vis, pass, life)
        check(!rules.visible && rules.clickThrough, "clearing manual hide keeps app hide")
        pass.manual = false
        rules = Polish.resolveRules(vis, pass, life)
        check(rules.clickThrough, "clearing manual pass keeps timed and rule")
        life.quiet = false
        rules = Polish.resolveRules(vis, pass, life)
        check(!rules.autonomous, "clearing quiet keeps battery pause")

        check(Polish.reminderDecision(alreadyActive: true, userConfirmedReplace: false) == .confirmReplace, "active reminder asks")
        let replacement = Polish.reminderReplacePrompt(kind: "water", clock: "21:40", newKind: "rest", newClock: "22:05")
        check(["喝口水", "21:40", "休息一下", "22:05"].allSatisfy { replacement.contains($0) }, "both reminders and deadlines")
        check(Polish.missedReminderPolicy(kind: "water", overdueSeconds: 40 * 60, blocked: false, alreadyDelivered: false) == .skipStale,
              "stale water skipped")
        check(Polish.missedReminderPolicy(kind: "rest", overdueSeconds: 120, blocked: true, alreadyDelivered: false) == .hold,
              "hidden reminder waits")
        check(Polish.missedReminderPolicy(kind: "rest", overdueSeconds: 120, blocked: false, alreadyDelivered: true) == .skipStale,
              "missed reminder fires at most once")
        check(Polish.missedReminderPolicy(kind: "zzzBattery", overdueSeconds: 10, blocked: false, alreadyDelivered: false) == .refreshEnergyFirst,
              "battery reminder refreshes first")

        check(!Polish.validateManualEnergy("", cancelled: false).ok, "empty energy rejected")
        check(!Polish.validateManualEnergy("-3", cancelled: false).ok, "negative energy rejected")
        check(!Polish.validateManualEnergy("240", cancelled: false).ok, "already full rejected")
        check(!Polish.validateManualEnergy("241", cancelled: false).ok, "over 240 rejected")
        let cancel = Polish.validateManualEnergy("80", cancelled: true)
        check(cancel.cancelled && !cancel.ok, "cancel keeps previous")
        let ok = Polish.validateManualEnergy("120", cancelled: false)
        check(ok.ok && ok.assumption.contains("上限 240") && ok.estimate.contains("分後滿"), "valid energy shows assumption")

        check(Polish.freshnessLabel(.firstLoad) == "首次載入", "first load label")
        check(Polish.classifyFreshness(linked: true, fetching: false, hasSnapshot: true, authExpired: false,
                                       offline: false, fetchedAt: 0, now: 20) == .synced, "fresh snapshot synced")
        check(Polish.classifyFreshness(linked: true, fetching: false, hasSnapshot: true, authExpired: false,
                                       offline: true, fetchedAt: 0, now: 20) == .offline, "offline label")
        check(Polish.classifyFreshness(linked: true, fetching: false, hasSnapshot: true, authExpired: true,
                                       offline: false, fetchedAt: 0, now: 20) == .authExpired, "auth expired")
        check(!Polish.mayAnnounceFull(snapshotCurrent: 200, snapshotMax: 240, liveCurrent: 240,
                                      freshness: .offline, alreadyAnnounced: false), "stale offline does not announce full")
        check(!Polish.mayAnnounceFull(snapshotCurrent: 240, snapshotMax: 240, liveCurrent: 240,
                                      freshness: .synced, alreadyAnnounced: true), "full notice does not repeat")
        check(Polish.mayAnnounceFull(snapshotCurrent: 240, snapshotMax: 240, liveCurrent: 240,
                                     freshness: .synced, alreadyAnnounced: false), "fresh confirmed full announces")

        check(!Polish.packPathSafe("../secret"), "path traversal rejected")
        check(!Polish.packPathSafe("/tmp/pack/../../etc"), "nested traversal rejected")
        check(Polish.packPathSafe("/tmp/pack"), "normal pack path allowed")
        check(Polish.packFallbackMessage("資料夾已移動").contains("內建素材"), "fallback copy is actionable")

        check(Rules.morningHour(6) && Rules.morningHour(10) && !Rules.morningHour(11) && !Rules.morningHour(5), "morning hours")
        check(Rules.sleepyHour(23) && Rules.sleepyHour(5) && !Rules.sleepyHour(6) && !Rules.sleepyHour(22), "sleepy hours")
        check(Rules.dayPart(7) == .morning && Rules.dayPart(14) == .day && Rules.dayPart(19) == .evening && Rules.dayPart(1) == .night, "day part")
        check(Rules.dayPart(5, minute: 59) == .night && Rules.dayPart(6, minute: 0) == .morning, "night morning boundary")
        check(Rules.dayPart(10, minute: 59) == .morning && Rules.dayPart(11, minute: 0) == .day, "morning day boundary")
        check(Rules.dayPart(17, minute: 59) == .day && Rules.dayPart(18, minute: 0) == .evening, "day evening boundary")
        check(Rules.dayPart(22, minute: 59) == .evening && Rules.dayPart(23, minute: 0) == .night, "evening night boundary")
        check(Rules.morningGreetDue(hour: 6, minute: 0, today: "2026-12-25", lastGreeted: ""), "first morning greet")
        check(!Rules.morningGreetDue(hour: 6, minute: 0, today: "2026-12-25", lastGreeted: "2026-12-25"), "same day silent")
        check(Rules.morningGreetDue(hour: 10, minute: 59, today: "2026-12-26", lastGreeted: "2026-12-25"), "next morning greet")
        check(!Rules.morningGreetDue(hour: 11, minute: 0, today: "2026-12-26", lastGreeted: "2026-12-25"), "daytime skips morning")
        check(Rules.reminderHoldsSpeech(due: true, bannerVisible: false) &&
              Rules.reminderHoldsSpeech(due: false, bannerVisible: true) &&
              !Rules.reminderHoldsSpeech(due: false, bannerVisible: false), "reminder holds speech")
        check(Rules.awayDrowsyAfter(hour: 23) == 90 && Rules.awayDrowsyAfter(hour: 5) == 90 &&
              Rules.awayDrowsyAfter(hour: 14) == 120, "night drowsy sooner")
        check(Rules.returnClip(contacts: 0, poses: true) == "look" &&
              Rules.returnClip(contacts: 3, poses: true) == "greeting" &&
              Rules.returnClip(contacts: 8, poses: true) == "nuzzle" &&
              Rules.returnClip(contacts: 8, poses: false) == "look", "return clips")
        var lines = LineMemory()
        check(lines.allows("加油"), "first line allowed")
        lines.remember("加油")
        check(!lines.allows("加油") && !lines.allows("小德蕾琪娜不知道喔～"), "line cooldown")
        lines.tick(6.0)
        check(!lines.allows("加油"), "recent line stays blocked")
        check(lines.allows("小德蕾琪娜不知道喔～"), "fresh line after cooldown")
        lines.remember("小德蕾琪娜不知道喔～")
        lines.tick(6.0)
        lines.remember("今天也一起加油")
        lines.tick(6.0)
        check(!lines.allows("加油") && !lines.allows("小德蕾琪娜不知道喔～") && !lines.allows("今天也一起加油"), "last three lines stay blocked")
        check(lines.allows("回來啦"), "fourth line allowed")

        var streak = TapRepeat()
        check(!streak.note("head", now: 0) && !streak.note("head", now: 1) && streak.note("head", now: 2),
              "third same-zone tap teases")
        streak.reset()
        _ = streak.note("head", now: 0)
        _ = streak.note("head", now: 1)
        check(!streak.note("head", now: 4.01), "repeat window expired")
        streak.reset()
        _ = streak.note("head", now: 0)
        _ = streak.note("head", now: 0.4)
        check(!streak.note("coat", now: 0.8) && streak.count == 1, "zone change clears repeat")
        streak.reset()
        check(streak.count == 0, "drag clears repeat")
        check(Rules.repeatTapWindow == 3 && Rules.repeatTapCount == 3 && Rules.lineCooldown == 6, "shared tap numbers")
        check(Rules.holdResigned == 6 && Rules.heldPoseDelay == 0.12, "shared grab numbers")
        check(Rules.lineGroups("leftShoe") == ["leftShoe", "shoe", "general"], "shoe fallback groups")

        var grab = GrabSpeech()
        grab.begin(10)
        check(grab.shortGrab(15.99) && grab.holdEvent(10.05) == nil, "short grab stays lift")
        grab.noteLift(true)
        check(grab.holdEvent(12) == nil, "lift spoken skips struggle")
        check(grab.holdEvent(16) == "hold", "long grab becomes resigned")
        check(grab.releaseEvent(perched: false, now: 16) == "drop", "air release drops")
        check(grab.releaseEvent(perched: true, now: 16) == "perch", "sill release prefers perch")
        grab.end()
        grab.begin(20)
        check(grab.holdEvent(20.20) == "struggle", "unspoken lift can struggle")
        check(grab.releaseEvent(perched: false, now: 21) == "drop", "short release is drop")

        print("PASS polish tests")
    }
}
