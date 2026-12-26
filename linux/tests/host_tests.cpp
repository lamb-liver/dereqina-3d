#include "../../shared/companion.hpp"
#include "../../shared/energy.hpp"
#include "../../shared/motion.hpp"
#include "../../shared/physics.hpp"
#include "../../shared/pack.hpp"
#include "../../shared/polish.hpp"
#include "../../shared/rules.hpp"
#include "../../shared/dialogue_file.hpp"
#include "../../shared/pack_catalog.hpp"
#include "../../shared/crypto.hpp"
#include <chrono>
#include <filesystem>
#include "../../shared/product.hpp"
#include "../../shared/safety.hpp"
#include "../../shared/shield.hpp"
#include <cmath>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <functional>
#include <map>
#include <string>
#include <vector>

static int fail(const char* msg) {
    std::fprintf(stderr, "ERROR: %s\n", msg);
    return 1;
}

int main(int argc, char** argv) {
    static const auto scratch = std::filesystem::temp_directory_path() /
        ("dereqina-host-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    std::filesystem::create_directories(scratch);
    std::string pack = argc > 1 ? argv[1] : "../macos/pack";
    std::string extras = argc > 2 ? argv[2] : "../macos/Extras";
    Companion pet;
    if (!pet.loadPack(pack, extras)) {
        std::fprintf(stderr, "ERROR: %s\n", pet.pack.error.c_str());
        return 1;
    }
    std::string report = pet.selfTest();
    if (report.find("ERROR:") != std::string::npos || report.find("PASS") == std::string::npos) {
        std::fputs(report.c_str(), stderr);
        return 1;
    }
    if (pet.pack.specCount() != 29) {
        std::fprintf(stderr, "ERROR: expected 29 clips, got %d\n", pet.pack.specCount());
        return 1;
    }
    ZZZNote note;
    std::string err;
    if (!parseZZZNote("{\"retcode\":0,\"data\":{\"energy\":{\"progress\":{\"current\":80,\"max\":240},\"restore\":57600}}}", note, err) ||
        note.current != 80 || note.max != 240) {
        return fail("parse note");
    }
    EnergySnapshot snap{"1000000001", "prod_gf_us", 80, 240, 57600, 0};
    auto live = snap.live(0);
    if (live.current != 80 || !live.secondsToFull) return fail("live energy");
    DropPlan plan(DropCause::Release, 200, 1, 40, 31, 100, 80, 0, 1800);
    if (plan.duration() <= 0 || plan.remaining(0) < 199) return fail("drop plan");
    if (touchZone(0.5, 0.9, false) != PetTouch::Head || touchZone(0.2, 0.1, false) != PetTouch::LeftShoe)
        return fail("touch zones");
    if (Rules::zoneAt(0.5, 0.9, false) != PetTouch::Head || Rules::zoneAt(0.2, 0.1, false) != PetTouch::LeftShoe)
        return fail("shared zone rule");
    if (std::string(Rules::zoneName(PetTouch::Head)) != "head") return fail("zone name");
    {
        HitZones beret;
        beret.standBeretY = 0.80;
        beret.seatBeretY = 0.63;
        if (!beret.hasBeret()) return fail("built-in beret enabled");
        if (touchZone(0.5, 0.90, false, beret) != PetTouch::Beret) return fail("stand beret hit");
        if (touchZone(0.5, 0.80, false, beret) != PetTouch::Beret) return fail("stand brim belongs to beret");
        if (touchZone(0.5, 0.799, false, beret) != PetTouch::Head) return fail("stand brim to head");
        if (touchZone(0.5, 0.765, false, beret) != PetTouch::Head) return fail("stand head stays head");
        if (touchZone(0.5, 0.70, true, beret) != PetTouch::Beret) return fail("seat beret hit");
        if (touchZone(0.5, 0.63, true, beret) != PetTouch::Beret) return fail("seat brim belongs to beret");
        if (touchZone(0.5, 0.629, true, beret) != PetTouch::Head) return fail("seat brim to head");
        if (touchZone(0.5, 0.57, true, beret) != PetTouch::Head) return fail("seat head stays head");
        HitZones legacy;
        if (legacy.hasBeret() || touchZone(0.5, 0.90, false, legacy) != PetTouch::Head)
            return fail("missing beret keeps head");
        if (std::string(Rules::zoneName(PetTouch::Beret)) != "beret") return fail("beret zone name");
        if (std::string(touchReply(PetTouch::Beret)) != "nuzzle" ||
            std::string(touchReply(PetTouch::Head)) != "nuzzle")
            return fail("hat and head taps still nuzzle");
        if (!headPatZone(PetTouch::Head) || !headPatZone(PetTouch::Beret) ||
            headPatZone(PetTouch::Coat) || headPatZone(PetTouch::Shoulder))
            return fail("hat counts as head pat");
        if (!headPatZone(touchZone(0.5, 0.88, false, beret)) ||
            !headPatZone(touchZone(0.5, 0.68, true, beret)))
            return fail("canonical pat points stay in the head band");
        Rules::TapRepeat streak;
        if (streak.note("head", 0) || streak.note("head", 1.0) || !streak.note("head", 2.0))
            return fail("third same-zone tap teases");
        streak.reset();
        streak.note("head", 0);
        streak.note("head", 1.0);
        if (streak.note("head", 4.01)) return fail("repeat window expired");
        streak.reset();
        streak.note("head", 0);
        streak.note("head", 0.4);
        if (streak.note("coat", 0.8) || streak.count != 1) return fail("zone change clears repeat");
        streak.reset();
        if (streak.count != 0) return fail("drag clears repeat");
    }
    if (!Rules::morningHour(6) || !Rules::morningHour(10) || Rules::morningHour(11) || Rules::morningHour(5))
        return fail("morning hours");
    if (!Rules::sleepyHour(23) || !Rules::sleepyHour(5) || Rules::sleepyHour(6) || Rules::sleepyHour(22))
        return fail("sleepy hours");
    if (Rules::dayPart(7) != Rules::DayPart::Morning || Rules::dayPart(14) != Rules::DayPart::Day ||
        Rules::dayPart(19) != Rules::DayPart::Evening || Rules::dayPart(1) != Rules::DayPart::Night)
        return fail("day part");
    if (Rules::dayPart(5, 59) != Rules::DayPart::Night || Rules::dayPart(6, 0) != Rules::DayPart::Morning)
        return fail("night morning boundary");
    if (Rules::dayPart(10, 59) != Rules::DayPart::Morning || Rules::dayPart(11, 0) != Rules::DayPart::Day)
        return fail("morning day boundary");
    if (Rules::dayPart(17, 59) != Rules::DayPart::Day || Rules::dayPart(18, 0) != Rules::DayPart::Evening)
        return fail("day evening boundary");
    if (Rules::dayPart(22, 59) != Rules::DayPart::Evening || Rules::dayPart(23, 0) != Rules::DayPart::Night)
        return fail("evening night boundary");
    if (!Rules::morningGreetDue(6, 0, "2026-12-25", "") || Rules::morningGreetDue(6, 0, "2026-12-25", "2026-12-25") ||
        !Rules::morningGreetDue(10, 59, "2026-12-26", "2026-12-25") || Rules::morningGreetDue(11, 0, "2026-12-26", "2026-12-25"))
        return fail("morning greet once per day");
    if (!Rules::reminderHoldsSpeech(true, false) || !Rules::reminderHoldsSpeech(false, true) ||
        Rules::reminderHoldsSpeech(false, false))
        return fail("reminder holds speech");
    if (Rules::awayDrowsyAfter(23) != 90.0 || Rules::awayDrowsyAfter(5) != 90.0 || Rules::awayDrowsyAfter(14) != 120.0)
        return fail("night drowsy sooner");
    if (std::string(Rules::returnClip(0, true)) != "look" || std::string(Rules::returnClip(3, true)) != "greeting" ||
        std::string(Rules::returnClip(8, true)) != "nuzzle" || std::string(Rules::returnClip(8, false)) != "look")
        return fail("return clips");
    {
        Rules::LineMemory lines;
        if (!lines.allows("加油")) return fail("first line allowed");
        lines.remember("加油");
        if (lines.allows("加油") || lines.allows("小德蕾琪娜不知道喔～")) return fail("line cooldown");
        lines.tick(6.0);
        if (lines.allows("加油")) return fail("recent line stays blocked");
        if (!lines.allows("小德蕾琪娜不知道喔～")) return fail("fresh line after cooldown");
        lines.remember("小德蕾琪娜不知道喔～");
        lines.tick(6.0);
        lines.remember("今天也一起加油");
        lines.tick(6.0);
        if (lines.allows("加油") || lines.allows("小德蕾琪娜不知道喔～") || lines.allows("今天也一起加油"))
            return fail("last three lines stay blocked");
        if (!lines.allows("回來啦")) return fail("fourth line allowed");
    }
    {
        Rules::GrabSpeech grab;
        grab.begin(10);
        if (!grab.shortGrab(15.99) || grab.holdEvent(10.05) != "") return fail("short grab stays lift");
        grab.noteLift(true);
        if (!grab.holdEvent(12).empty()) return fail("lift spoken skips struggle");
        if (grab.holdEvent(16) != "hold") return fail("long grab becomes resigned");
        if (grab.releaseEvent(false, 16) != "drop") return fail("air release drops");
        if (grab.releaseEvent(true, 16) != "perch") return fail("sill release prefers perch");
        grab.end();
        grab.begin(20);
        if (grab.holdEvent(20.20) != "struggle") return fail("unspoken lift can struggle");
        if (grab.releaseEvent(false, 21) != "drop") return fail("short release is drop");
        if (Rules::kHoldResigned != 6.0 || Rules::kLineCooldown != 6.0) return fail("grab numbers");
        if (Rules::lineGroups("struggle").front() != "struggle" || Rules::lineGroups("hold").back() != "general")
            return fail("grab line groups");
    }
    if (pet.pack.characterId != "dereqina") return fail("character id");
    if (std::abs(pet.pack.hitZones.standHeadY - 0.765) > 1e-9) return fail("character hit zones");
    if (!pet.pack.hitZones.hasBeret() || std::abs(pet.pack.hitZones.standBeretY - 0.80) > 1e-9 ||
        std::abs(pet.pack.hitZones.seatBeretY - 0.63) > 1e-9)
        return fail("built-in beret zones");
    if (touchZone(0.5, 0.90, false, pet.pack.hitZones) != PetTouch::Beret ||
        touchZone(0.5, 0.78, false, pet.pack.hitZones) != PetTouch::Head)
        return fail("pack stand beret split");
    if (touchZone(0.5, 0.70, true, pet.pack.hitZones) != PetTouch::Beret ||
        touchZone(0.5, 0.60, true, pet.pack.hitZones) != PetTouch::Head)
        return fail("pack seat beret split");
    DropPlan seatedDrop(DropCause::LostSupport, 180, 1, 40, 0, 100, 80, 0, 1800);
    if (seatedDrop.pose(0) >= 12) return fail("seated fall starts from the sit pose");
    if (seatedDrop.pose(0.20) < 15) return fail("seated fall reaches half-standing by 0.2s");

    if (walkEaseFactor(0.04, 2.0) >= 0.25) return fail("easing start");
    if (walkEaseFactor(0.40, 2.0) < 0.98) return fail("easing cruise");
    if (walkEaseFactor(1.2, 0.05) >= 0.30) return fail("easing stop");
    if (std::abs(stridePlaybackRate(25.3, 50.6) - 0.5) > 0.02) return fail("stride sync");
    for (double speed : {0.16, 0.18, 1.0}) {
        if (std::abs(stridePlaybackRate(-speed * 50.6, 50.6) - speed) > 1e-9) return fail("slow stride sync");
    }
    if (stridePlaybackRate(0, 50.6) != 0.12) return fail("minimum stride rate");
    if (edgeApproachFactor(8, 144) >= 0.55) return fail("edge decelerate");
    if (crossfadeSeconds(false) < 0.14 || crossfadeSeconds(false) > 0.22) return fail("crossfade window");
    if (crossfadeSeconds(false, true) < 0.10 || crossfadeSeconds(false, true) > 0.14) return fail("gait crossfade window");
    if (crossfadeSeconds(true) != 0) return fail("instant landing cut");
    if (std::abs(crossfadeSeconds(false, true, true) - 0.06) > 1e-9) return fail("large pose uses one frame");
    if (!Polish::largePoseChange("idle", "start") || !Polish::largePoseChange("idle", "sit")) return fail("large pose change");
    if (Polish::largePoseChange("idle", "look")) return fail("small pose keeps longer blend");
    if (!Polish::largePoseChange("idle", "tuck") || !Polish::largePoseChange("tuck", "idle")) return fail("tuck return is a head turn");
    if (!Polish::dissimilarPose(0.017) || Polish::dissimilarPose(0.0006)) return fail("pose diff blend gate");

    TurnGate gate;
    if (gate.request(true, 0.05)) return fail("turn should settle");
    if (!gate.request(true, 0.20) || !gate.facingLeft) return fail("turn completes");
    GazeHysteresis gaze;
    if (gaze.observe(0.02) != 0) return fail("gaze deadzone");
    if (gaze.observe(-0.20) != -1) return fail("gaze commit");
    if (gaze.observe(-0.02) != -1) return fail("gaze hysteresis");
    if (gaze.observe(0.05) != 0) return fail("gaze returns to center past release");
    SocialState social;
    int center = social.lookIndex(0, 0, 1.0 / 15.0, 0);
    if (center != 22) return fail("gaze center pose");
    for (int i = 0; i < 20; i++) social.lookIndex(0, 0, 1.0 / 15.0, 0);
    if (social.lookIndex(0, 0, 1.0 / 15.0, 0) != 22) return fail("gaze stays centered");

    LandingSquash squash;
    squash.impact(640, 1);
    if (!(squash.scaleY < 0.97 && squash.scaleX > 1.0)) return fail("squash plant");
    SpriteXform xf;
    xf.scaleX = squash.scaleX;
    xf.scaleY = squash.scaleY;
    xf.pivotY = 0.032;
    double ox = 0, oy = 0;
    inverseSprite(0.5, 0.032, xf, ox, oy);
    if (std::abs(ox - 0.5) > 1e-9 || std::abs(oy - 0.032) > 1e-9) return fail("feet stay planted");
    for (int i = 0; i < 90; i++) squash.advance(1.0 / 60.0);
    if (std::abs(squash.scaleY - 1) > 0.02) return fail("squash rebound");

    DragSway sway;
    for (int i = 0; i < 20; i++) sway.advance(900, 1.0 / 60.0, true, 1);
    if (std::abs(sway.angle) <= 2 || std::abs(sway.angle) > 11.01) return fail("drag sway cap");
    for (int i = 0; i < 80; i++) sway.advance(0, 1.0 / 60.0, false, 1);
    if (std::abs(sway.angle) >= 0.4) return fail("drag sway damp");

    PettingDetector petting;
    std::optional<std::string> reply;
    for (int i = 0; i < 18; i++) {
        double x = 0.42 + 0.03 * std::sin(i * 0.7);
        auto hit = petting.sample(x, 0.84, i * 0.05, true, false);
        if (hit) reply = hit;
    }
    if (!reply || *reply != "nuzzle") return fail("petting detection");
    PettingDetector clicky;
    if (clicky.sample(0.5, 0.84, 0.1, true, true)) return fail("petting ignores clicks");

    InactivityWatch idle;
    idle.observe(0, true);
    idle.observe(901, false);
    if (!idle.observe(902, true)) return fail("welcome back");

    BehaviorScheduler life;
    std::string a = life.pick(0.1, 14, 4, true, true, 0);
    std::string b = life.pick(0.1, 14, 4, true, true, 0);
    std::string c = life.pick(0.1, 14, 4, true, true, 0);
    if (a == b || b == c || a == c) return fail("scheduler repeat");
    life.updateMood(2, 0, 0);
    if (life.mood != Mood::Sleepy) return fail("night sleepy mood");
    bool sawTilt = false, sawTwirl = false;
    for (int i = 0; i < 1000; i++) {
        BehaviorScheduler idleNew;
        std::string clip = idleNew.pick(i / 1000.0, 14, 0, true, true, 0, true, true);
        if (clip == "tilt") sawTilt = true;
        if (clip == "twirl") sawTwirl = true;
    }
    if (!sawTilt || !sawTwirl) return fail("standing idle can choose tilt and twirl");
    for (int i = 0; i < 40; i++) {
        BehaviorScheduler idleOld;
        std::string clip = idleOld.pick(i / 40.0, 14, 0, true, true, 0);
        if (clip == "tilt" || clip == "twirl") return fail("missing idle clips stay unused");
    }
    if (!Polish::seatedClip("seattilt") || Polish::largePoseChange("perch", "seattilt"))
        return fail("seattilt stays seated");
    if (Polish::largePoseChange("idle", "tilt") || Polish::largePoseChange("twirl", "idle"))
        return fail("tilt and twirl stay small pose changes");

    Safety::HotkeyChord fresh;
    if (fresh.assigned || !Safety::advertisedLabel(fresh).empty()) return fail("fresh hotkeys unassigned");
    Safety::HotkeyChord chord{true, unsigned('K'), Safety::MacOption | Safety::MacCommand, true, false, "⌥⌘K"};
    if (Safety::advertisedLabel(chord) != "⌥⌘K") return fail("advertise registered hotkey");
    chord.registered = false;
    if (!Safety::advertisedLabel(chord).empty()) return fail("hide unregistered hotkey");
    if (!Safety::macSystemConflict('D', Safety::MacOption | Safety::MacCommand)) return fail("opt-cmd-d conflict");
    if (!Safety::macSystemConflict('H', Safety::MacOption | Safety::MacCommand)) return fail("opt-cmd-h conflict");
    if (Safety::macSystemConflict('K', Safety::MacOption | Safety::MacCommand)) return fail("opt-cmd-k allowed");
    if (Safety::menuTitle("持續滑鼠穿透", chord) != "持續滑鼠穿透") return fail("menu hides dead shortcut");

    auto overlay = Safety::resolveOverlay(true, false, false, false, true, true, false, false);
    if (!overlay.clickThrough || overlay.showHoverBar || !overlay.hoverIgnoresMouse || !overlay.hintIgnoresMouse)
        return fail("click-through covers overlays");
    overlay = Safety::resolveOverlay(false, true, false, false, true, true, false, false);
    if (!overlay.clickThrough || overlay.showHoverBar) return fail("timed pass hides hover");
    overlay = Safety::resolveOverlay(false, false, true, false, true, true, false, false);
    if (!overlay.clickThrough) return fail("rule pass");
    overlay = Safety::resolveOverlay(false, false, false, true, true, false, false, false);
    if (!overlay.hideOverlays || overlay.showHoverBar) return fail("hidden hides overlays");
    overlay = Safety::resolveOverlay(false, false, false, false, true, true, false, false);
    if (!overlay.showHoverBar || overlay.hoverIgnoresMouse) return fail("interactive hover");

    auto insets = Safety::titlebarInsets(Safety::Platform::Mac);
    if (insets.left < 88 || insets.left > 100 || insets.right < 40) return fail("mac titlebar insets");
    if (Safety::seatClearsTitlebar(40, 0, 800, insets)) return fail("traffic light exclusion");
    if (Safety::seatClearsTitlebar(780, 0, 800, insets)) return fail("right control exclusion");
    if (!Safety::seatClearsTitlebar(200, 0, 800, insets)) return fail("safe seat");
    Rect win{0, 0, 800, 500};
    if (!Safety::titlebarStripHit(20, 490, win, insets, true)) return fail("titlebar strip");
    if (Safety::titlebarStripHit(20, 400, win, insets, true)) return fail("below titlebar");

    if (Safety::maskUID("130012341234") != "••••1234") return fail("uid mask");
    if (Safety::maskUID("12") != "**") return fail("short uid mask");
    auto missing = Safety::interpretSecretDelete(false, true, "locked");
    if (!missing.ok || !missing.missing) return fail("missing secret is success");
    auto locked = Safety::interpretSecretDelete(false, false, "keychain locked");
    if (locked.ok || locked.error.empty()) return fail("secret delete error");
    auto leak = Safety::interpretSecretDelete(false, false, "failed cookie: ltoken_v2=secret");
    if (Safety::looksSensitive(leak.error) || leak.error.find("secret") != std::string::npos) return fail("sanitize delete error");
    if (!Safety::staleHoYoLABResponse(1, 2, true) || !Safety::staleHoYoLABResponse(2, 2, false) || Safety::staleHoYoLABResponse(2, 2, true))
        return fail("stale generation");

    Safety::RecoveryState rec;
    rec.hidden = true;
    rec.autoAvoidance = true;
    rec.hideReason = "遊戲或全螢幕避讓中，結束後會自動恢復";
    if (Safety::canRevealCharacter(rec)) return fail("avoidance blocks fake reveal");
    if (Safety::recoverySummary(rec).find("避讓") == std::string::npos) return fail("recovery reason");

    std::vector<Rect> displays{{0, 0, 1000, 800}, {1000, 0, 1000, 800}};
    std::vector<bool> fits{true, true};
    ActivityWindow full;
    full.pid = 7;
    full.bounds = {0, 0, 1000, 800};
    full.game = false;
    full.layer = 0;
    full.onScreen = true;
    auto route = GameShield::destination(7, false, {full}, displays, fits, 0, {}, true);
    if (route.kind != GameShield::Destination::Rest || route.index != 1) return fail("per-screen fullscreen rest");
    ActivityWindow full2 = full;
    full2.bounds = {1000, 0, 1000, 800};
    route = GameShield::destination(7, false, {full, full2}, displays, fits, 0, {}, true);
    if (route.kind != GameShield::Destination::Hidden) return fail("both screens fullscreen hide");

    Product::PassSources pass{true, false, true, false};
    if (!Product::effectivePass(pass) || Product::passAnnotation(pass) != "此 App 仍要求穿透")
        return fail("manual pass annotation");
    pass = Product::clearManualPass(pass);
    if (pass.preferenceManual || !pass.rule || !Product::effectivePass(pass))
        return fail("clearing manual keeps rule");
    pass.timed = true;
    pass = Product::clearTimedPass(pass);
    if (pass.timed || !pass.rule) return fail("timer expiry keeps rule");
    Product::PassSources quiet{true, false, false, true};
    quiet = Product::clearQuietMode(quiet);
    if (!quiet.preferenceManual || !Product::effectivePass(quiet)) return fail("clearing quiet keeps manual");

    Product::LifeSources lifeSrc{true, true, false};
    if (Product::effectiveLife(lifeSrc) || Product::lifeAnnotation(lifeSrc) != "使用電池，暫停自主動作")
        return fail("battery annotation");
    lifeSrc.batteryPause = false;
    if (!Product::effectiveLife(lifeSrc) || !Product::lifeAnnotation(lifeSrc).empty()) return fail("life preference stays");

    auto snapPath = (scratch / "dereqina-product-settings.json").u8string();
    Settings store;
    store.path = snapPath;
    Product::PersistSnapshot persistSnap;
    persistSnap.companionMode = "stay";
    persistSnap.pinned = false;
    persistSnap.lockClickThrough = true;
    persistSnap.followAllSpaces = false;
    persistSnap.approachCursor = true;
    persistSnap.seekSill = false;
    persistSnap.widthPt = 180;
    persistSnap.lastScreenKey = "main";
    persistSnap.lastFraction = 0.4;
    Product::writeSnapshot(store, persistSnap);
    Settings loadedStore;
    loadedStore.load(snapPath);
    auto loaded = Product::readSnapshot(loadedStore);
    if (loaded.companionMode != "stay" || loaded.pinned || !loaded.lockClickThrough || loaded.followAllSpaces)
        return fail("pin pass spaces persist");
    if (!loaded.approachCursor || loaded.seekSill || loaded.widthPt != 180 || loaded.lastScreenKey != "main")
        return fail("split flags and size persist");
    loadedStore.setFlag("pet.explore", true);
    loadedStore.remove("pet.approachCursor");
    loadedStore.remove("pet.seekSill");
    auto migrated = Product::readSnapshot(loadedStore);
    if (!migrated.approachCursor || !migrated.seekSill) return fail("legacy explore migrates");

    Product::HoverMachine hover;
    Product::HoverSample sample;
    sample.allowed = true;
    sample.nearCharacter = true;
    sample.now = 0;
    if (Product::updateHover(hover, sample)) return fail("hover waits");
    sample.now = 0.10;
    if (Product::updateHover(hover, sample)) return fail("fast pass does not reveal");
    sample.nearCharacter = false;
    sample.now = 0.12;
    if (Product::updateHover(hover, sample) || hover.phase != Product::HoverPhase::Idle)
        return fail("leaving before delay cancels");
    sample.nearCharacter = true;
    sample.now = 1.0;
    if (Product::updateHover(hover, sample)) return fail("delay starts again");
    sample.now = 1.31;
    if (!Product::updateHover(hover, sample) || hover.phase != Product::HoverPhase::Visible)
        return fail("reveal after 300ms");
    sample.nearCharacter = false;
    sample.towardBar = true;
    sample.now = 1.40;
    if (!Product::updateHover(hover, sample)) return fail("grace triangle keeps toolbar");
    sample.towardBar = false;
    sample.now = 1.50;
    if (!Product::updateHover(hover, sample) || hover.phase != Product::HoverPhase::Dismissing)
        return fail("hysteresis starts");
    sample.now = 1.60;
    if (!Product::updateHover(hover, sample)) return fail("still visible during hysteresis");
    sample.now = 1.80;
    if (Product::updateHover(hover, sample)) return fail("dismiss after hysteresis");
    hover = {};
    Product::hoverPress(hover, 2);
    if (Product::hoverRelease(hover, 2, false) != -1) return fail("drag out cancels");
    Product::hoverPress(hover, 2);
    if (Product::hoverRelease(hover, 2, true) != 2) return fail("mouseup inside activates");

    Product::IntroGate intro;
    intro.characterVisible = false;
    intro.hiddenByAvoidance = true;
    if (Product::canConsumeIntro(intro)) return fail("hidden intro is not consumed");
    intro.characterVisible = true;
    intro.hiddenByAvoidance = false;
    if (!Product::canConsumeIntro(intro)) return fail("visible intro can be consumed");
    intro.asleep = true;
    if (Product::canConsumeIntro(intro)) return fail("sleep blocks intro");

    if (Product::bundledVersionLabel() != std::string(DEREQINA_PRODUCT) + " · " + DEREQINA_VERSION)
        return fail("version without build suffix");
    if (physicalWidthPx(144, 96) != 144 || int(panelHeight(144)) != 156) return fail("100 percent panel");
    if (physicalWidthPx(144, 120) != 180 || int(panelHeight(180)) != 195) return fail("125 percent panel");
    if (physicalWidthPx(144, 144) != 216 || int(panelHeight(216)) != 234) return fail("150 percent panel");
    if (physicalWidthPx(144, 192) != 288 || int(panelHeight(288)) != 312) return fail("200 percent panel");
    if (physicalWidthPx(108, 120) != 135 || int(panelHeight(135)) != 146) return fail("108 pt at 125 percent");
    if (Product::resetConfirmationText().find("永遠置頂") == std::string::npos) return fail("reset lists pin");
    if (Product::missingScreenMessage() != "原螢幕未連接，移至主螢幕") return fail("actionable missing screen");
    if (Product::loginStatusLabel(Product::LoginKind::RequiresApproval) != "待系統批准") return fail("login approval");
    if (Product::hideShowTitle(true) != "顯示角色") return fail("hide slot toggles");
    Product::StatusInput status;
    if (Product::statusSummary(status) != "原地陪伴 · 主螢幕") return fail("default status");
    status.hiddenManual = true;
    status.hideMinutesLeft = 15;
    if (Product::statusSummary(status) != "已收起 · 15 分鐘後顯示") return fail("timed hide status");
    if (Product::recoveryAction(status) != "顯示角色") return fail("hidden recovery");

    Companion persist;
    persist.host = nullptr;
    persist.platform = Safety::Platform::Linux;
    persist.approachCursor = true;
    persist.seekSill = false;
    persist.pinned = false;
    persist.lockClickThrough = true;
    persist.mode = CompanionMode::Stay;
    persist.prefs.path = (scratch / "dereqina-companion-persist.json").u8string();
    persist.savePrefs();
    Companion restored;
    restored.loadPrefs((scratch / "dereqina-companion-persist.json").u8string());
    if (restored.approachCursor != true || restored.seekSill != false || restored.pinned || !restored.lockClickThrough)
        return fail("companion persistence round-trip");
    if (restored.mode != CompanionMode::Stay) return fail("companion mode persist");

    if (!Polish::allowCrossfade(true, false, "walk", "walk", false, false)) { /* expected block */ }
    else return fail("opposing walk crossfade");
    if (!Polish::allowCrossfade(true, true, "walk", "stop", false, false)) return fail("same facing blend");
    if (Polish::allowCrossfade(false, false, "rightwalk", "stop", false, false) ||
        Polish::allowCrossfade(false, false, "walk", "rightwalk", false, false))
        return fail("opposite dedicated gait frames must not blend");
    if (!Polish::allowCrossfade(true, false, "walk", "rightstop", false, false))
        return fail("mirrored walk and dedicated stop face the same way");
    if (!Polish::largePoseChange("walk", "stop")) return fail("stop is a large pose change");
    if (!Polish::allowCrossfade(true, true, "idle", "start", false, true)) return fail("reduce motion keeps switch record");
    auto tiny = Polish::landingCurve(3, 40, 1);
    if (!tiny.skipDrop) return fail("low drop skip");
    auto lowLand = Polish::landingCurve(24, 80, 1);
    auto highLand = Polish::landingCurve(220, 640, 1);
    if (!(lowLand.crouch < highLand.crouch && lowLand.squash < highLand.squash)) return fail("landing scale");
    auto nearA = Polish::landingCurve(109, 400, 1);
    auto nearB = Polish::landingCurve(111, 400, 1);
    if (std::abs(nearA.flightBlend - nearB.flightBlend) >= 0.12) return fail("110 pt landing jump");

    Polish::ActionQueue queue;
    if (!queue.offer("greeting", Polish::ActionPriority::User, Polish::ActionPriority::Autonomous)) return fail("queue user");
    if (!queue.offer("stretch", Polish::ActionPriority::User, Polish::ActionPriority::Autonomous) || queue.pending != "stretch")
        return fail("replace pending");
    if (queue.offer("look", Polish::ActionPriority::Autonomous, Polish::ActionPriority::User)) return fail("autonomy overrides user");
    queue.clear();
    if (queue.pending) return fail("clear pending");
    if (!Polish::quietAllowsUserClick(true, true, false)) return fail("quiet clicks");
    if (Polish::quietAllowsAutonomy(true, true, false, false, false)) return fail("quiet autonomy");
    if (!Polish::reduceMotionActive(false, true) || !Polish::reduceMotionActive(true, false)) return fail("reduce motion sources");
    if (Polish::clampFrameDt(2.5) != Polish::kMaxFrameDt) return fail("dt clamp");

    Polish::VisibilitySources vis{false, true, true, false};
    Polish::PassLayer passLayer{true, true, true};
    Polish::AutonomySources lifeLayer{true, true, true, false};
    auto rules = Polish::resolveRules(vis, passLayer, lifeLayer);
    if (rules.visible || !rules.clickThrough || rules.autonomous) return fail("three layer resolve");
    vis.manualHide = false;
    rules = Polish::resolveRules(vis, passLayer, lifeLayer);
    if (rules.visible || !rules.clickThrough) return fail("clear hide keeps app hide");
    passLayer.manual = false;
    rules = Polish::resolveRules(vis, passLayer, lifeLayer);
    if (!rules.clickThrough) return fail("clear manual keeps timed/rule");
    lifeLayer.quiet = false;
    rules = Polish::resolveRules(vis, passLayer, lifeLayer);
    if (rules.autonomous) return fail("clear quiet keeps battery");

    if (Polish::reminderDecision(true, false) != Polish::ReminderDecision::ConfirmReplace) return fail("reminder confirm");
    if (Polish::reminderReplacePrompt("water", "21:40").find("喝口水") == std::string::npos) return fail("replace prompt");
    if (Polish::missedReminderPolicy("water", 40 * 60, false, false) != Polish::MissedReminder::SkipStale) return fail("stale water");
    if (Polish::missedReminderPolicy("rest", 120, true, false) != Polish::MissedReminder::Hold) return fail("held reminder");
    if (Polish::missedReminderPolicy("rest", 120, false, true) != Polish::MissedReminder::SkipStale) return fail("dedupe reminder");
    if (Polish::missedReminderPolicy("zzzBattery", 10, false, false) != Polish::MissedReminder::RefreshEnergyFirst)
        return fail("battery refresh first");

    if (Polish::validateManualEnergy("", false).ok) return fail("empty energy");
    if (Polish::validateManualEnergy("-3", false).ok) return fail("negative energy");
    if (Polish::validateManualEnergy("240", false).ok) return fail("full energy");
    if (Polish::validateManualEnergy("241", false).ok) return fail("over energy");
    if (!Polish::validateManualEnergy("80", true).cancelled) return fail("cancel energy");
    auto energyOk = Polish::validateManualEnergy("120", false);
    if (!energyOk.ok || energyOk.assumption.find("上限 240") == std::string::npos) return fail("valid energy");

    if (std::string(Polish::freshnessLabel(Polish::EnergyFreshness::FirstLoad)) != "首次載入") return fail("freshness first");
    if (Polish::classifyFreshness(true, false, true, false, true, 0, 20) != Polish::EnergyFreshness::Offline) return fail("offline freshness");
    EnergySnapshot staleSnap{"1", "prod_gf_jp", 200, 240, 40 * 360, 0};
    if (Polish::mayAnnounceFull(staleSnap, 40 * 360, Polish::EnergyFreshness::Offline, false)) return fail("stale full announce");
    EnergySnapshot fullSnap{"1", "prod_gf_jp", 240, 240, 0, 0};
    if (Polish::mayAnnounceFull(fullSnap, 10, Polish::EnergyFreshness::Synced, true)) return fail("repeat full announce");
    if (!Polish::mayAnnounceFull(fullSnap, 10, Polish::EnergyFreshness::Synced, false)) return fail("fresh full announce");

    if (Polish::packPathSafe("../secret") || Polish::packPathSafe("/tmp/pack/../../etc")) return fail("pack traversal");
    if (!Polish::packPathSafe("/tmp/pack")) return fail("safe pack path");
    {
        auto persistPath = (scratch / "dereqina-atomic-settings.json").u8string();
        Settings atomic;
        atomic.path = persistPath;
        atomic.setStr("keep", "old");
        atomic.save();
        atomic.setStr("keep", "new");
        atomic.save();
        Settings reread;
        if (!reread.load(persistPath) || reread.str("keep") != "new") return fail("atomic settings save");
        std::ifstream leftover(std::filesystem::u8path(persistPath + ".tmp"));
        if (leftover) return fail("settings tmp leftover");
    }
    PetPack bad;
    if (bad.load((scratch / "dereqina-missing-pack-dir").u8string(), extras)) return fail("missing pack dir");
    // 2x2 -> 1x1 samples the midpoint of all four neighbours.
    {
        RgbaImage image{2, 2, {20,40,60,255, 40,60,80,255, 60,80,100,255, 80,100,120,255}};
        Canvas c;
        c.resize(1, 1);
        c.blitScaled(image, false, 1, false);
        if (c.px != std::vector<uint8_t>{90,70,50,255}) return fail("scaled midpoint");
        for (int i = 3; i < 16; i += 4) image.px[i] = 0;
        c.blitScaled(image, true, .5, true);
        if (c.px != std::vector<uint8_t>{90,70,50,255}) return fail("transparent sprite preserves background");
        image.px[15] = 255;
        c.clear();
        c.blitScaled(image, true, .5, true);
        if (c.px != std::vector<uint8_t>{10,8,6,31}) return fail("partial alpha must include fourth neighbour");
        c.resize(2, 2);
        c.blitScaled(image, true, 1, false);
        if (c.px[8] != 120 || c.px[11] != 255 || c.px[15] != 0) return fail("scaled horizontal flip");
    }
    PetPack kept;
    if (!kept.load(pack, extras)) return fail("reload good pack");
    if (!kept.hasClip("tilt") || !kept.hasClip("seattilt") || !kept.hasClip("twirl"))
        return fail("new idle clips load");
    if (kept.clip("tilt").spec.frames != 36 || kept.clip("seattilt").spec.frames != 36 ||
        kept.clip("twirl").spec.frames != 48)
        return fail("new idle clip frames");
    if (!kept.clip("tilt").opaque(0, 0.5, 0.5, false, kept.manifest.alphaThreshold))
        return fail("tilt mask");
    if (!kept.clip("seattilt").spec.seated || kept.clip("seattilt").spec.angle != 35)
        return fail("seattilt seated metadata");
    {
        std::ifstream man(pack + "/manifest.json", std::ios::binary);
        std::string manText((std::istreambuf_iterator<char>(man)), std::istreambuf_iterator<char>());
        if (sha256Hex(manText) != "1a90fe627dd028e0fa062be83a3400f8ae04bcd5c8799b110595fa13c58dd16b")
            return fail("pack manifest hash changed");
        std::ifstream extraMan(extras + "/manifest.json");
        std::string extraText((std::istreambuf_iterator<char>(extraMan)), std::istreambuf_iterator<char>());
        if (extraText.find("\"id\": \"tilt\"") == std::string::npos ||
            extraText.find("\"id\": \"seattilt\"") == std::string::npos ||
            extraText.find("\"id\": \"twirl\"") == std::string::npos)
            return fail("extras manifest missing new clips");
        if (extraText.find("\"id\": \"stretch\"") == std::string::npos ||
            extraText.find("\"id\": \"greeting\"") == std::string::npos ||
            extraText.find("\"id\": \"flight\"") == std::string::npos ||
            extraText.find("\"id\": \"wriggle\"") == std::string::npos ||
            extraText.find("\"id\": \"wind\"") == std::string::npos ||
            extraText.find("\"id\": \"boot\"") == std::string::npos ||
            extraText.find("\"id\": \"leftboot\"") == std::string::npos)
            return fail("extras manifest missing overridden clips");
    }
    if (kept.clip("stretch").spec.frames != 69 || kept.clip("greeting").spec.frames != 60 ||
        kept.clip("flight").spec.frames != 18 || kept.clip("wriggle").spec.frames != 24 ||
        kept.clip("wind").spec.frames != 240 || kept.clip("boot").spec.frames != 30 ||
        kept.clip("leftboot").spec.frames != 30)
        return fail("overridden clip frames");
    kept.trimCache();
    if (&kept.clip("missing-clip") != &kept.clip("idle") || kept.clip("idle").images.empty())
        return fail("missing clip must reuse pinned idle after trim");
    if (kept.stretchLimit() >= 0) return fail("overridden stretch stays uncropped");
    {
        auto sameBytes = [](const std::string& a, const std::string& b) {
            std::ifstream fa(a, std::ios::binary), fb(b, std::ios::binary);
            if (!fa || !fb) return false;
            return std::string((std::istreambuf_iterator<char>(fa)), std::istreambuf_iterator<char>()) ==
                   std::string((std::istreambuf_iterator<char>(fb)), std::istreambuf_iterator<char>());
        };
        auto differs = [&](const std::string& a, const std::string& b) { return !sameBytes(a, b); };
        if (!differs(pack + "/frames/stretch/000.png", extras + "/frames/stretch/000.png") ||
            !differs(pack + "/frames/greeting/000.png", extras + "/frames/greeting/000.png") ||
            !differs(pack + "/masks/stretch.deflate", extras + "/masks/stretch.deflate") ||
            !differs(pack + "/masks/greeting.deflate", extras + "/masks/greeting.deflate"))
            return fail("extras overrides must differ from base pack");
        auto brokenRoot = scratch / "dereqina-broken-extras-override";
        std::filesystem::remove_all(brokenRoot);
        std::filesystem::create_directories(brokenRoot);
        std::filesystem::copy(extras, brokenRoot / "Extras", std::filesystem::copy_options::recursive);
        std::ofstream(brokenRoot / "Extras" / "frames" / "stretch" / "000.png", std::ios::binary) << "bad";
        PetPack brokenOverride;
        if (brokenOverride.load(pack, (brokenRoot / "Extras").u8string()))
            return fail("broken extras stretch must fail so override is required");
        std::filesystem::remove_all(brokenRoot);
    }
    {
        auto oldRoot = scratch / "dereqina-old-extras";
        std::filesystem::remove_all(oldRoot);
        std::filesystem::create_directories(oldRoot);
        std::filesystem::copy(extras, oldRoot / "Extras", std::filesystem::copy_options::recursive);
        auto manPath = oldRoot / "Extras" / "manifest.json";
        std::ifstream in(manPath);
        std::string text((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
        in.close();
        auto tiltAt = text.find("\"id\": \"tilt\"");
        if (tiltAt == std::string::npos) return fail("extras manifest missing tilt");
        auto tiltObj = text.rfind('{', tiltAt);
        auto comma = text.rfind(',', tiltObj);
        if (tiltObj == std::string::npos || comma == std::string::npos) return fail("old extras rewrite");
        std::ofstream(manPath) << text.substr(0, comma) << "\n  ]\n}";
        std::filesystem::remove_all(oldRoot / "Extras" / "frames" / "tilt");
        std::filesystem::remove_all(oldRoot / "Extras" / "frames" / "seattilt");
        std::filesystem::remove_all(oldRoot / "Extras" / "frames" / "twirl");
        std::filesystem::remove(oldRoot / "Extras" / "masks" / "tilt.deflate");
        std::filesystem::remove(oldRoot / "Extras" / "masks" / "seattilt.deflate");
        std::filesystem::remove(oldRoot / "Extras" / "masks" / "twirl.deflate");
        PetPack oldPack;
        if (!oldPack.load(pack, (oldRoot / "Extras").u8string())) return fail("old extras should still load");
        if (!oldPack.hasPoses || oldPack.specCount() != 26 || oldPack.hasClip("tilt") ||
            oldPack.hasClip("seattilt") || oldPack.hasClip("twirl"))
            return fail("missing optional clips must be skipped");
        if (oldPack.clip("tilt").spec.id != "idle") return fail("missing tilt must not hard-swap frames");
        std::filesystem::remove_all(oldRoot);
    }
    int specs = kept.specCount();
    PetPack broken;
    if (broken.load((scratch / "dereqina-missing-pack-dir").u8string(), extras) || kept.specCount() != specs) return fail("failed load keeps previous");
    if (Polish::packFallbackMessage("資料夾已移動").find("內建素材") == std::string::npos) return fail("fallback copy");

    {
        Settings stamp;
        stamp.path = (scratch / "dereqina-fireat.json").u8string();
        stamp.setNum("pet.reminder.fireAt", 1797851234.5);
        stamp.save();
        std::ifstream raw(scratch / "dereqina-fireat.json");
        std::string body((std::istreambuf_iterator<char>(raw)), std::istreambuf_iterator<char>());
        if (body.find("1.79785e+09") != std::string::npos || body.find("e+09") != std::string::npos)
            return fail("fireAt scientific truncation");
        Settings loaded;
        if (!loaded.load((scratch / "dereqina-fireat.json").u8string())) return fail("fireAt reload");
        if (std::abs(loaded.num("pet.reminder.fireAt", 0) - 1797851234.5) >= 1e-3) return fail("fireAt precision");
    }

    Product::StatusInput normalMenu;
    if (Product::recoveryAction(normalMenu) != "立即收起") return fail("normal recovery is hide");
    auto normalTitles = Product::topLevelControlTitles(normalMenu);
    bool hasHide = false;
    for (auto& t : normalTitles) if (t == "立即收起") hasHide = true;
    if (!hasHide) return fail("top-level menu dropped 立即收起");
    Product::StatusInput hiddenMenu;
    hiddenMenu.hiddenManual = true;
    auto hiddenTitles = Product::topLevelControlTitles(hiddenMenu);
    int showCount = 0;
    for (auto& t : hiddenTitles) if (t == "顯示角色") showCount++;
    if (showCount != 1) return fail("hidden menu show title");

    if (zzzSavedServer("prod_gf_eu") != "prod_gf_eu") return fail("save keeps EU");
    if (zzzSuggestedServer("1500123489", "prod_gf_jp", false) != "prod_gf_eu") return fail("uid 15 suggests EU");
    if (zzzSuggestedServer("1300123489", "prod_gf_eu", true) != "prod_gf_eu") return fail("explicit EU not overwritten");
    if (zzzSuggestedServer("1000123489", "prod_gf_jp", false) != "prod_gf_us") return fail("uid 10 suggests US");
    if (zzzSuggestedServer("1700123489", "prod_gf_jp", false) != "prod_gf_sg") return fail("uid 17 suggests SG");
    const char* servers[] = {"prod_gf_jp", "prod_gf_sg", "prod_gf_us", "prod_gf_eu"};
    for (auto* code : servers) {
        Companion saved;
        saved.hoyolabServer = code;
        saved.hoyolabRole = "1500123489";
        saved.hoyolabLinked = true;
        saved.prefs.path = (scratch / "dereqina-hoyolab-server.json").u8string();
        saved.savePrefs();
        Companion loaded;
        loaded.loadPrefs((scratch / "dereqina-hoyolab-server.json").u8string());
        if (loaded.hoyolabServer != code) return fail("hoyolab server persist");
    }

    struct StubHost : Host {
        double now = 10;
        // Non-greeting scenarios must stay outside 06–10 in every local timezone.
        double unix = [] {
            std::tm noon{};
            noon.tm_year = 123; noon.tm_mon = 10; noon.tm_mday = 14;
            noon.tm_hour = 12; noon.tm_isdst = -1;
            return double(std::mktime(&noon));
        }();
        bool visible = true;
        std::map<std::string, std::string> secrets;
        std::vector<ActivityWindow> wins;
        std::vector<ScreenInfo> moreScreens;
        std::optional<int> front;
        double uptime() override { return now; }
        double unixNow() override { return unix; }
        Pt pointer{40, 40};
        Pt cursor() override { return pointer; }
        int buttons() override { return 0; }
        std::vector<ScreenInfo> screens() override {
            std::vector<ScreenInfo> out{ScreenInfo{"0", "螢幕", {0, 0, 1920, 1080}, {0, 0, 1920, 1040}, 1}};
            out.insert(out.end(), moreScreens.begin(), moreScreens.end());
            return out;
        }
        std::vector<ActivityWindow> windows() override { return wins; }
        std::optional<int> frontPid() override { return front; }
        bool frontIsSystem() override { return !front.has_value(); }
        bool classifyGame(const ActivityWindow& w) override { return w.game; }
        bool onBattery() override { return false; }
        void place(Rect) override {}
        void setVisible(bool v) override { visible = v; }
        void setPassThrough(bool) override {}
        void requestRedraw() override {}
        void showHint(const std::string&, const std::string&, double, bool, double) override {}
        std::vector<std::string> lines;
        bool showDialogue(const std::string& line, bool, bool) override {
            lines.push_back(line);
            return true;
        }
        void announcePass(bool) override {}
        void syncChrome() override {}
        std::string packsRoot = (scratch / "dereqina-test-packs").u8string();
        std::string configDir() override { return packsRoot.empty() ? scratch.u8string() : packsRoot + "/../config"; }
        std::string packsDir() override { return packsRoot; }
        bool secretRead(const std::string& account, std::string& value) override {
            auto it = secrets.find(account);
            if (it == secrets.end()) return false;
            value = it->second;
            return true;
        }
        bool secretWrite(const std::string& account, const std::string& value) override {
            secrets[account] = value;
            return true;
        }
        bool secretDelete(const std::string& account, std::string& error) override {
            secrets.erase(account);
            error.clear();
            return true;
        }
        void httpGetNote(const std::string&, const std::string&, const std::string&, const std::string&,
                         std::function<void(bool, ZZZNote, std::string)> done) override {
            done(false, {}, "offline");
        }
    };

    {
        Rules::Dialogue lines;
        auto dir = std::filesystem::temp_directory_path() /
            ("dereqina-lines-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
        if (!std::filesystem::create_directory(dir)) return fail("dialogue temp");
        auto path = dir / "dialogue.txt";
        if (!DialogueFile::prepare(path) || !DialogueFile::load(lines, path)) return fail("dialogue template");
        std::ofstream(path, std::ios::binary) << "\xef\xbb\xbf#head|*|停用\r\nhead|day|午安\r\ngeneral|*|在呢\r\n";
        if (!DialogueFile::prepare(path) || !DialogueFile::load(lines, path) ||
            lines.candidate("head", 12, 0, 0) != "午安" || lines.candidate("head", 23, 0, 0) != "在呢")
            return fail("custom dialogue");
        for (auto bad : {"", "#disabled", "head|*|ok\nbad|*|x", "head|no|a", "head|*|\xff"}) {
            std::ofstream(path, std::ios::binary) << bad;
            if (DialogueFile::load(lines, path) || !lines.custom.empty()) return fail("invalid dialogue");
        }
        std::filesystem::remove(path);
        std::filesystem::remove(dir);
        if (DialogueFile::load(lines, path)) return fail("missing dialogue");
        for (int i = 0; i < 12; ++i) {
            double now = i * 6;
            auto line = lines.candidate("head", 12, now, i);
            if (line.empty() || lines.memory.recent(line)) return fail("dialogue rotation");
            lines.shown(line, now);
            if (!lines.candidate("lift", 12, now + 5.99, 0).empty()) return fail("global dialogue cooldown");
            if (lines.candidate("lift", 12, now + 6.00, 0).empty()) return fail("cooldown ends at 6.00");
        }
        if (lines.candidate("general", 23, 72, 0) != "這麼晚了，別太勉強自己。" ||
            lines.candidate("leftShoe", 12, 72, 0) == lines.candidate("rightShoe", 12, 72, 0))
            return fail("dialogue filters");
        if (lines.candidate("beret", 12, 72, 0).empty() || lines.candidate("repeat", 12, 72, 0).empty())
            return fail("beret and repeat lines");
        if (lines.candidate("struggle", 12, 72, 0).empty() || lines.candidate("hold", 12, 72, 0).empty())
            return fail("struggle and hold lines");
        if (lines.candidate("return", 8, 72, 0).empty() || lines.candidate("return", 23, 72, 0).empty())
            return fail("return lines");
        if (lines.candidate("rest", 12, 72, 0).empty() || lines.candidate("water", 12, 72, 0).empty())
            return fail("reminder lines");
        {
            Rules::Dialogue fresh;
            auto a = fresh.candidate("beret", 12, 0, 1);
            auto b = fresh.candidate("beret", 12, 0, 1);
            if (a.empty() || a != b) return fail("contacts do not change candidates");
        }
        Rect area{-1080, -400, 1080, 1920};
        for (int width : {108, 144, 180, 216}) {
            for (double x : {area.x, area.maxX() - width}) {
                Rect body{x, area.maxY() - 234, double(width), 234};
                auto box = Rules::bubble(body, area, 215, 32);
                if (!box || !area.contains(*box) || body.intersects(*box)) return fail("dialogue edge");
            }
        }
        Companion talk;
        StubHost host;
        if (!talk.loadPack(pack, extras)) return fail("dialogue pack");
        talk.host = &host;
        talk.fakeClock = Companion::LocalClock{2026, 12, 25, 15, 0};
        talk.start(host.now);
        Pt point{talk.position.midX(), talk.position.midY()};
        talk.grab(point);
        talk.release(1, point);
        host.now += 0.2;
        talk.tick();
        if (!host.lines.empty()) return fail("early tap speech");
        talk.grab(point);
        talk.release(2, point);
        host.now += 0.5;
        talk.tick();
        if (!host.lines.empty()) return fail("double click spoke");
        if (talk.emoteGlyph != "✦") return fail("stretch keeps sparkle");
        talk.grab(point);
        talk.release(1, point);
        host.now += 0.4;
        talk.tick();
        if (host.lines.size() != 1) return fail("single click speech");
        if (!talk.emoteGlyph.empty()) return fail("dialogue tap hides decorative glyph");
        talk.grab(point);
        talk.drag({point.x + 40, point.y + 150});
        talk.release(1, {point.x + 40, point.y + 150});
        if (host.lines.size() != 1) return fail("rapid drag speech");

        auto clickAt = [](Companion& pet, double nx, double ny, int clicks) {
            Pt p{pet.position.x + pet.panelW() * nx, pet.position.y + pet.panelH() * ny};
            pet.grab(p);
            pet.release(clicks, p);
        };
        auto confirm = [&](Companion& pet, StubHost& host) {
            host.now += 0.40;
            pet.tick();
        };
        Companion hat;
        StubHost hatHost;
        if (!hat.loadPack(pack, extras)) return fail("beret pack");
        hat.host = &hatHost;
        hat.start(hatHost.now);
        clickAt(hat, 0.50, 0.90, 1);
        hatHost.now += 0.20;
        hat.tick();
        if (!hatHost.lines.empty()) return fail("beret tap waits for double click");
        confirm(hat, hatHost);
        if (hatHost.lines.size() != 1) return fail("beret single click speech");
        const std::string beretLine = hatHost.lines.back();
        if (beretLine != "這頂貝雷帽戴著剛好。" && beretLine != "帽子還穩穩的。" &&
            beretLine != "輕一點，帽緣有點軟。" && beretLine != "你是在看我的帽子嗎？")
            return fail("beret uses hat lines");
        clickAt(hat, 0.50, 0.90, 2);
        confirm(hat, hatHost);
        if (hatHost.lines.size() != 1) return fail("double click stays silent");
        if (hat.tapRepeat.count != 0) return fail("double click clears repeat");

        clickAt(hat, 0.50, 0.90, 1);
        confirm(hat, hatHost);
        clickAt(hat, 0.50, 0.90, 1);
        confirm(hat, hatHost);
        if (hat.tapRepeat.count != 2) return fail("same zone counts confirmed taps");
        hat.dialogue.memory.cooldown = 0;
        hat.dialogue.lastShown = -1e9;
        clickAt(hat, 0.50, 0.90, 1);
        confirm(hat, hatHost);
        if (hat.tapRepeat.count != 3) return fail("third tap counted");
        const std::string tease = hatHost.lines.back();
        if (tease != "我還在這裡喔。" && tease != "嗯，我有注意到。" &&
            tease != "慢慢來，不用一直點。" && tease != "怎麼了，還有事嗎？")
            return fail("third tap uses repeat lines");

        clickAt(hat, 0.50, 0.90, 1);
        confirm(hat, hatHost);
        hatHost.now += 3.01;
        clickAt(hat, 0.50, 0.90, 1);
        confirm(hat, hatHost);
        if (hat.tapRepeat.count != 1) return fail("repeat timeout resets");

        clickAt(hat, 0.50, 0.90, 1);
        confirm(hat, hatHost);
        clickAt(hat, 0.50, 0.55, 1);
        confirm(hat, hatHost);
        if (hat.tapRepeat.count != 1 || hat.tapRepeat.zone != "coat") return fail("zone change resets");

        clickAt(hat, 0.50, 0.90, 1);
        confirm(hat, hatHost);
        Pt dragFrom{hat.position.x + hat.panelW() * 0.50, hat.position.y + hat.panelH() * 0.90};
        hat.grab(dragFrom);
        hat.drag({dragFrom.x + 40, dragFrom.y + 20});
        hat.release(1, {dragFrom.x + 40, dragFrom.y + 20});
        if (hat.tapRepeat.count != 0) return fail("drag clears repeat");
    }

    {
        auto liftLine = [](const std::string& line) {
            return line == "嗯？要帶我去哪裡呀？" || line == "慢一點，讓我看看。" ||
                   line == "從這裡看，原來是這樣啊。" || line == "想幫我換個位置嗎？";
        };
        auto struggleLine = [](const std::string& line) {
            return line == "先讓我站穩一下。" || line == "這樣晃，我有點跟不上。" ||
                   line == "等一下，讓我調整一下。" || line == "我還在這裡，慢慢來。";
        };
        auto holdLine = [](const std::string& line) {
            return line == "好吧，你先抱著也行。" || line == "嗯，我等你決定位置。" ||
                   line == "那就先這樣待一會兒吧。" || line == "不急，你想好了再放下。";
        };
        auto dropLine = [](const std::string& line) {
            return line == "好啦，接下來我自己來。" || line == "嗯，這裡就很好。" ||
                   line == "原來是這裡呀。" || line == "謝謝你送我過來。";
        };
        auto perchLine = [](const std::string& line) {
            return line == "坐在這裡，正好能看見遠處。" || line == "你慢慢忙，我在這兒陪你。" ||
                   line == "正好，讓我坐著歇一會兒。" || line == "我喜歡這個位置。";
        };

        Companion brief;
        StubHost briefHost;
        if (!brief.loadPack(pack, extras)) return fail("short grab pack");
        brief.host = &briefHost;
        brief.start(briefHost.now);
        Pt from{brief.position.midX(), brief.position.midY()};
        brief.grab(from);
        brief.drag({from.x + 40, from.y + 80});
        brief.release(1, {from.x + 40, from.y + 80});
        if (briefHost.lines.size() != 1 || !liftLine(briefHost.lines.back()))
            return fail("short grab speaks lift only");
        for (auto& line : briefHost.lines)
            if (holdLine(line) || struggleLine(line) || dropLine(line))
                return fail("short grab has no long-hold or queued lines");

        Companion linger;
        StubHost lingerHost;
        if (!linger.loadPack(pack, extras)) return fail("long grab pack");
        linger.host = &lingerHost;
        linger.start(lingerHost.now);
        Pt holdFrom{linger.position.midX(), linger.position.midY()};
        linger.grab(holdFrom);
        linger.drag({holdFrom.x + 36, holdFrom.y + 90});
        if (lingerHost.lines.size() != 1 || !liftLine(lingerHost.lines.back()))
            return fail("long grab starts with lift");
        lingerHost.now = linger.dialogue.lastShown + 5.99;
        linger.tick();
        if (lingerHost.lines.size() != 1) return fail("lift spoken does not add struggle");
        lingerHost.now = linger.dialogue.lastShown + 6.01;
        linger.tick();
        if (lingerHost.lines.size() != 2 || !holdLine(lingerHost.lines.back()))
            return fail("long grab speaks resigned");
        linger.release(1, {holdFrom.x + 36, holdFrom.y + 90});
        if (lingerHost.lines.size() != 2) return fail("release does not queue drop after hold");
        for (auto& line : lingerHost.lines)
            if (struggleLine(line) || dropLine(line)) return fail("long grab does not queue four lines");

        Companion blocked;
        StubHost blockedHost;
        if (!blocked.loadPack(pack, extras)) return fail("struggle pack");
        blocked.host = &blockedHost;
        blocked.start(blockedHost.now);
        Pt tapAt{blocked.position.midX(), blocked.position.midY()};
        blocked.grab(tapAt);
        blocked.release(1, tapAt);
        blockedHost.now += 0.40;
        blocked.tick();
        if (blockedHost.lines.size() != 1) return fail("tap before blocked lift");
        blockedHost.now += 3.0;
        Pt grabAt{blocked.position.midX(), blocked.position.midY()};
        blocked.grab(grabAt);
        blocked.drag({grabAt.x + 30, grabAt.y + 70});
        if (blockedHost.lines.size() != 1) return fail("cooldown blocks lift");
        blockedHost.now = blocked.dialogue.lastShown + 6.01;
        blocked.tick();
        if (blockedHost.lines.size() != 2 || !struggleLine(blockedHost.lines.back()))
            return fail("blocked lift can struggle");
        if (holdLine(blockedHost.lines.back())) return fail("struggle is not resigned");

        Companion cool;
        StubHost coolHost;
        if (!cool.loadPack(pack, extras)) return fail("grab cooldown pack");
        cool.host = &coolHost;
        cool.start(coolHost.now);
        Pt coolFrom{cool.position.midX(), cool.position.midY()};
        cool.grab(coolFrom);
        cool.drag({coolFrom.x + 28, coolFrom.y + 60});
        const std::string first = coolHost.lines.back();
        cool.dialogue.memory.cooldown = 0;
        cool.dialogue.lastShown = -1e9;
        coolHost.now += 6.0;
        cool.tick();
        if (coolHost.lines.size() != 2 || !holdLine(coolHost.lines.back()) || coolHost.lines.back() == first)
            return fail("recent lines stay unique across grab");
        if (!cool.dialogue.candidate("drop", 12, coolHost.now + 5.99, 0).empty())
            return fail("grab cooldown still 6s");
        if (cool.dialogue.candidate("drop", 12, coolHost.now + 6.00, 0).empty())
            return fail("grab cooldown ends at 6.00");

        Companion seat;
        StubHost seatHost;
        if (!seat.loadPack(pack, extras)) return fail("perch speech pack");
        seat.host = &seatHost;
        seat.start(seatHost.now);
        ActivityWindow sill;
        sill.pid = 3;
        sill.id = 7;
        sill.bounds = {200, 360, 640, 280};
        sill.onScreen = true;
        sill.layer = 0;
        seatHost.wins = {sill};
        Pt seatFrom{seat.position.midX(), seat.position.midY()};
        seat.grab(seatFrom);
        double targetX = 420;
        double targetY = 640 - seat.panelH() * seat.pack.manifest.seatYFrac;
        Pt grabOffset{seatFrom.x - seat.position.x, seatFrom.y - seat.position.y};
        Pt seatPointer{targetX - seat.panelW() * seat.pack.manifest.sitXFrac + grabOffset.x,
                       targetY + grabOffset.y};
        seat.drag(seatPointer);
        seatHost.now += 0.05;
        seat.tick();
        seat.release(1, seatPointer);
        for (int i = 0; i < 80 && seat.state != PetState::Perched; i++) {
            seatHost.now += 0.05;
            seat.tick();
        }
        if (seat.state != PetState::Perched) return fail("drag to sill sits");
        for (auto& line : seatHost.lines)
            if (dropLine(line)) return fail("sill sit does not speak drop");
        bool sawPerch = false;
        for (auto& line : seatHost.lines) if (perchLine(line)) sawPerch = true;
        if (seatHost.lines.size() > 1 && !sawPerch) return fail("sill sit prefers perch lines");
    }

    {
        auto dir = std::filesystem::temp_directory_path() /
            ("dereqina-legacy-pack-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
        std::filesystem::copy(pack, dir, std::filesystem::copy_options::recursive);
        std::ofstream(dir / "character.json") <<
            "{\n  \"id\": \"dereqina\",\n  \"hitZones\": {\n"
            "    \"standHeadY\": 0.765,\n    \"seatHeadY\": 0.57,\n"
            "    \"standShoeY\": 0.28,\n    \"seatShoeY\": 0.30,\n"
            "    \"shoulderY\": 0.42,\n    \"shoulderX\": 0.089\n  }\n}\n";
        Companion legacy;
        if (!legacy.loadPack(dir.u8string(), extras)) return fail("legacy pack");
        if (legacy.pack.hitZones.hasBeret()) return fail("legacy pack keeps old zones");
        if (touchZone(0.5, 0.90, false, legacy.pack.hitZones) != PetTouch::Head)
            return fail("legacy hat stays head");
        if (touchZone(0.5, 0.70, true, legacy.pack.hitZones) != PetTouch::Head)
            return fail("legacy seat hat stays head");
        std::filesystem::remove_all(dir);
    }

    {
        Companion turn;
        if (!turn.loadPack(pack, extras)) return fail("turn pack");
        StubHost host;
        turn.host = &host;
        turn.start(host.now);
        turn.position.x = 700;
        turn.state = PetState::StopWalk;
        turn.activeClipID = "stop";
        turn.clipTime = 0;
        turn.walkGoal = 1400;
        turn.deferredWalk = 200;
        turn.pendingWalkLeft = true;
        turn.turnWait = 0.22;
        auto step = [&](double dt) { host.now += dt; turn.tick(); };
        for (int i = 0; i < 100 && turn.state == PetState::StopWalk; ++i) {
            step(0.02);
            if (turn.turnWait != 0.22) return fail("turn countdown overlaps stopping");
        }
        if (turn.state != PetState::Idle || turn.position.x >= 800) return fail("turn jumped to old goal");
        for (int i = 0; i < 10; ++i) step(0.02);
        if (turn.state != PetState::Idle) return fail("turned too early");
        step(0.03);
        if (turn.state != PetState::StartWalk || !turn.facingLeft || turn.deferredWalk)
            return fail("turn did not start after idle delay");
        turn.state = PetState::StopWalk;
        turn.walkGoal = 200;
        turn.deferredWalk = 1200;
        turn.turnWait = 0.22;
        turn.grab({turn.position.midX(), turn.position.midY()});
        if (turn.deferredWalk || turn.turnWait != 0 || turn.walkGoal)
            return fail("grab kept a pending turn or abandoned goal");
    }

    {
        Companion recover;
        if (!recover.loadPack(pack, extras)) return fail("recover pack");
        StubHost host;
        recover.host = &host;
        recover.platform = Safety::Platform::Linux;
        recover.start(host.now);
        recover.refreshActivity();
        recover.toggleHide();
        if (!recover.snoozeUntil) return fail("manual hide sets snooze");
        if (host.visible) return fail("manual hide unmaps");
        if (recover.hideReason() != "手動收起中") return fail("manual hide reason");
        if (!recover.recoverShowCharacter()) return fail("recoverShowCharacter after manual hide");
        if (recover.snoozeUntil) return fail("recover clears snooze");
        if (!host.visible) return fail("recover remaps window");
        if (!recover.interactive()) return fail("recover restores interactive");
    }

    {
        Companion blocked;
        if (!blocked.loadPack(pack, extras)) return fail("avoid pack");
        StubHost host;
        ActivityWindow game;
        game.pid = 99;
        game.id = 1;
        game.bounds = {0, 0, 1920, 1080};
        game.opaque = true;
        game.game = true;
        game.onScreen = true;
        game.layer = 0;
        host.wins = {game};
        host.front = 99;
        blocked.host = &host;
        blocked.start(host.now);
        blocked.refreshActivity();
        blocked.toggleHide();
        if (blocked.recoverShowCharacter()) return fail("fullscreen still blocks reveal");
    }

    {
        Companion hoyo;
        StubHost host;
        hoyo.host = &host;
        hoyo.linkHoYoLAB("1500123489", "prod_gf_eu", "123456", "token-value");
        if (!hoyo.hoyolabLinked || hoyo.hoyolabServer != "prod_gf_eu") return fail("link keeps EU");
        if (hoyo.maskedRole().find("1500123489") != std::string::npos) return fail("uid masked");
        if (!hoyo.unlinkHoYoLAB()) return fail("unlink");
        if (hoyo.hoyolabLinked || !hoyo.hoyolabRole.empty()) return fail("unlink clears role");
        std::string leftover;
        if (host.secretRead("ltuid_v2", leftover) || host.secretRead("ltoken_v2", leftover))
            return fail("unlink deletes secrets");
    }

    {
        Companion rest;
        if (!rest.loadPack(pack, extras)) return fail("rest pack");
        StubHost host;
        rest.host = &host;
        rest.start(host.now);
        ActivityWindow game;
        game.pid = 99;
        game.id = 1;
        game.bounds = {0, 0, 1920, 1080};
        game.opaque = true;
        game.game = true;
        game.onScreen = true;
        game.layer = 0;
        host.wins = {game};
        host.front = 99;
        host.moreScreens = {ScreenInfo{"1", "副螢幕", {1920, 0, 1920, 1080}, {1920, 0, 1920, 1040}, 1}};
        rest.refreshActivity();
        if (!rest.refuge) return fail("fullscreen rest uses the other display");
        if (rest.activeClipID != "idle" || !rest.shown || rest.shown->spec.id != "idle")
            return fail("refuge stands on the floor");
    }

    {
        Companion fall;
        if (!fall.loadPack(pack, extras)) return fail("fall pack");
        StubHost host;
        fall.host = &host;
        fall.start(host.now);
        ActivityWindow sill;
        sill.pid = 3;
        sill.id = 7;
        sill.bounds = {200, 360, 640, 280};
        sill.onScreen = true;
        sill.layer = 0;
        host.wins = {sill};
        LoadedClip& perch = fall.pack.clip("perch");
        fall.shown = &perch;
        fall.shownIndex = 0;
        fall.activeClipID = "perch";
        fall.state = PetState::Perched;
        fall.seat = Seat{7, 0.5};
        fall.position.y = 360 + 280 - fall.panelH() * fall.pack.manifest.seatYFrac;
        host.wins.clear();
        for (int i = 0; i < 12; i++) {
            host.now += 0.05;
            fall.tick();
        }
        if (fall.activeClipID != "rise" || !fall.shown || fall.shown->spec.id != "rise")
            return fail("lost sill support keeps the rise clip");
        if (!fall.drop || fall.drop->pose(0) >= 12) return fail("ledge fall starts seated");
        host.now += 0.20;
        fall.tick();
        if (!fall.drop || fall.drop->pose(fall.clipTime) < 15)
            return fail("ledge fall is half-standing by 0.2s");
    }

    {
        Companion lift;
        if (!lift.loadPack(pack, extras)) return fail("lift pack");
        StubHost host;
        lift.host = &host;
        lift.start(host.now);
        LoadedClip& perch = lift.pack.clip("perch");
        lift.shown = &perch;
        lift.shownIndex = 0;
        lift.activeClipID = "perch";
        lift.state = PetState::Perched;
        lift.seat = Seat{7, 0.5};
        lift.grab({80, 80});
        lift.drag({96, 96});
        host.now += 0.02;
        lift.tick();
        if (!lift.shown || lift.shown->spec.id == "perch" || lift.shown->spec.id == "sit")
            return fail("lift from seat must not keep a seated pose");
        if (lift.prevShown) return fail("lift from seat must not blend a seated pose");
    }

    {
        Companion pose;
        if (!pose.loadPack(pack, extras)) return fail("pose pack");
        StubHost host;
        pose.host = &host;
        pose.start(host.now);
        pose.trigger("tuck");
        for (int i = 0; i < 120 && pose.activeClipID != "idle"; i++) {
            host.now += 0.05;
            pose.tick();
        }
        if (pose.activeClipID != "idle") return fail("tuck returns to idle");
        if (std::abs(pose.crossfadeDuration - 0.06) > 1e-9) return fail("tuck return uses one frame blend");
        pose.trigger("look");
        for (int i = 0; i < 160 && pose.activeClipID != "idle"; i++) {
            host.now += 0.05;
            pose.tick();
        }
        if (pose.activeClipID != "idle") return fail("look returns to idle");
        if (pose.crossfadeDuration < 0.14) return fail("finished look keeps longer blend");
        if (std::abs(pose.emoteX - 0.78) > 1e-9 || std::abs(pose.emoteY - 0.62) > 1e-9)
            return fail("emote sits beside the head");
    }

    {
        auto morningLine = [](const std::string& line) {
            return line == "早安，昨晚睡得好嗎？" || line == "早呀，今天有什麼安排嗎？" ||
                   line == "早安，又見面了呢。" || line == "早安，今天想先做哪件事？";
        };
        auto returnLine = [](const std::string& line) {
            return line == "早，你回來了。" || line == "你回來了。我在這裡。" ||
                   line == "回來了。今天還順利嗎？" || line == "你回來了。先歇一下吧。" ||
                   line == "你回來了。" || line == "我在這裡。" || line == "嗯，看到你了。" ||
                   line == "嗯，我在這裡呢。" || line == "今天也請多指教啦。" ||
                   line == "忙了一天，辛苦了。" || line == "這麼晚了，別太勉強自己。";
        };
        auto restLine = [](const std::string& line) {
            return line.find("先停一下，活動肩膀。") != std::string::npos ||
                   line.find("眼睛也該休息了。") != std::string::npos ||
                   line.find("起來走幾步再繼續。") != std::string::npos ||
                   line.find("這段先放下。") != std::string::npos;
        };

        auto prefs = std::filesystem::temp_directory_path() /
            ("dereqina-morning-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()) + ".json");
        Companion morning;
        StubHost morningHost;
        if (!morning.loadPack(pack, extras)) return fail("morning pack");
        morning.host = &morningHost;
        morning.prefs.path = prefs.u8string();
        morning.fakeClock = Companion::LocalClock{2026, 12, 25, 8, 0};
        morning.start(morningHost.now);
        morning.nextLifeAt = 1e18;
        morning.nextVisitAt = 1e18;
        morningHost.now += 0.05;
        morning.tick();
        if (morningHost.lines.size() != 1 || !morningLine(morningHost.lines.back()))
            return fail("first morning meeting greets");
        if (morning.lastMorning != "2026-12-25") return fail("morning day persisted in memory");
        if (!morning.fakeClock || morning.fakeClock->hour != 8 || morning.fakeClock->day != 25)
            return fail("fake morning clock");
        morningHost.now += 0.05;
        morning.tick();
        if (morningHost.lines.size() != 1) return fail("same session does not replay morning");

        Companion relaunch;
        StubHost relaunchHost;
        if (!relaunch.loadPack(pack, extras)) return fail("relaunch pack");
        relaunch.host = &relaunchHost;
        relaunch.loadPrefs(prefs.u8string());
        relaunch.fakeClock = Companion::LocalClock{2026, 12, 25, 9, 30};
        relaunch.start(relaunchHost.now);
        relaunch.nextLifeAt = 1e18;
        relaunch.nextVisitAt = 1e18;
        relaunchHost.now += 0.05;
        relaunch.tick();
        if (!relaunchHost.lines.empty()) return fail("same day relaunch stays quiet");

        relaunch.fakeClock = Companion::LocalClock{2026, 12, 26, 6, 0};
        relaunch.dialogue.memory.cooldown = 0;
        relaunch.dialogue.lastShown = -1e9;
        relaunchHost.now += 0.05;
        relaunch.tick();
        if (relaunchHost.lines.size() != 1 || !morningLine(relaunchHost.lines.back()))
            return fail("next morning greets again");
        std::filesystem::remove(prefs);

        Companion noon;
        StubHost noonHost;
        if (!noon.loadPack(pack, extras)) return fail("noon pack");
        noon.host = &noonHost;
        noon.fakeClock = Companion::LocalClock{2026, 12, 25, 11, 0};
        noon.start(noonHost.now);
        noon.nextLifeAt = 1e18;
        noon.nextVisitAt = 1e18;
        noonHost.now += 0.05;
        noon.tick();
        if (!noonHost.lines.empty()) return fail("daytime does not morning greet");

        Companion welcome;
        StubHost welcomeHost;
        if (!welcome.loadPack(pack, extras)) return fail("return pack");
        welcome.host = &welcomeHost;
        welcome.fakeClock = Companion::LocalClock{2026, 12, 25, 15, 0};
        welcome.start(welcomeHost.now);
        welcome.nextLifeAt = 1e18;
        welcome.nextVisitAt = 1e18;
        welcomeHost.now += 0.05;
        welcome.tick();
        welcomeHost.now += 901;
        welcome.tick();
        welcomeHost.pointer = {80, 80};
        welcomeHost.now += 0.05;
        welcome.tick();
        if (welcomeHost.lines.size() != 1 || !returnLine(welcomeHost.lines.back()))
            return fail("return speaks");
        if (welcome.activeClipID != "look" && welcome.activeClipID != "greeting" && welcome.activeClipID != "nuzzle")
            return fail("return uses look greeting or nuzzle");
        if (!welcome.dialogue.candidate("return", 15, welcomeHost.now + 5.99, 0).empty())
            return fail("return cooldown 6s");
        if (welcome.dialogue.candidate("return", 15, welcomeHost.now + 6.00, 0).empty())
            return fail("return cooldown ends at 6.00");

        Companion busy;
        StubHost busyHost;
        if (!busy.loadPack(pack, extras)) return fail("reminder priority pack");
        busy.host = &busyHost;
        busy.fakeClock = Companion::LocalClock{2026, 12, 25, 8, 10};
        busy.start(busyHost.now);
        busy.nextLifeAt = 1e18;
        busy.nextVisitAt = 1e18;
        busy.reminderKind = "rest";
        busy.reminderFireAt = busyHost.unix - 1;
        busyHost.now += 0.05;
        busy.tick();
        if (busyHost.lines.empty() || busyHost.lines.back().find("該起來休息一下囉") == std::string::npos)
            return fail("due reminder speaks first");
        if (morningLine(busyHost.lines.back())) return fail("morning waits for reminder");
        if (!restLine(busyHost.lines.back()) && busyHost.lines.back().find("該起來休息一下囉") == std::string::npos)
            return fail("reminder stays serious");
        if (!busy.emoteGlyph.empty()) return fail("reminder dialogue hides coffee glyph");

        Companion scheduled;
        StubHost scheduledHost;
        if (!scheduled.loadPack(pack, extras)) return fail("schedule reminder pack");
        scheduled.host = &scheduledHost;
        scheduled.start(scheduledHost.now);
        if (!scheduled.remind("water", 45, true) || scheduled.emoteGlyph != "drop")
            return fail("silent reminder keeps drop glyph");

        Rules::Dialogue recent;
        std::vector<std::string> seen;
        for (int i = 0; i < 8; ++i) {
            double now = i * 6;
            auto line = recent.candidate("return", 15, now, unsigned(i));
            if (line.empty() || recent.memory.recent(line)) return fail("return recent lines");
            recent.shown(line, now);
            seen.push_back(line);
        }

        Rules::Dialogue legacy;
        auto dir = std::filesystem::temp_directory_path() /
            ("dereqina-return-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
        if (!std::filesystem::create_directory(dir)) return fail("return temp");
        auto path = dir / "dialogue.txt";
        std::ofstream(path, std::ios::binary) << "head|*|午安\ngeneral|*|在呢\n";
        if (!DialogueFile::load(legacy, path) || legacy.candidate("return", 12, 0, 0) != "在呢")
            return fail("legacy custom falls back for return");
        std::filesystem::remove(path);
        std::filesystem::remove(dir);
    }

    {
        auto crc32 = [](const std::vector<uint8_t>& data) {
            uint32_t crc = 0xffffffffu;
            for (uint8_t b : data) {
                crc ^= b;
                for (int i = 0; i < 8; i++) crc = (crc >> 1) ^ (0xedb88320u & (~(crc & 1) + 1));
            }
            return crc ^ 0xffffffffu;
        };
        auto adler32 = [](const std::vector<uint8_t>& data) {
            uint32_t a = 1, b = 0;
            for (uint8_t v : data) { a = (a + v) % 65521; b = (b + a) % 65521; }
            return (b << 16) | a;
        };
        auto rawDeflate = [](const std::vector<uint8_t>& data) {
            std::vector<uint8_t> out;
            size_t offset = 0;
            while (offset < data.size() || data.empty()) {
                size_t chunk = std::min<size_t>(65535, data.size() - offset);
                bool last = offset + chunk >= data.size();
                out.push_back(last ? 1 : 0);
                out.push_back(uint8_t(chunk & 255));
                out.push_back(uint8_t(chunk >> 8));
                out.push_back(uint8_t((~chunk) & 255));
                out.push_back(uint8_t((~chunk) >> 8));
                out.insert(out.end(), data.begin() + offset, data.begin() + offset + chunk);
                offset += chunk;
                if (data.empty()) break;
            }
            return out;
        };
        auto writeAll = [](const std::filesystem::path& path, const std::vector<uint8_t>& bytes) {
            std::filesystem::create_directories(path.parent_path());
            std::ofstream file(path, std::ios::binary);
            file.write(reinterpret_cast<const char*>(bytes.data()), std::streamsize(bytes.size()));
        };
        auto writePng = [&](const std::filesystem::path& path, int w, int h) {
            std::vector<uint8_t> raw;
            for (int y = 0; y < h; y++) {
                raw.push_back(0);
                for (int x = 0; x < w; x++) {
                    bool body = x > w / 4 && x < 3 * w / 4 && y > h / 8 && y < 7 * h / 8;
                    raw.push_back(body ? 200 : 0);
                    raw.push_back(body ? 80 : 0);
                    raw.push_back(body ? 90 : 0);
                    raw.push_back(body ? 255 : 0);
                }
            }
            auto deflated = rawDeflate(raw);
            uint32_t sum = adler32(raw);
            std::vector<uint8_t> zlib = {0x78, 0x01};
            zlib.insert(zlib.end(), deflated.begin(), deflated.end());
            zlib.push_back(uint8_t(sum >> 24)); zlib.push_back(uint8_t(sum >> 16));
            zlib.push_back(uint8_t(sum >> 8)); zlib.push_back(uint8_t(sum));
            auto chunk = [&](const char* type, const std::vector<uint8_t>& data) {
                std::vector<uint8_t> out(4);
                uint32_t n = uint32_t(data.size());
                out[0] = uint8_t(n >> 24); out[1] = uint8_t(n >> 16); out[2] = uint8_t(n >> 8); out[3] = uint8_t(n);
                std::vector<uint8_t> body(type, type + 4);
                body.insert(body.end(), data.begin(), data.end());
                out.insert(out.end(), body.begin(), body.end());
                uint32_t crc = crc32(body);
                out.push_back(uint8_t(crc >> 24)); out.push_back(uint8_t(crc >> 16));
                out.push_back(uint8_t(crc >> 8)); out.push_back(uint8_t(crc));
                return out;
            };
            std::vector<uint8_t> ihdr(13);
            ihdr[0] = uint8_t(w >> 24); ihdr[1] = uint8_t(w >> 16); ihdr[2] = uint8_t(w >> 8); ihdr[3] = uint8_t(w);
            ihdr[4] = uint8_t(h >> 24); ihdr[5] = uint8_t(h >> 16); ihdr[6] = uint8_t(h >> 8); ihdr[7] = uint8_t(h);
            ihdr[8] = 8; ihdr[9] = 6;
            std::vector<uint8_t> png = {137, 80, 78, 71, 13, 10, 26, 10};
            auto a = chunk("IHDR", ihdr), b = chunk("IDAT", zlib), c = chunk("IEND", {});
            png.insert(png.end(), a.begin(), a.end());
            png.insert(png.end(), b.begin(), b.end());
            png.insert(png.end(), c.begin(), c.end());
            writeAll(path, png);
        };
        auto writePack = [&](const std::filesystem::path& dir, int w, int h, const std::string& character, const std::string& dialogue) {
            const char* clips[] = {"idle", "walk", "start", "stop", "sit", "perch", "rise", "greeting", "tuck", "drowsy", "look", "stretch"};
            int mw = std::max(1, w / 2), mh = std::max(1, h / 2);
            std::ostringstream man;
            man << "{\n  \"schema\": \"dereqina-3d-pack-v1\",\n  \"label\": \"測試包\",\n  \"physicsMode\": \"both\",\n"
                << "  \"fps\": 15,\n  \"canonicalPt\": 144,\n  \"sizesPt\": [108,144,216],\n"
                << "  \"frameWidth\": " << w << ",\n  \"frameHeight\": " << h << ",\n"
                << "  \"maskWidth\": " << mw << ",\n  \"maskHeight\": " << mh << ",\n"
                << "  \"alphaThreshold\": 24,\n  \"footYFrac\": 0.03,\n  \"seatYFrac\": 0.32,\n  \"sitXFrac\": 0.48,\n  \"clips\": [\n";
            for (int i = 0; i < 12; i++) {
                std::string id = clips[i];
                bool loop = id == "idle" || id == "walk" || id == "perch" || id == "drowsy";
                bool seated = id == "sit" || id == "perch" || id == "rise";
                man << "    {\"id\":\"" << id << "\",\"file\":\"" << id << ".vmd\",\"frames\":1,\"fps\":15,\"loop\":"
                    << (loop ? "true" : "false") << ",\"seated\":" << (seated ? "true" : "false")
                    << ",\"angle\":0,\"width\":" << w << ",\"height\":" << h
                    << ",\"maskWidth\":" << mw << ",\"maskHeight\":" << mh
                    << ",\"maskFile\":\"masks/" << id << ".deflate\",\"frameFiles\":[\"frames/" << id << "/000.png\"]}";
                man << (i == 11 ? "\n" : ",\n");
                writePng(dir / "frames" / id / "000.png", w, h);
                std::vector<uint8_t> mask(size_t(mw * mh), 0);
                for (int y = mh / 8; y < 7 * mh / 8; y++)
                    for (int x = mw / 4; x < 3 * mw / 4; x++) mask[size_t(y * mw + x)] = 255;
                writeAll(dir / "masks" / (id + ".deflate"), rawDeflate(mask));
            }
            man << "  ]\n}\n";
            std::filesystem::create_directories(dir);
            std::ofstream(dir / "manifest.json") << man.str();
            if (!character.empty()) std::ofstream(dir / "character.json") << character;
            if (!dialogue.empty()) std::ofstream(dir / "dialogue.json") << dialogue;
        };

        if (int(panelHeight(144, 24, 32)) != 192) return fail("dynamic panel height");
        if (int(panelHeight(144)) != 156) return fail("builtin panel height stays 12:13");

        std::ifstream manFile(std::filesystem::path(pack) / "manifest.json", std::ios::binary);
        std::string manText((std::istreambuf_iterator<char>(manFile)), {});
        if (sha256Hex(manText) != "1a90fe627dd028e0fa062be83a3400f8ae04bcd5c8799b110595fa13c58dd16b")
            return fail("builtin manifest hash changed");

        auto root = std::filesystem::temp_directory_path() /
            std::filesystem::u8path(u8"桌寵 測試-packfw-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
        auto square = root / "square";
        writePack(square, 24, 32, R"({
          "id": "squarecat",
          "name": "方塊貓",
          "version": "1",
          "zones": [
            {"name":"hat","standMinY":0.82,"standMaxY":1,"seatMinY":0.70,"seatMaxY":1,"action":"headPat","dialogue":"hat"},
            {"name":"head","standMinY":0.60,"standMaxY":0.82,"seatMinY":0.50,"seatMaxY":0.70,"action":"headPat","dialogue":"head"},
            {"name":"coat","standMinY":0.0,"standMaxY":0.60,"seatMinY":0.0,"seatMaxY":0.50,"action":"click","dialogue":"coat"}
          ]
        })", R"({"hat":["帽子專用句"],"general":["方塊貓在這裡"]})");
        PetPack loaded;
        if (!loaded.load(square.u8string(), "")) return fail("non 12:13 pack loads");
        if (loaded.manifest.frameWidth != 24 || loaded.manifest.frameHeight != 32) return fail("manifest size kept");
        if (loaded.characterId != "squarecat" || loaded.characterName != "方塊貓") return fail("character metadata");
        if (loaded.characterZones.size() != 3) return fail("data driven zones");
        if (touchPack(0.5, 0.90, false, loaded) != PetTouch::Head) return fail("headPat maps to head");
        if (touchDialogueKey(0.5, 0.90, false, loaded) != "hat") return fail("custom hat dialogue key");
        if (touchDialogueKey(0.5, 0.70, false, loaded) != "head") return fail("custom head dialogue key");
        if (loaded.packDialogue.find("帽子專用句") == std::string::npos) return fail("pack dialogue loaded");

        auto legacy = root / "legacy";
        std::filesystem::copy(pack, legacy, std::filesystem::copy_options::recursive);
        std::ofstream(legacy / "character.json") <<
            "{\n  \"id\": \"dereqina\",\n  \"hitZones\": {\n"
            "    \"standHeadY\": 0.765,\n    \"seatHeadY\": 0.57,\n"
            "    \"standBeretY\": 0.80,\n    \"seatBeretY\": 0.63,\n"
            "    \"standShoeY\": 0.28,\n    \"seatShoeY\": 0.30,\n"
            "    \"shoulderY\": 0.42,\n    \"shoulderX\": 0.089\n  }\n}\n";
        PetPack old;
        if (!old.load(legacy.u8string(), extras)) return fail("legacy character pack");
        if (!old.hitZones.hasBeret() || !old.characterZones.empty()) return fail("legacy zones stay compatible");
        if (touchPack(0.5, 0.90, false, old) != PetTouch::Beret) return fail("legacy beret hit");

        auto brokenDialogue = root / "baddialogue";
        writePack(brokenDialogue, 24, 24, "{\"id\":\"baddialogue\",\"name\":\"壞台詞\"}", "{not json");
        PetPack badLines;
        if (!badLines.load(brokenDialogue.u8string(), "")) return fail("broken dialogue still loads pack");
        if (!badLines.packDialogue.empty() || badLines.dialogueWarning.empty()) return fail("broken dialogue falls back");

        auto catalog = root / "catalog";
        for (int n = 1; n <= 10; ++n) {
            auto dir = catalog / std::filesystem::u8path(n == 1 ? "中文" : "Legacy" + std::to_string(n));
            std::filesystem::create_directories(dir);
            std::filesystem::copy_file(square / "manifest.json", dir / "manifest.json");
            if (n == 1) std::ofstream(dir / "character.json") << R"({"id":"Test-A","version":"1"})";
            if (n == 3) std::ofstream(dir / "character.json") << R"({"id":"test-a"})";
            if (n == 4) std::ofstream(dir / "character.json") << R"({"id":"test.a"})";
            if (n != 1 && n != 3 && n != 10) continue;
            for (int pass = 0; pass < 2; ++pass) {
                auto started = std::chrono::steady_clock::now();
                auto entries = scanCharacterPacks(catalog.u8string(), "");
                auto elapsed = std::chrono::steady_clock::now() - started;
                std::printf("catalog %d pass %d µs %lld\n", n, pass + 1,
                            (long long)std::chrono::duration_cast<std::chrono::microseconds>(elapsed).count());
                int blocked = 0;
                for (auto& row : entries) if (!row.problem.empty()) ++blocked;
                if (int(entries.size()) != n || blocked != (n == 1 ? 0 : n == 3 ? 2 : 3) ||
                    (n == 1 && (entries[0].id != "Test-A" || entries[0].version != "1")) ||
                    (n > 1 && findPackPathById(entries, "Legacy2").empty())) return fail("metadata-only catalog");
            }
        }
        auto packs = root / "packs";
        std::filesystem::create_directories(packs / "squarecat");
        std::filesystem::copy(square, packs / "squarecat", std::filesystem::copy_options::recursive);
        std::filesystem::create_directories(packs / "broken");
        std::ofstream(packs / "broken" / "manifest.json") << "{";
        auto listed = scanCharacterPacks(packs.u8string(), "");
        if (listed.size() != 1 || listed.front().id != "squarecat") return fail("scan keeps only valid packs");

        Companion pet2;
        StubHost host2;
        host2.packsRoot = packs.u8string();
        if (!pet2.loadPack(pack, extras)) return fail("framework builtin");
        if (pet2.pack.specCount() != 29 || !pet2.pack.hasClip("tilt") || !pet2.pack.hasClip("seattilt") ||
            !pet2.pack.hasClip("twirl"))
            return fail("framework builtin keeps 29 clips");
        auto config = root / "config";
        std::filesystem::create_directories(config / "characters" / "squarecat");
        std::ofstream(config / "dialogue.txt") << "general|*|prior\n";
        auto customPath = config / "characters" / "squarecat" / "dialogue.txt";
        std::ofstream(customPath) << "hat|*|target\n";
        pet2.host = &host2;
        pet2.loadPrefs((root / "settings.json").u8string());
        auto finishSelection = [&] {
            while (pet2.packWorker.valid()) {
                if (pet2.packWorker.wait_for(std::chrono::seconds(12)) != std::future_status::ready) return false;
                pet2.pollPack();
            }
            return pet2.packProgress.empty();
        };
        // A valid external pack reached via ".." must still be rejected, even
        // when an incorrect menu listing claims it is the bundled character.
        auto externalParent = (packs / "broken" / ".." / "squarecat").u8string();
        pet2.requestExternalPack(externalParent);
        if (!finishSelection() || pet2.packError.empty() || pet2.currentPackId != "dereqina")
            return fail("external pack traversal");
        auto mismatched = pet2.builtinListing();
        mismatched.path = externalParent;
        pet2.requestPack(mismatched);
        if (!finishSelection() || pet2.packError.empty() || pet2.packDir != pack)
            return fail("only the original builtin path is trusted");
        pet2.singleTapUntil = 42;
        pet2.pendingClicks = 1;
        pet2.requestPack(listed.front());
        pet2.requestPack(pet2.builtinListing());
        pet2.requestPack(listed.front());
        if (pet2.currentPackId != "dereqina" || !finishSelection() || !pet2.packError.empty())
            return fail("background latest selection");
        if (pet2.singleTapUntil != 0 || pet2.pendingClicks) return fail("clear stale tap");
        if (pet2.currentPackId != "squarecat" || pet2.pack.manifest.frameWidth != 24) return fail("switched pack active");
        if (pet2.pack.specCount() != 12 || pet2.pack.hasClip("tilt") || pet2.pack.hasClip("twirl"))
            return fail("custom pack stays independent of builtin extras");
        if (int(pet2.panelH()) != int(panelHeight(pet2.widthPt, 24, 32))) return fail("switched panel uses pack size");
        if (pet2.dialogue.packDefault.find("帽子專用句") == std::string::npos) return fail("switched pack dialogue");
        if (pet2.dialogue.candidate("hat",12,10,0) != "target") return fail("first switch custom hat");
        std::filesystem::remove(customPath);
        if (!pet2.prepareDialogueFile() || !DialogueFile::load(pet2.dialogue, customPath) ||
            pet2.dialogue.candidate("hat",12,10,0) != "帽子專用句") return fail("pack-specific template");
        std::filesystem::remove(customPath);
        auto fixture = packs / "squarecat";
        std::ofstream(customPath) << "# comment\r\n\r\nhat|bad|oops\r\n";
        pet2.selectDialogue(false);
        if (pet2.dialogueError.find("dialogue.txt 第 3 行") == std::string::npos ||
            pet2.dialogue.candidate("hat",12,10,0) != "帽子專用句") return fail("custom issue and fallback");
        std::filesystem::remove(customPath);
        pet2.requestExternalPack(brokenDialogue.u8string());
        pet2.packWorker.wait();
        std::filesystem::rename(brokenDialogue, root / "removed");
        if (!finishSelection() || pet2.packError.empty() || pet2.currentPackId != "squarecat" ||
            pet2.activePackId() != "squarecat") return fail("removed before commit");
        pet2.requestExternalPack(brokenDialogue.u8string());
        pet2.requestPack(listed.front());
        if (!finishSelection() || !pet2.packError.empty() || !pet2.dialogueError.empty())
            return fail("ignore stale failure");
        std::filesystem::remove(fixture / "dialogue.json");
        if (!pet2.switchCharacterPack("squarecat") || !pet2.dialogue.candidate("beret",12,10,0).empty())
            return fail("silent external pack");
        if (!pet2.prepareDialogueFile() || !DialogueFile::load(pet2.dialogue, customPath) ||
            !pet2.dialogue.custom.empty()) return fail("empty commented template");
        // A single optional action must not imply a native right-facing gait.
        auto ext = fixture / "Extras";
        std::filesystem::create_directories(ext);
        std::filesystem::copy(fixture / "frames", ext / "frames", std::filesystem::copy_options::recursive);
        std::filesystem::copy(fixture / "masks", ext / "masks", std::filesystem::copy_options::recursive);
        std::ifstream mf(fixture / "manifest.json");
        std::string raw((std::istreambuf_iterator<char>(mf)), {});
        auto first = raw.find("{\"id\":\"idle\"");
        auto end = raw.find("]}", first);
        auto one = raw.substr(first,end+2-first);
        for (int bits = 0; bits < 8; ++bits) for (std::string other : {"", "wriggle", "nuzzle"}) {
            std::string clips;
            auto add = [&](const std::string& name) {
                if (!clips.empty()) clips += ",";
                clips += std::string(one).replace(7, 4, name);
            };
            if (!other.empty()) add(other);
            if (bits & 1) add("rightstart");
            if (bits & 2) add("rightwalk");
            if (bits & 4) add("rightstop");
            std::ofstream(ext / "manifest.json") << raw.substr(0,first) << clips << "]}";
            if (!pet2.switchCharacterPack("squarecat") || pet2.pack.hasRightGait() != (bits == 7))
                return fail("right gait matrix");
            pet2.facingLeft = false;
            pet2.trigger("walk");
            if (pet2.shownFlip != (bits != 7) || !pet2.shown || pet2.shown->spec.id != (bits == 7 ? "rightwalk" : "walk"))
                return fail("right gait playback");
        }
        one.replace(7,4,"wriggle");
        std::ofstream(ext / "manifest.json") << raw.substr(0,first) << one << "]}";
        mf.close();
        if (!pet2.switchCharacterPack("squarecat") || !pet2.pack.hasClip("wriggle") ||
            pet2.pack.hasRightGait()) return fail("partial extras fixture");
        pet2.facingLeft = false;
        pet2.trigger("walk");
        if (!pet2.shownFlip || pet2.activeClipID != "walk") return fail("mirror partial gait");
        auto png = fixture / "frames" / "walk" / "000.png";
        std::ofstream(png) << "broken";
        auto previous = pet2.shown;
        pet2.requestPack(listed.front());
        if (!finishSelection() || pet2.shown != previous || pet2.packError.find("000.png") == std::string::npos)
            return fail("corrupt PNG keeps live sample");
        std::filesystem::copy_file(square / "frames" / "walk" / "000.png", png, std::filesystem::copy_options::overwrite_existing);
        pet2.requestPack(listed.front());
        if (!finishSelection() || !pet2.packError.empty()) return fail("repair and retry");
        std::filesystem::remove(png);
        if (pet2.listCharacterPacks().size()!=1 || pet2.switchCharacterPack("squarecat") ||
            pet2.currentPackId!="squarecat") return fail("scan metadata, validate on selection");
        std::filesystem::remove_all(packs / "squarecat");
        if (pet2.switchCharacterPack("squarecat")) return fail("missing pack should fail");
        if (pet2.currentPackId != "squarecat") return fail("failed switch retains pack");
        if (pet2.applySavedCharacterPack() || pet2.currentPackId != "dereqina" ||
            pet2.pack.manifest.frameWidth != 288) return fail("missing saved pack falls back");
        if (pet2.pack.specCount() != 29 || !pet2.pack.hasClip("tilt") || !pet2.pack.hasClip("seattilt") ||
            !pet2.pack.hasClip("twirl"))
            return fail("fallback restores 29 clips");
        if (!pet2.pack.hitZones.hasBeret()) return fail("fallback keeps builtin beret");

        auto prefsFile = root / "ns.json";
        {
            Companion isolated;
            StubHost host3;
            host3.packsRoot = packs.u8string();
            isolated.host = &host3;
            if (!isolated.loadPack(pack, extras)) return fail("namespace builtin");
            isolated.loadPrefs(prefsFile.u8string());
            isolated.savePrefs();
        }
        std::ifstream saved(prefsFile);
        std::string prefText((std::istreambuf_iterator<char>(saved)), {});
        saved.close();
        if (prefText.find("pet.contacts.v1") == std::string::npos) return fail("dereqina keeps pet.contacts.v1");
        if (prefText.find("\"pet.activePackId\"") == std::string::npos) return fail("active pack id stored");

        std::filesystem::remove_all(root);
    }

    std::fputs(report.c_str(), stdout);
#ifdef DEREQINA_HOST_TEST_HOOK
    if (!DEREQINA_HOST_TEST_HOOK()) return fail("win decide");
#endif
    std::puts("PASS host tests");
    std::filesystem::remove_all(scratch);
    return 0;
}
