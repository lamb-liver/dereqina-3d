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

void Companion::respond(const std::string& glyph) {
    if (!emotesEnabled || passThrough() || !interactive()) return;
    if (motionReduced()) {
        emoteGlyph = glyph;
        emoteAge = 0;
        emoteDuration = 1.35;
        emoteDrift = 0;
        return;
    }
    emoteGlyph = glyph;
    emoteAge = 0;
    emoteDuration = 1.35;
    emoteDrift = 3;
}

void Companion::confirmTap() {
    singleTapUntil = 0;
    anticipation.reset();
    double now = host->uptime();
    if (interactive() && seatedTap == seat.has_value() && !held && !passThrough() && !menuOpen && !dragged) {
        if (canClick()) {
            std::string key = grabbedDialogue.empty() ? Rules::zoneName(grabbedZone) : grabbedDialogue;
            bool tease = tapRepeat.note(key, now);
            bool spoken = speak(tease ? "repeat" : key);
            if (!spoken) {
                switch (grabbedZone) {
                case PetTouch::Head:
                case PetTouch::Beret: break;
                case PetTouch::LeftShoe:
                case PetTouch::RightShoe: respond("!"); break;
                case PetTouch::Shoulder: respond("✦"); break;
                case PetTouch::Coat: respond("♪"); break;
                }
            }
        } else {
            switch (grabbedZone) {
            case PetTouch::Head:
            case PetTouch::Beret: break;
            case PetTouch::LeftShoe:
            case PetTouch::RightShoe: respond("!"); break;
            case PetTouch::Shoulder: respond("✦"); break;
            case PetTouch::Coat: respond("♪"); break;
            }
        }
        if (!seat) trigger(canClick() && pack.hasClip(touchReply(grabbedZone)) ? touchReply(grabbedZone) : "greeting");
    }
}

void Companion::tap(int count) {
    singleTapUntil = 0;
    anticipation.reset();
    double now = host->uptime();
    if (canClick() && count == 1 && social.contact(now)) savePrefs();
    inactivity.note(now);
    life.noteInteraction();
    if (count >= 2) {
        tapRepeat.reset();
        if (count == 2 && pack.stretchEnabled()) {
            trigger("stretch");
            respond("✦");
        }
        return;
    }
    PetTouch zone = canClick() && (pack.hasPoses || !pack.characterZones.empty()) ? grabbedZone : PetTouch::Coat;
    if (quiet()) {
        switch (zone) {
        case PetTouch::Head:
        case PetTouch::Beret: break;
        case PetTouch::LeftShoe:
        case PetTouch::RightShoe: respond("!"); break;
        case PetTouch::Shoulder: respond("✦"); break;
        case PetTouch::Coat: respond("♪"); break;
        }
    }
    seatedTap = seat.has_value();
    singleTapUntil = now + host->doubleClickInterval();
    if (seat) {
        standAt = std::max(standAt, now + 6);
        if (state == PetState::Perched && canClick() && pack.hasPoses) {
            std::string id = (zone == PetTouch::LeftShoe || zone == PetTouch::RightShoe) ? "swing" : "seatpat";
            if (pack.hasClip(id) && activeClipID != id) enterState(PetState::Perched, id, now);
        }
        return;
    }
    if (state == PetState::Idle && canClick() && pack.hasPoses) {
        anticipation = {"look", now};
        pack.prefetch("look");
    }
    pendingClicks = 1;
}

void Companion::trigger(const std::string& clipID) {
    singleTapUntil = 0;
    if (refuge || (shielded && *shielded) || (clipID == "stretch" && !pack.stretchEnabled())) return;
    double now = host->uptime();
    social.rest();
    if (state == PetState::Action) {
        if (activeClipID != clipID) queuedAction = clipID;
        return;
    }
    if (walking()) {
        visit.reset();
        queuedAction = clipID;
        if (state != PetState::StopWalk) enterState(PetState::StopWalk, "stop", now);
        return;
    }
    if (drop || state == PetState::Rising) {
        queuedAction = clipID;
        return;
    }
    if (seat) {
        stayOnSill = false;
        queuedAction = clipID;
        enterState(PetState::Rising, "rise", now);
        return;
    }
    visit.reset();
    facingLeft = false;
    enterState(PetState::Action, clipID, now);
}

