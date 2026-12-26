#include "companion.hpp"
#include "motion.hpp"
#include "rules.hpp"
#include "version.hpp"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <ctime>
#include <random>
#include <sstream>
#include <utility>

#include "companion_rng.hpp"

double Companion::floorOrigin(const Rect& area) const {
    double canonicalH = panelHeight(pack.manifest.canonicalPt > 0 ? pack.manifest.canonicalPt : 144,
                                    pack.manifest.frameWidth, pack.manifest.frameHeight);
    double inset = 4 + (canonicalH - panelH()) * pack.manifest.footYFrac;
    return area.minY() + std::max(0.0, std::round(inset));
}

Pt Companion::sitPoint() const {
    return {position.x + panelW() * pack.manifest.sitXFrac, position.y + panelH() * pack.manifest.seatYFrac};
}

bool Companion::quiet() const { return mode == CompanionMode::Quiet; }
bool Companion::passThrough() const {
    return lockClickThrough || (temporaryUntil && host && host->unixNow() < *temporaryUntil);
}
bool Companion::interactive() const {
    if (snoozeUntil && host && host->unixNow() < *snoozeUntil) return false;
    if (shielded && *shielded) return false;
    return true;
}
bool Companion::motionReduced() const { return Polish::reduceMotionActive(reduceMotion, systemReduceMotion); }
bool Companion::canClick() const { return responsive && Polish::quietAllowsUserClick(quiet(), interactive(), passThrough()); }
bool Companion::canRespond() const { return canClick(); }
bool Companion::canAutonomous() const {
    return canClick() && Polish::quietAllowsAutonomy(quiet(), interactive(), passThrough(), motionReduced(), lowPower()) && lifeEnabled;
}
bool Companion::lowPower() const { return batterySaver && onBatteryPower; }

std::string Companion::playbackID(const std::string& id) const {
    if (pack.hasRightGait() && !facingLeft && (id == "start" || id == "walk" || id == "stop")) return "right" + id;
    return id;
}

double Companion::strideSpeed() const { return 50.6 * panelW() / 144.0; }

void Companion::setSample(LoadedClip& clip, int index, bool flip) {
    shown = &clip;
    shownIndex = std::max(0, std::min(clip.spec.frames - 1, index));
    shownFlip = flip;
}

