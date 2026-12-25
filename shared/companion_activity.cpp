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

void Companion::applyProtection(bool hide, double now, bool immediate) {
    if (hide || immediate) clearSince.reset();
    else if ((shielded && *shielded) || refuge) {
        if (!clearSince) clearSince = now;
        if (now - *clearSince < 2.0) return;
    }
    if (shielded && *shielded == hide && !refuge) return;
    bool wasResting = refuge.has_value();
    refuge.reset();
    shielded = hide;
    if (hide) {
        host->setVisible(false);
        host->hideChrome();
        pack.trimCache();
        held.reset();
        dragged = false;
        grabSpeech.end();
        queuedAction.reset();
        singleTapUntil = 0;
        tapRepeat.reset();
        anticipation.reset();
    } else {
        if (wasResting || (!freeRoamDesktop && !seat && position.y > floorOrigin(screen.visible) + 0.5 && state != PetState::Falling))
            dropToFloor(now);
        host->setVisible(true);
        host->place(position);
    }
}

void Companion::restOnDisplay(const ScreenInfo& display, double now) {
    refuge = display.visible;
    screen = display;
    shielded = false;
    position = {display.visible.maxX() - panelW() - 14, floorOrigin(display.visible), panelW(), panelH()};
    host->place(position);
    enterState(PetState::Idle, "idle", now);
    host->setVisible(true);
}

void Companion::refreshActivity(bool immediate) {
    if (!host) return;
    double now = host->uptime();
    onBatteryPower = host->onBattery();
    checkReminders(now);
    if (snoozeUntil && host->unixNow() < *snoozeUntil) { applyProtection(true, now); return; }
    if (snoozeUntil) snoozeUntil.reset();
    auto screens = host->screens();
    if (screens.empty()) { applyProtection(true, now); return; }
    screen = screens.front();
    for (auto& s : screens) if (s.visible.contains(position.midX(), position.minY() + 4) || s.frame.contains(position.midX(), position.midY())) screen = s;
    auto wins = host->windows();
    auto front = host->frontPid();
    bool frontIsSystem = host->frontIsSystem();
    std::vector<ActivityWindow> classified;
    for (auto& w : wins) {
        w.game = host->classifyGame(w);
        if (playSession.includeWindow(w, front, frontIsSystem, [&] {
                std::vector<Rect> d; for (auto& s : screens) d.push_back(s.frame); return d;
            }()))
            classified.push_back(w);
    }
    bool activeGame = front && [&] {
        for (auto& w : classified) if (w.pid == *front && w.game) return true;
        return false;
    }();
    std::vector<Rect> displays;
    std::vector<bool> fits;
    for (auto& s : screens) {
        displays.push_back(s.frame);
        fits.push_back(s.visible.w >= panelW() + 24 && s.visible.h >= panelH() + 24);
    }
    auto route = playSession.destination(front, activeGame, classified, displays, fits, 0, now, avoidFullscreen);
    if (route.kind == GameShield::Destination::Normal) applyProtection(false, now, immediate);
    else if (route.kind == GameShield::Destination::Hidden) applyProtection(true, now);
    else restOnDisplay(screens[std::min(route.index, int(screens.size()) - 1)], now);
}