void Companion::grab(Pt p) {
    if (deferredWalk) {
        cancelPendingTurn();
        visit.reset();
    }
    {
        double nx = (p.x - position.x) / panelW(), ny = (p.y - position.y) / panelH();
        grabbedZone = touchPack(nx, ny, seat.has_value(), pack);
        grabbedDialogue = touchDialogueKey(nx, ny, seat.has_value(), pack);
    }
    curiosity.reset(5);
    motion = FollowThrough();
    social.rest();
    if (canClick() && pack.hasPoses) pack.prefetch("look");
    emoteGlyph.clear();
    strokes.interrupt();
    singleTapUntil = 0;
    anticipation.reset();
    queuedAction.reset();
    preview.reset();
    sillGuide.reset();
    if (hop) dropToFloor(host->uptime());
    held = Pt{p.x - position.x, p.y - position.y};
    grabPanelW = panelW();
    grabPanelH = panelH();
    sizeAppliedThisDrag = false;
    hop.reset();
    dragMotion.begin(p, host->uptime());
    grabStart = p;
    lastPointer = p;
    dragged = false;
}

void Companion::drag(Pt p) {
    if (!held) return;
    if (!dragged && !Polish::dragExceeded(p.x - grabStart.x, p.y - grabStart.y)) return;
    double now = host->uptime();
    if (!dragged) {
        grabSpeech.begin(now);
        grabSpeech.noteLift(speak("lift"));
        tapRepeat.reset();
        pack.prefetch("rise");
        if (pack.hasPoses && canClick() && !lowPower() && !motionReduced()) pack.prefetch("wind");
        bool fromSeat = seat.has_value() || (shown && (shown->spec.id == "perch" || shown->spec.id == "swing" ||
                                                       shown->spec.id == "seatpat" || shown->spec.id == "seattilt" ||
                                                       shown->spec.id == "sit"));
        // A seated pose cannot stay in the air. Start the held pose at once.
        if (pack.externalGrab || sway.grip) sway = DragSway{};
        lastGrabUpdate = now;
        liftTime = fromSeat ? now - Rules::kHeldPoseDelay : now;
        singleTapUntil = 0;
        anticipation.reset();
        queuedAction.reset();
    }
    lastPointer = p;
    dragMotion.sample(p, now);
    dragged = true;
    inactivity.note(now);
    life.noteInteraction();
    visit.reset();
    seat.reset();
    queuedAction.reset();
    invalidSeatSince = -1;
    insideShelf = false;
    auto screens = host->screens();
    ScreenInfo* next = nullptr;
    for (auto& s : screens) {
        if (s.visible.w < 32 || s.visible.h < 32) continue;
        if (s.frame.contains(p.x, p.y)) { next = &s; break; }
    }
    if (next && next->key != screen.key) {
        screen = *next;
        if (!sizeAppliedThisDrag && (std::abs(screen.scale - 1) > 0.01 || std::abs(panelW() - grabPanelW) > 0.5)) {
            Polish::GrabAnchor grab{held->x, held->y, grabPanelW, grabPanelH};
            grab = Polish::rescaleGrab(grab, panelW(), panelH());
            held = Pt{grab.x, grab.y};
            sizeAppliedThisDrag = true;
        }
    }
    Rect rect = screen.visible;
    position.x = clampd(p.x - held->x, rect.minX(), rect.maxX() - panelW());
    position.y = clampd(p.y - held->y, rect.minY(), rect.maxY() - panelH());
    position.w = panelW();
    position.h = panelH();
    host->place(position);
    updateHeldPose(now);
}