void Companion::enterState(PetState next, const std::string& clip, double now, int firstFrame) {
    if (next != PetState::StopWalk && next != PetState::Idle) cancelPendingTurn();
    if (next != PetState::Falling && next != PetState::Landing) drop.reset();
    if (next != PetState::Walk && next != PetState::StartWalk && next != PetState::StopWalk) walkGoal.reset();
    if (next != PetState::Hopping) hop.reset();
    std::string asset = playbackID(clip);
    LoadedClip& c = pack.clip(asset);
    if (c.spec.id != asset) {
        if (!refuge) dropToFloor(now);
        else enterState(PetState::Idle, "idle", now);
        return;
    }
    strokes.interrupt();
    bool flip = !pack.hasRightGait() && !facingLeft && (clip == "start" || clip == "walk" || clip == "stop");
    int target = std::min(c.spec.frames - 1, std::max(0, firstFrame));
    bool instant = next == PetState::Landing || (state == PetState::Falling && next == PetState::Landing);
    bool nextFlip = !pack.hasRightGait() && !facingLeft && (clip == "start" || clip == "walk" || clip == "stop");
    std::string prevClip = shown ? shown->spec.id : "";
    auto closestFrame = [&](int lo, int hi, int step) {
        int best = target;
        double bestScore = 1e9;
        for (int i = lo; i <= hi; i += std::max(1, step)) {
            double score = 0;
            int samples = 0;
            for (int y = 0; y < c.spec.maskHeight; y += 4) {
                for (int x = 0; x < c.spec.maskWidth; x += 4) {
                    double nx = (x + 0.5) / c.spec.maskWidth;
                    double ny = 1.0 - (y + 0.5) / c.spec.maskHeight;
                    bool a = shown->alpha(shownIndex, nx, ny, shownFlip) > 0.1;
                    bool b = c.alpha(i, nx, ny, flip) > 0.1;
                    if (a != b) score += 1;
                    samples++;
                }
            }
            score = samples ? score / samples : 1;
            if (score < bestScore) { bestScore = score; best = i; }
        }
        return best;
    };
    // Returning to a loop should resume near the pose we left, not snap to frame 0.
    if ((next == PetState::Idle || next == PetState::Perched) && firstFrame == 0 && shown && c.spec.loop &&
        shown->spec.id != c.spec.id && !shown->mask.empty() && !c.mask.empty()) {
        target = closestFrame(0, c.spec.frames - 1, 1);
    }
    if (next == PetState::StopWalk && firstFrame == 0 && shown && !shown->mask.empty() && !c.mask.empty()) {
        bool early = state == PetState::StartWalk && shownIndex < 8;
        int lo = early ? 10 : 0;
        int hi = std::min(c.spec.frames - 1, early ? 17 : 9);
        if (lo <= hi) target = closestFrame(lo, hi, 1);
    }
    bool blend = shown && Polish::allowCrossfade(shownFlip, nextFlip, prevClip, asset, instant, motionReduced());
    if (blend) {
        prevShown = shown;
        prevIndex = shownIndex;
        prevFlip = shownFlip;
        crossfade = 0;
        crossfadeElapsed = 0;
        bool gait = next == PetState::Walk || next == PetState::StopWalk || next == PetState::StartWalk;
        double poseDiff = 0;
        if (shown && !shown->mask.empty() && !c.mask.empty()) {
            int samples = 0;
            for (int y = 0; y < c.spec.maskHeight; y += 4) {
                for (int x = 0; x < c.spec.maskWidth; x += 4) {
                    double nx = (x + 0.5) / c.spec.maskWidth;
                    double ny = 1.0 - (y + 0.5) / c.spec.maskHeight;
                    bool a = shown->alpha(shownIndex, nx, ny, shownFlip) > 0.1;
                    bool b = c.alpha(target, nx, ny, flip) > 0.1;
                    if (a != b) poseDiff += 1;
                    samples++;
                }
            }
            poseDiff = samples ? poseDiff / samples : 1;
        }
        bool large = Polish::largePoseChange(prevClip, asset) || Polish::dissimilarPose(poseDiff);
        crossfadeDuration = motionReduced() ? 0 : crossfadeSeconds(false, gait, large);
    } else {
        prevShown = nullptr;
        crossfade = 1;
        crossfadeElapsed = crossfadeDuration;
    }
    releaseBridge.reset();
    if (pack.hasPoses && shown && (shown->spec.id == "wriggle" || shown->spec.id == "wind")) {
        if (next == PetState::SitDown) releaseBridge = "settle";
        if (next == PetState::Falling && drop && drop->cause == DropCause::Release) {
            auto curve = Polish::landingCurve(drop->height, drop->topSpeed, panelW() / 144.0);
            if (curve.flightBlend >= 0.55) releaseBridge = "flight";
        }
    }
    if (releaseBridge) {
        prevShown = nullptr;
        crossfade = 1;
    }
    state = next;
    activeClipID = clip;
    clipTime = (next == PetState::StopWalk || next == PetState::Action) ? double(target) / c.spec.fps : 0;
    gaitClipTime = clipTime * 30;
    phaseOffset = target;
    frameIndex = phaseOffset;
    pack.setActiveClip(asset);
    if (releaseBridge) {
        LoadedClip& tr = pack.clip(*releaseBridge);
        if (tr.spec.id == *releaseBridge) setSample(tr, 0, false);
        else setSample(c, target, flip);
    } else setSample(c, target, flip);
    if (host) host->requestRedraw();
}

void Companion::start(double now) {
    previousTime = now;
    nextLifeAt = now + companionRnd(14, 28);
    nextVisitAt = now + companionRnd(12, 24);
    introAt = now + 1.2;
    auto screens = host->screens();
    if (!screens.empty()) screen = screens.front();
    originalScreenMissing = false;
    if (!lastScreenKey.empty()) {
        bool found = false;
        for (auto& s : screens) if (s.key == lastScreenKey) { screen = s; found = true; break; }
        if (!found && !screens.empty()) {
            screen = screens.front();
            originalScreenMissing = true;
        }
    }
    if (prefs.root.get("pet.lastFraction")) {
        double frac = std::min(1.0, std::max(0.0, lastFraction));
        position = {screen.visible.minX() + std::max(0.0, screen.visible.w - panelW()) * frac, floorOrigin(screen.visible), panelW(), panelH()};
    } else {
        position = {screen.visible.maxX() - panelW() - 24, floorOrigin(screen.visible), panelW(), panelH()};
    }
    lastScreenKey = screen.key;
    enterState(PetState::Idle, "idle", now);
    host->place(position);
    host->setVisible(true);
    if (originalScreenMissing) host->showHint(Product::missingScreenMessage(), "info", 5, false, 1);
    if (hoyolabLinked) refreshHoYoLAB(true);
}

void Companion::maybeShowIntro(double now) {
    Product::IntroGate gate;
    gate.seen = seenIntro;
    gate.characterVisible = interactive() && !refuge;
    gate.hiddenByAvoidance = shielded && *shielded;
    gate.hiddenByRule = !interactive() && !(snoozeUntil && host && host->unixNow() < *snoozeUntil);
    gate.asleep = false;
    if (!Product::canConsumeIntro(gate) || now < introAt) return;
    host->showHint(Product::introHintText(false), "info", 6, false, 1);
    seenIntro = true;
    savePrefs();
    introAt = 1e18;
}

