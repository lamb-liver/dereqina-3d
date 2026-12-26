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

void Companion::tick() {
    if (!host) return;
    if (deferredWalk && (menuOpen || held || mode != CompanionMode::Free || !canAutonomous())) {
        cancelPendingTurn();
        visit.reset();
    }
    if (shielded && *shielded) {
        host->hideChrome();
        return;
    }
    double now = host->uptime();
    double elapsed = std::max(0.0, now - previousTime);
    double playback = Polish::clampFrameDt(elapsed);
    double dt = playback;
    previousTime = now;
    if (menuOpen) return;
    maybeShowIntro(now);
    motionClock = now;
    life.tick(dt);
    squash.advance(dt);
    if (!held) sway.advance(0, dt, false, motionReduced() ? 0 : 1);
    if (motionReduced()) {
        walkSpeed = 0;
        if (walking() && mode == CompanionMode::Free) enterState(PetState::StopWalk, "stop", now);
    }
    dragTilt = sway.angle;
    if (deferredWalk && state == PetState::Idle && turnWait > 0) {
        turnWait -= dt;
        if (turnWait <= 0) {
            double goal = *deferredWalk;
            cancelPendingTurn();
            facingLeft = pendingWalkLeft;
            turnGate.snap(facingLeft);
            planWalk(goal, screen.visible, now);
        }
    }
    if (held) {
        if (dragged) updateHeldPose(now);
        else if (canClick() && pack.hasPoses && !seat) {
            LoadedClip& look = pack.clip("look");
            if (look.spec.id == "look") setSample(look, std::min(look.spec.frames - 1, 2), false);
        }
        host->setPassThrough(false);
        host->requestRedraw();
        return;
    }
    std::string asset = playbackID(activeClipID);
    LoadedClip& clip = pack.clip(asset);
    if (drop || hop) clipTime += std::min(playback, 0.05);
    else if (state == PetState::StartWalk || state == PetState::StopWalk) clipTime += dt;
    else if (state == PetState::Walk) clipTime += dt * stridePlaybackRate(walkSpeed, strideSpeed());
    else clipTime += playback;
    double dur = double(clip.spec.frames) / std::max(1.0, clip.spec.fps);
    bool finished = false;
    if (hop && state == PetState::Hopping) frameIndex = hop->index(clipTime, clip.spec.frames);
    else if (drop && (state == PetState::Falling || state == PetState::Landing) && activeClipID == "rise")
        frameIndex = drop->index(clipTime, clip.spec.frames);
    else if (activeClipID == "stretch" && pack.stretchLimit() >= 0) {
        double end = pack.stretchLimit();
        double t = clipTime * clip.spec.fps;
        double hold = 0.32 * clip.spec.fps;
        double last = 2 * end + hold;
        finished = t >= last;
        frameIndex = int(std::lround(std::max(0.0, std::min(end, std::min(t, last - t)))));
    } else if (clip.spec.loop) {
        frameIndex = (phaseOffset + int(std::fmod(clipTime, dur) * clip.spec.fps)) % std::max(1, clip.spec.frames);
    } else {
        finished = clipTime >= dur;
        frameIndex = std::min(clip.spec.frames - 1, int(clipTime * clip.spec.fps));
    }
    if (prevShown) {
        crossfadeElapsed += playback;
        if (crossfadeElapsed >= crossfadeDuration) { prevShown = nullptr; crossfade = 1; }
        else {
            double u = crossfadeElapsed / crossfadeDuration;
            crossfade = u * u * (3 - 2 * u);
        }
    }
    bool flip = !pack.hasRightGait() && !facingLeft && (activeClipID == "start" || activeClipID == "walk" || activeClipID == "stop");
    setSample(clip, frameIndex, flip);
    if (releaseBridge) {
        double progress = *releaseBridge == "settle" ? clipTime * 15 / 9 : clipTime / std::max(0.01, drop ? drop->contactTime() : 0.01);
        if (progress < 1) {
            LoadedClip& b = pack.clip(*releaseBridge);
            if (b.spec.id == *releaseBridge) setSample(b, std::min(b.spec.frames - 1, int(progress * b.spec.frames)), false);
        } else releaseBridge.reset();
    }
    Pt cursor = host->cursor();
    if (lastUserCursor) lastCursorSpeed = hypot2(cursor.x - lastUserCursor->x, cursor.y - lastUserCursor->y) / std::max(0.008, dt);
    if (state == PetState::Idle && canClick() && pack.hasPoses && !prevShown && !lowPower() && !motionReduced()) {
        double dx = cursor.x - position.midX();
        double dy = cursor.y - (position.y + panelH() * 0.87);
        double range = panelW() * (social.contacts >= 3 ? 2.2 : 1.65);
        bool nearby = hypot2(dx, dy) <= range;
        bool moved = social.lastCursor && hypot2(cursor.x - social.lastCursor->x, cursor.y - social.lastCursor->y) > 2;
        int side = gazeGate.observe(dx / std::max(1.0, panelW()));
        bool follow = glance.allowFollow(nearby, moved, dt) && side != 0;
        if (nearby || std::abs(social.gazeX) + std::abs(social.gazeY) > 0.08) {
            social.watching += dt;
            int index = social.lookIndex(follow ? dx / (panelW() * 0.85) : 0, follow ? dy / panelW() : 0, dt, clipTime);
            double breath = 1 - std::cos(clipTime * 2 * 3.141592653589793 / 3.35);
            bool inhale = index < 45 && breath >= 0.5;
            std::string name = inhale ? "breath" : "gaze";
            int pose = inhale && breath > 1.5 ? index + 45 : index;
            LoadedClip& gaze = pack.clip(name);
            if (gaze.spec.id == name) setSample(gaze, pose, false);
        } else social.watching = 0;
        // Leaving gaze keeps clipTime so idle breathing does not restart.
    }
    if (anticipation && state == PetState::Idle && canClick()) {
        LoadedClip& c = pack.clip("look");
        if (c.spec.id == "look") setSample(c, std::min(c.spec.frames - 1, 3), false);
    }
    if (!emoteGlyph.empty()) {
        emoteAge += playback;
        if (emoteAge >= emoteDuration) emoteGlyph.clear();
    }
    if (singleTapUntil > 0 && now >= singleTapUntil) confirmTap();
    if (hoyolabLinked) {
        refreshHoYoLAB(false);
        if (energy) {
            auto live = energy->live(host->unixNow());
            batteryFrac = double(live.current) / std::max(1, live.max);
            bool full = live.current >= live.max;
            if (!full) energyAnnouncedFull = false;
            else if (Polish::mayAnnounceFull(*energy, host->unixNow(), energyFreshness(), energyAnnouncedFull) && interactive() && !refuge) {
                energyAnnouncedFull = true;
                speak("full", "絕區零電量已回滿（240/240） · " + energyFreshnessLine(), true);
            }
        }
    }
    checkReminders(now);
    maybeMorningGreet(now);
    host->setPassThrough(!interactive() || passThrough() || (held == std::nullopt && !menuOpen && !hitTest(cursor)));
    host->syncChrome();
    // Idle frames are 15 fps. Redrawing every 33 ms tick wastes CPU when the pose did not change.
    int fadeKey = int(crossfade * 40);
    int tiltKey = int(dragTilt * 10);
    int squashKey = int(squash.scaleY * 100);
    bool poseChanged = shownIndex != lastDrawnIndex || fadeKey != lastDrawnFade || tiltKey != lastDrawnTilt ||
                       squashKey != lastDrawnSquash || shownFlip != lastDrawnFlip || !emoteGlyph.empty();
    if (poseChanged) {
        lastDrawnIndex = shownIndex;
        lastDrawnFade = fadeKey;
        lastDrawnTilt = tiltKey;
        lastDrawnSquash = squashKey;
        lastDrawnFlip = shownFlip;
        host->requestRedraw();
    }

    if (refuge) return;
    Rect area = screen.visible;
    bool exploring = canAutonomous() && mode == CompanionMode::Free;
    bool dragExternal = host->buttons() != 0;
    if (auto x = curiosity.observe(cursor, position, area, dt,
                                   exploring && !deferredWalk && Polish::approachAllowed(approachCursor, dragExternal, dragExternal, lastCursorSpeed) &&
                                       state == PetState::Idle && !seat &&
                                       singleTapUntil <= 0 && social.stage < 2 && !strokes.awaitingReturn(now))) {
        double stop = Polish::approachStopX(cursor.x, position.midX(), panelW(), area.minX(), area.maxX());
        if (planWalk(stop, area, now)) { social.rest(); nextVisitAt = std::max(nextVisitAt, now + 12); return; }
    }
    if (handleWelcome(cursor, now, dt)) return;
    if (handlePetting(cursor, now)) return;
    if (strokesEnabled && canClick() && state == PetState::Idle && !seat && singleTapUntil <= 0 && position.contains(cursor.x, cursor.y) &&
        Polish::pettingAllowed(true, host->buttons() != 0, host->buttons() != 0, lastCursorSpeed, pettingDwell)) {
        double ly = (cursor.y - position.y) / panelH();
        if (ly >= 0.79 && ly <= 0.99 && visibleAlpha({cursor.x - position.x, cursor.y - position.y}) * 255 > pack.manifest.alphaThreshold) {
            if (auto response = strokes.sample((cursor.x - position.x) / panelW(), now)) {
                if (canClick()) { social.contact(now); savePrefs(); }
                std::string reply = *response;
                if (canClick() && pack.hasPoses && social.contacts >= 3 && (*response == "look" || (social.contacts == 8 && *response == "drowsy")))
                    reply = "nuzzle";
                previousLife = reply;
                bool spoken = speak("pat");
                trigger(reply);
                if (!spoken && reply == "drowsy") respond("zZ");
                else if (!spoken && reply == "tuck") respond("✦");
                return;
            }
        } else strokes.interrupt();
    }

    switch (state) {
    case PetState::Hopping: advanceHop(area, now); break;
    case PetState::Falling:
    case PetState::Landing: advanceDrop(area, now); break;
    case PetState::SitDown:
        if (!trackSeat(now)) return;
        if (finished) {
            enterState(PetState::Perched, "perch", now);
            speak("perch");
        }
        break;
    case PetState::Perched:
        if (!trackSeat(now)) return;
        if (invalidSeatSince >= 0) return;
        if (activeClipID == "swing" || activeClipID == "seatpat" || activeClipID == "seattilt") {
            if (finished || clipTime >= dur || !canClick()) {
                bool complete = canClick() && (finished || clipTime >= dur);
                if (complete) nextSwing = companionRnd(5.5, 11);
                if (complete && activeClipID == "seattilt") nextSeattilt = now + 22;
                int phase = 0;
                LoadedClip& perch = pack.clip("perch");
                if (complete && activeClipID == "seatpat" && pack.hasPoses && perch.spec.frames > 24) phase = 24;
                enterState(PetState::Perched, "perch", now, phase);
            }
            return;
        }
        if (mode == CompanionMode::Free && !stayOnSill && canAutonomous() && now >= standAt) enterState(PetState::Rising, "rise", now);
        else if (canAutonomous() && pack.hasPoses && clipTime >= nextSwing)
            enterState(PetState::Perched, "swing", now);
        else if (canAutonomous() && pack.hasClip("seattilt") && now >= nextSeattilt)
            enterState(PetState::Perched, "seattilt", now);
        break;
    case PetState::Rising:
        if (!trackSeat(now)) return;
        if (invalidSeatSince < 0 && (finished || frameIndex >= (clip.spec.frames - 1) * 31 / 35))
            dropToFloor(now, DropCause::Departure);
        break;
    case PetState::Action:
        if (finished || (clip.spec.loop && clipTime >= dur)) {
            if (queuedAction) {
                auto req = *queuedAction;
                queuedAction.reset();
                enterState(PetState::Action, req, now);
            } else {
                previousLife = activeClipID;
                enterState(PetState::Idle, "idle", now);
                stateTimeLeft = companionRnd(2, 4.5);
                nextLifeAt = std::max(nextLifeAt, now + 8);
            }
        }
        break;
    case PetState::StartWalk:
        advanceGait("start", area);
        if (finished) {
            if (deferredWalk) {
                enterState(PetState::StopWalk, "stop", now);
            } else if (walkCycles == 0) enterState(PetState::StopWalk, "stop", now);
            else enterState(PetState::Walk, "walk", now);
        }
        break;
    case PetState::StopWalk:
        advanceGait("stop", area);
        if (finished) {
            if (queuedAction) {
                auto req = *queuedAction;
                queuedAction.reset();
                facingLeft = false;
                visit.reset();
                enterState(PetState::Action, req, now);
            } else if (visit) launch(area, now);
            else if (midWalkPaused) {
                midWalkPaused = false;
                rest(now);
                if (canAutonomous()) {
                    enterState(PetState::Action, companionRnd(0, 1) < 0.55 ? "look" : "tuck", now);
                    respond("?");
                }
            }
            else {
                // A reversal stops here, not at the abandoned destination.
                if (walkGoal && !deferredWalk) position.x = clampd(*walkGoal, area.minX(), area.maxX() - panelW());
                host->place(position);
                rest(now);
            }
        }
        break;
    case PetState::Walk: {
        if (mode != CompanionMode::Free || !walkGoal) {
            visit.reset();
            enterState(PetState::StopWalk, "stop", now);
            return;
        }
        double sign = facingLeft ? -1 : 1;
        double travelTime = std::max(0.20, walkCycles * 0.6);
        double remainingTime = std::max(0.0, travelTime - walkElapsed);
        double ease = walkEaseFactor(walkElapsed, remainingTime);
        double edgeRemain = facingLeft ? position.x - area.minX() : area.maxX() - panelW() - position.x;
        if (walkGoal) edgeRemain = std::min(edgeRemain, std::abs(*walkGoal - position.x));
        double factor = std::max(0.16, ease * edgeApproachFactor(edgeRemain, panelW()));
        walkSpeed = strideSpeed() * factor;
        walkElapsed = std::min(travelTime, walkElapsed + dt * factor);
        position.x = clampd(walkOrigin + sign * walkSpan * (walkElapsed / std::max(0.001, travelTime)), area.minX(), area.maxX() - panelW());
        host->place(position);
        walkCyclesDone = int(walkElapsed / 0.6);
        int cyclesLeft = std::max(0, walkCycles - walkCyclesDone);
        if (!midWalkPaused && !visit && walkCyclesDone >= 1 && cyclesLeft >= 1 &&
            companionRnd(0, 1) < midWalkPauseChance(life.mood, walkCyclesDone, cyclesLeft) * dt * 1.8) {
            midWalkPaused = true;
            enterState(PetState::StopWalk, "stop", now);
            break;
        }
        if (walkElapsed >= travelTime) enterState(PetState::StopWalk, "stop", now);
        break;
    }
    case PetState::Idle:
        if (deferredWalk || turnWait > 0) return;
        if (!canAutonomous() || singleTapUntil > 0 || strokes.awaitingReturn(now)) return;
        if (canAutonomous()) {
            social.away += dt;
            bool moving = social.lastCursor && hypot2(cursor.x - social.lastCursor->x, cursor.y - social.lastCursor->y) > 2;
            social.lastCursor = cursor;
            bool nearby = position.insetBy(-24, -24).contains(cursor.x, cursor.y);
            if (moving && nearby) {
                bool returning = social.stage >= 2;
                social.rest();
                if (returning && !queuedAction && singleTapUntil <= 0) {
                    if (reminderHoldsSpeech()) {
                        social.rest();
                        return;
                    }
                    std::string reply = Rules::returnClip(social.contacts, pack.hasPoses);
                    enterState(PetState::Action, reply, now);
                    bool spoken = speak("return");
                    if (!spoken && social.contacts < 3) respond("♪");
                    return;
                }
            }
            if (social.away >= Rules::awayDrowsyAfter(localHour()) && social.stage < 2) {
                social.stage = 2;
                enterState(PetState::Action, "drowsy", now);
                respond("zZ");
                return;
            }
            if (social.away >= 45 && social.stage == 0) {
                social.stage = 1;
                enterState(PetState::Action, "look", now);
                respond("?");
                return;
            }
            if (social.stage >= 2) {
                if (social.away < 150) return;
                social.rest();
                stateTimeLeft = 3;
                nextLifeAt = now + 18;
            }
        } else { social.rest(); social.lastCursor.reset(); }
        stateTimeLeft -= dt;
        if (exploring && seekSill && !visit && now >= nextVisitAt) {
            nextVisitAt = now + companionRnd(18, 36);
            if (auto sillHit = nearbySill(area)) { startVisit(*sillHit, area, now); return; }
        }
        if (canAutonomous() && now >= nextLifeAt) {
            nextLifeAt = now + companionRnd(18, 38);
            facingLeft = false;
            enterState(PetState::Action, nextLifeAction(), now);
            return;
        }
        if (mode == CompanionMode::Free && canAutonomous() && stateTimeLeft <= 0) chooseTarget(area);
        break;
    }
}

