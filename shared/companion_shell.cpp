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

void Companion::togglePass() {
    if (temporaryUntil) temporaryUntil.reset();
    else lockClickThrough = !lockClickThrough;
    savePrefs();
    host->announcePass(passThrough());
}

void Companion::toggleHide() {
    if (snoozeUntil) cancelHide();
    else { snoozeUntil = 1e18; refreshActivity(); }
}

void Companion::hideFor(double minutes) {
    snoozeUntil = host->unixNow() + minutes * 60;
    refreshActivity();
}

void Companion::cancelHide() {
    snoozeUntil.reset();
    refreshActivity();
}

void Companion::setMode(CompanionMode m) {
    mode = m;
    savePrefs();
}

void Companion::setWidth(int pt) {
    widthPt = std::min(216, std::max(108, pt));
    position.w = panelW();
    position.h = panelH();
    if (!seat && !freeRoamDesktop) position.y = floorOrigin(screen.visible);
    host->place(position);
    savePrefs();
}

void Companion::toggleFreeRoam() {
    freeRoamDesktop = !freeRoamDesktop;
    savePrefs();
    if (!freeRoamDesktop && !seat && !refuge && position.y > floorOrigin(screen.visible) + 3)
        dropToFloor(host->uptime(), DropCause::Interrupted);
}

void Companion::toggleApproachCursor() {
    approachCursor = !approachCursor;
    exploreEnabled = approachCursor || seekSill;
    if (!approachCursor) {
        curiosity.reset();
        if (walking() && !visit) enterState(PetState::StopWalk, "stop", host ? host->uptime() : 0);
    }
    savePrefs();
}

void Companion::toggleSeekSill() {
    seekSill = !seekSill;
    exploreEnabled = approachCursor || seekSill;
    if (!seekSill) visit.reset();
    savePrefs();
}

void Companion::togglePinned() {
    pinned = !pinned;
    savePrefs();
    if (host) host->syncChrome();
}

void Companion::stayHereOnSill() {
    if (!seat) return;
    stayOnSill = true;
    mode = CompanionMode::Stay;
    savePrefs();
}

void Companion::resetToDefaults() {
    mode = CompanionMode::Free;
    pinned = true;
    lockClickThrough = false;
    followAllSpaces = true;
    approachCursor = true;
    seekSill = true;
    exploreEnabled = true;
    lifeEnabled = true;
    strokesEnabled = true;
    responsive = true;
    hoverChrome = true;
    reduceMotion = false;
    widthPt = 144;
    lastFraction = 0.82;
    stayOnSill = false;
    passHotkey = {};
    hideHotkey = {};
    reminderKind.clear();
    reminderFireAt = 0;
    savePrefs();
}

void Companion::returnToFloor() {
    if (seat || refuge) return;
    position.y = floorOrigin(screen.visible);
    host->place(position);
}