void Companion::updatePreview(double now) {
    if (!dragged || !held || !interactive() || passThrough()) {
        preview.reset();
        sillGuide.reset();
        return;
    }
    auto hit = sill(sitPoint(), lastPointer);
    if (!hit) { preview.reset(); sillGuide.reset(); return; }
    preview = hit;
    sillGuide = hit->line.offsetBy(-position.x, -position.y);
    (void)now;
}

void Companion::updateHeldPose(double now) {
    updatePreview(now);
    speakHeld(now);
    double t = now - liftTime - Rules::kHeldPoseDelay;
    Vec v = dragMotion.velocity(now);
    auto level = lowPower() ? std::optional<int>{} : motion.sample(v, now, panelW() / 144.0);
    if (t >= 0 && canRespond() && pack.hasPoses) {
        if (!pack.hasDragWind()) level.reset();
        std::string name = level ? "wind" : "wriggle";
        LoadedClip& c = pack.clip(name);
        if (c.spec.id == name) {
            const double f = pack.externalGrab ? t + 0.003 : std::min(t, 2.4) + std::max(0.0, t - 2.4) * 0.36;
            const int period = level ? 24 : c.spec.frames;
            const int index = level.value_or(0) * 24 + int(std::fmod(f * c.spec.fps, period));
            if (!shown || (shown->spec.id != "wriggle" && shown->spec.id != "wind")) {
                bool fromSeat = shown && (shown->spec.id == "perch" || shown->spec.id == "swing" ||
                                          shown->spec.id == "seatpat" || shown->spec.id == "seattilt" ||
                                          shown->spec.id == "sit");
                if (fromSeat) {
                    prevShown = nullptr;
                    crossfade = 1;
                    crossfadeElapsed = crossfadeDuration;
                } else {
                    prevShown = shown;
                    prevIndex = shownIndex;
                    prevFlip = shownFlip;
                    crossfade = 0;
                    crossfadeElapsed = 0;
                    crossfadeDuration = motionReduced() ? 0 : 0.12;
                }
            }
            setSample(c, index, false);
        }
    }
    const double dt = pack.externalGrab ? clampd(now - lastGrabUpdate, 0, 0.05) : 1.0 / 30.0;
    lastGrabUpdate = now;
    if (prevShown) {
        crossfadeElapsed += dt;
        if (crossfadeDuration <= 0 || crossfadeElapsed >= crossfadeDuration) { prevShown = nullptr; crossfade = 1; }
        else {
            double u = crossfadeElapsed / crossfadeDuration;
            crossfade = u * u * (3 - 2 * u);
        }
    }
    double clearance = position.y - floorOrigin(screen.visible);
    double freedom = clampd(clearance / 32, 0, 1);
    if (pack.externalGrab && motionReduced()) sway = DragSway{};
    else {
        if (pack.externalGrab && held) sway.grip = Pt{held->x / panelW(), held->y / panelH()};
        sway.advance(v.dx, dt, true, preview ? 0 : freedom);
    }
    dragTilt = sway.angle;
}

void Companion::release(int clicks, Pt p) {
    if (!held) return;
    auto shownPreview = preview;
    if (p.x != lastPointer.x || p.y != lastPointer.y) drag(p);
    held.reset();
    double now = host->uptime();
    previousTime = now;
    if (dragged && tryPerch(sitPoint(), std::nullopt, shownPreview ? &*shownPreview : nullptr, p)) {
        if (sway.grip) { sway = DragSway{}; dragTilt = 0; }
        respond("♪");
        dragged = false;
        grabSpeech.end();
        return;
    }
    if (dragged) {
        dragged = false;
        auto event = grabSpeech.releaseEvent(false, now);
        if (!event.empty()) speak(event);
        grabSpeech.end();
        Vec impulse = dragMotion.release(now);
        dropToFloor(now, DropCause::Release, impulse.dy, impulse.dx);
        return;
    }
    if (!drop) tap(clicks);
}