bool Companion::handlePetting(Pt cursor, double now) {
    if (position.contains(cursor.x, cursor.y)) pettingDwell += 0.03;
    else pettingDwell = 0;
    if (!strokesEnabled || !canClick() || lowPower() || motionReduced() || state != PetState::Idle || seat || held ||
        singleTapUntil > 0 || host->buttons() != 0 || !position.contains(cursor.x, cursor.y) ||
        !Polish::pettingAllowed(true, false, false, lastCursorSpeed, pettingDwell)) {
        petting.interrupt();
        return false;
    }
    double nx = (cursor.x - position.x) / panelW();
    double ny = (cursor.y - position.y) / panelH();
    bool over = visibleAlpha({cursor.x - position.x, cursor.y - position.y}) * 255 > pack.manifest.alphaThreshold;
    auto reply = petting.sample(nx, ny, now, over, false);
    if (!reply) return false;
    social.contact(now);
    savePrefs();
    inactivity.note(now);
    life.noteInteraction();
    previousLife = *reply;
    life.remember(*reply);
    bool spoken = speak("pat");
    trigger(*reply);
    if (!spoken && *reply != "nuzzle") respond("♪");
    return true;
}

bool Companion::handleWelcome(Pt cursor, double now, double dt) {
    bool moved = lastUserCursor && hypot2(cursor.x - lastUserCursor->x, cursor.y - lastUserCursor->y) > 2.5;
    lastUserCursor = cursor;
    bool welcome = inactivity.observe(now, moved || host->buttons() != 0);
    if (!welcome || !canAutonomous()) return false;
    if (state != PetState::Idle || seat || refuge) return false;
    if (reminderHoldsSpeech()) return false;
    std::string reply = Rules::returnClip(social.contacts, pack.hasPoses);
    previousLife = reply;
    life.remember(reply);
    life.noteInteraction();
    enterState(PetState::Action, reply, now);
    bool spoken = speak("return");
    if (!spoken && social.contacts < 3) respond("♪");
    (void)dt;
    return true;
}
