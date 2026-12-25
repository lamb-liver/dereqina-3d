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

void Companion::dropToFloor(double now, DropCause cause, double downward, double horizontal) {
    curiosity.reset();
    strokes.interrupt();
    singleTapUntil = 0;
    walkGoal.reset();
    drop.reset();
    seat.reset();
    visit.reset();
    hop.reset();
    insideShelf = false;
    nextVisitAt = now + companionRnd(35, 70);
    Rect area = screen.visible;
    position.x = clampd(position.x, area.minX(), area.maxX() - panelW());
    if (freeRoamDesktop) {
        position.y = clampd(position.y, floorOrigin(area), area.maxY() - panelH());
        finishLanding(area, now, true);
        return;
    }
    double height = position.y - floorOrigin(area);
    if (height <= Polish::kLowDropHeight) { finishLanding(area, now); return; }
    double start = 31;
    if (shown) {
        double progress = double(shownIndex) / std::max(1, shown->spec.frames - 1);
        if (shown->spec.id == "perch" || shown->spec.id == "swing" || shown->spec.id == "seatpat" ||
            shown->spec.id == "seattilt") start = 0;
        else if (shown->spec.id == "rise") start = progress * 35;
        else if (shown->spec.id == "sit") start = (1 - progress) * 35;
    }
    DropPlan plan(cause, height, panelW() / 144.0, downward, start, position.x, horizontal, area.minX(),
                  std::max(area.minX(), area.maxX() - panelW()));
    drop = plan;
    facingLeft = false;
    LoadedClip& rise = pack.clip("rise");
    bool valid = rise.spec.id == "rise" && rise.spec.frames >= 12;
    enterState(PetState::Falling, valid ? "rise" : "idle", now, valid ? plan.index(0, rise.spec.frames) : 0);
}

void Companion::advanceDrop(const Rect& area, double now) {
    if (!drop) { finishLanding(area, now); return; }
    if (state == PetState::Falling) {
        position.x = drop->horizontal(clipTime);
        position.y = floorOrigin(area) + drop->remaining(clipTime);
        host->place(position);
        if (clipTime >= drop->contactTime()) {
            state = PetState::Landing;
            auto curve = Polish::landingCurve(drop->height, drop->topSpeed, panelW() / 144.0);
            squash.impact(drop->topSpeed * std::max(0.15, curve.impact), panelW() / 144.0);
            prevShown = nullptr;
            crossfade = 1;
        }
    }
    if (clipTime >= drop->duration()) finishLanding(area, now);
}

void Companion::finishLanding(const Rect& area, double now, bool keepY) {
    if (!keepY) position.y = floorOrigin(area);
    host->place(position);
    drop.reset();
    auto pending = queuedAction;
    queuedAction.reset();
    facingLeft = false;
    stateTimeLeft = companionRnd(1.5, 3.5);
    if (pending) enterState(PetState::Action, *pending, now);
    else enterState(PetState::Idle, "idle", now);
}

double Companion::seatLevel(const Rect& box, const Rect& area) const {
    return std::min(box.maxY(), area.maxY() - panelH() * (1 - pack.manifest.seatYFrac));
}

std::vector<std::pair<unsigned long long, Rect>> Companion::windowRects() {
    std::vector<std::pair<unsigned long long, Rect>> out;
    for (auto& w : host->windows()) {
        if (!w.onScreen || w.layer != 0 || w.bounds.w < 90 || w.bounds.h < 48) continue;
        out.push_back({w.id, w.bounds});
    }
    return out;
}

bool Companion::land(const Rect& box, double x) {
    Rect area = screen.visible;
    double y = seatLevel(box, area);
    if (y < box.minY() + 8 || box.maxY() > area.maxY() + 32) return false;
    double anchorX = x - panelW() * pack.manifest.sitXFrac;
    Pt origin{clampd(anchorX, area.minX(), area.maxX() - panelW()), y - panelH() * pack.manifest.seatYFrac};
    if (origin.y + panelH() * 0.88 > area.maxY() || origin.y < area.minY() - 6) return false;
    insideShelf = y < box.maxY() - 0.5;
    position = {origin.x, origin.y, panelW(), panelH()};
    host->place(position);
    return true;
}

std::optional<Support> Companion::sill(Pt point, std::optional<Pt> pointer) {
    Rect area = screen.visible;
    double anchor = panelW() * pack.manifest.sitXFrac;
    double base = panelH() * pack.manifest.seatYFrac;
    auto windows = windowRects();
    std::vector<Rect> front;
    for (auto& item : windows) {
        Rect box = item.second;
        double y = seatLevel(box, area);
        bool nearPointer = pointer && std::abs(pointer->y - box.maxY()) <= 20 && pointer->x >= box.minX() && pointer->x <= box.maxX();
        bool nearHip = std::abs(point.y - box.maxY()) <= 28.000001;
        double sole = point.y - base + panelH() * pack.manifest.footYFrac;
        bool nearSole = pointer && std::abs(sole - box.maxY()) <= 14;
        bool topEdge = pointer && y < box.maxY() && std::abs(point.y - y) <= 3 && box.maxY() <= area.maxY() + 32;
        bool xok = (box.minX() <= point.x + 1e-6 && point.x <= box.maxX() + 1e-6) || nearPointer;
        if ((nearPointer || nearHip || nearSole || topEdge) && (pointer || y >= box.maxY() - 1e-6) &&
            box.maxY() <= area.maxY() + 32 && y >= box.minY() + 8 && y - base >= area.minY() - 1e-6 && xok) {
            auto insets = Safety::titlebarInsets(platform);
            double left = std::max(box.minX() + insets.left, area.minX() + anchor);
            double right = std::min(box.maxX() - insets.right, area.maxX() - panelW() + anchor);
            if (left <= right) {
                double x = clampd(point.x, left, right);
                if ((nearPointer || std::abs(x - point.x) <= 24.01) && Safety::seatClearsTitlebar(x, box.minX(), box.maxX(), insets)) {
                    double lip = std::min(box.maxY() - 5, y - 1);
                    bool covered = false;
                    if (y < box.maxY() - 0.5)
                        for (auto& f : front) if (f.contains(x, box.maxY() - 5)) covered = true;
                    if (!covered) {
                        double half = std::min(58.0, panelW() * 0.34);
                        double lo = std::max(box.minX() + 2, x - half);
                        double hi = std::min(box.maxX() - 2, x + half);
                        for (auto& cover : front) if (cover.minY() <= lip && cover.maxY() > lip) {
                            if (cover.maxX() <= x) lo = std::max(lo, cover.maxX() + 1);
                            else hi = std::min(hi, cover.minX() - 1);
                        }
                        if (x - lo >= 12 && hi - x >= 12)
                            return Support{item.first, box, x, Rect{lo, y - 1.5, hi - lo, 3}};
                    }
                }
            }
        }
        front.push_back(box);
    }
    return std::nullopt;
}

bool Companion::tryPerch(Pt point, std::optional<unsigned long long> expected, const Support* shownSupport, std::optional<Pt> pointer) {
    auto target = sill(point, pointer);
    if (!target) return false;
    if (expected && *expected != target->id) return false;
    if (shownSupport && (shownSupport->id != target->id || std::abs(shownSupport->box.maxY() - target->box.maxY()) > 6)) return false;
    if (!land(target->box, target->x)) return false;
    double now = host->uptime();
    seat = Seat{target->id, (target->x - target->box.minX()) / target->box.w};
    nextSwing = companionRnd(1.2, 2.8);
    // Keep the existing random sequence. Seated tilt uses a fixed first delay.
    nextSeattilt = now + 16;
    trackedWindow = target->box;
    visit.reset();
    hop.reset();
    invalidSeatSince = -1;
    stableSince = now;
    standAt = now + companionRnd(24, 45);
    facingLeft = false;
    enterState(PetState::SitDown, "sit", now);
    return true;
}

bool Companion::trackSeat(double now) {
    if (!seat) { dropToFloor(now, DropCause::LostSupport); return false; }
    auto windows = windowRects();
    double grace = 0.08;
    for (size_t i = 0; i < windows.size(); i++) {
        if (windows[i].first != seat->id) continue;
        Rect box = windows[i].second;
        double x = box.minX() + box.w * seat->fraction;
        grace = 0.20;
        double level = seatLevel(box, screen.visible);
        double lip = std::min(box.maxY() - 5, level - 1);
        bool blocked = false;
        for (size_t j = 0; j < i; j++)
            if (windows[j].second.contains(x, lip) || windows[j].second.contains(x, box.maxY() - 5)) blocked = true;
        if (!blocked && land(box, x)) {
            trackedWindow = box;
            invalidSeatSince = -1;
            return true;
        }
    }
    if (invalidSeatSince < 0) invalidSeatSince = now;
    if (now - invalidSeatSince < grace) return true;
    stayOnSill = false;
    dropToFloor(now, DropCause::LostSupport);
    return false;
}

std::optional<std::pair<unsigned long long, Pt>> Companion::nearbySill(const Rect& area) {
    auto windows = windowRects();
    double base = panelH() * pack.manifest.seatYFrac;
    double ax = panelW() * pack.manifest.sitXFrac;
    std::optional<std::pair<unsigned long long, Pt>> best;
    double bestScore = 1e300;
    double floor = floorOrigin(area);
    for (size_t index = 0; index < windows.size(); index++) {
        auto [id, box] = windows[index];
        double y = box.maxY(), rise = y - base - floor;
        auto insets = Safety::titlebarInsets(platform);
        double left = std::max(box.minX() + insets.left, area.minX() + ax);
        double right = std::min(box.maxX() - insets.right, area.maxX() - panelW() + ax);
        if (rise < 16 || rise > 2 * panelH() || y - base + panelH() > area.maxY() || left > right) continue;
        double xs[] = {clampd(sitPoint().x, left, right), left, right, (left + right) / 2};
        for (double x : xs) {
            double dx = std::abs(x - sitPoint().x);
            if (dx >= 3.6 * panelW()) continue;
            Rect clearance{x - 14, y - 7, 28, 8};
            bool covered = false;
            for (size_t j = 0; j < index; j++) if (windows[j].second.intersects(clearance)) covered = true;
            if (covered) continue;
            double score = dx + 0.55 * rise;
            if (score < bestScore) { bestScore = score; best = {id, Pt{x, y}}; }
        }
    }
    return best;
}

std::optional<Pt> Companion::visitTarget(const Rect& area) {
    if (!visit) return std::nullopt;
    auto hit = sill(visit->second, std::nullopt);
    if (!hit || hit->id != visit->first || std::abs(hit->box.maxY() - visit->second.y) >= 3) return std::nullopt;
    Pt origin{hit->x - panelW() * pack.manifest.sitXFrac, hit->box.maxY() - panelH() * pack.manifest.seatYFrac};
    double rise = origin.y - floorOrigin(area);
    if (origin.x < area.minX() || origin.x + panelW() > area.maxX() || origin.y + panelH() > area.maxY() || rise < 0 || rise > 2 * panelH())
        return std::nullopt;
    return origin;
}

void Companion::startVisit(std::pair<unsigned long long, Pt> planned, const Rect& area, double now) {
    visit = planned;
    auto goal = visitTarget(area);
    if (!goal) { visit.reset(); return; }
    if (!planWalk(goal->x, area, now)) launch(area, now);
}

void Companion::launch(const Rect& area, double now) {
    auto goal = visitTarget(area);
    if (!goal || !visit || std::abs(goal->x - position.x) > strideSpeed() * 36 / 30 + 5) { rest(now); return; }
    if (goal->y - position.y <= 4 && std::abs(goal->x - position.x) < 4) {
        if (!tryPerch(visit->second, visit->first, nullptr, std::nullopt)) rest(now);
        return;
    }
    LoadedClip& rise = pack.clip("rise");
    if (rise.spec.id != "rise") { rest(now); return; }
    facingLeft = false;
    checkedLaunch = checkedCrest = false;
    hop = SillHop({position.x, position.y}, *goal, panelW() / 144.0, area.maxY() - panelH());
    enterState(PetState::Hopping, "rise", now, hop->index(0, rise.spec.frames));
}

void Companion::advanceHop(const Rect& area, double now) {
    if (!hop || !visit) { dropToFloor(now); return; }
    bool leaving = !checkedLaunch && clipTime >= hop->prepare;
    bool crest = !checkedCrest && clipTime >= hop->prepare + hop->flight * 0.65;
    if (leaving || crest) {
        auto end = visitTarget(area);
        if (!end || hypot2(end->x - hop->to.x, end->y - hop->to.y) >= 3) {
            if (leaving) rest(now);
            else dropToFloor(now, DropCause::LostSupport);
            return;
        }
        if (leaving) checkedLaunch = true;
        if (crest) checkedCrest = true;
    }
    Pt p = hop->point(clipTime);
    position.x = p.x; position.y = p.y;
    host->place(position);
    if (clipTime >= hop->duration()) {
        if (!visitTarget(area) || !tryPerch(visit->second, visit->first, nullptr, std::nullopt))
            dropToFloor(now, DropCause::LostSupport);
    }
}

bool Companion::planWalk(double x, const Rect& area, double now) {
    double right = std::max(area.minX(), area.maxX() - panelW());
    double goal = clampd(x, area.minX(), right);
    double delta = goal - position.x;
    double minimumWalk = strideSpeed() * (26 + 10) / 30 + 2;
    if (std::abs(delta) < minimumWalk) return false;
    bool wantLeft = delta < 0;
    if (walking() && wantLeft != facingLeft) {
        pendingWalkLeft = wantLeft;
        deferredWalk = goal;
        turnWait = 0.22;
        if (state != PetState::StopWalk) enterState(PetState::StopWalk, "stop", host ? host->uptime() : 0);
        return true;
    }
    if (wantLeft != facingLeft && turnWait <= 0 && !deferredWalk) {
        pendingWalkLeft = wantLeft;
        deferredWalk = goal;
        turnWait = 0.22;
        return true;
    }
    facingLeft = wantLeft;
    turnGate.snap(facingLeft);
    cancelPendingTurn();
    double stride = strideSpeed() * 0.6;
    double edges = facingLeft ? position.x - area.minX() : right - position.x;
    double fixed = strideSpeed() * 36 / 30;
    int count = int(std::max(0.0, std::round((std::abs(delta) - fixed) / stride)));
    walkCycles = std::min(count, int(std::max(0.0, std::floor((edges - fixed) / stride))));
    double sign = facingLeft ? -1 : 1;
    walkGoal = position.x + sign * (fixed + stride * walkCycles);
    walkElapsed = 0;
    walkSpan = stride * walkCycles;
    walkOrigin = position.x + sign * strideSpeed() * 26 / 30;
    walkSpeed = 0;
    lastWalkX = position.x;
    walkCyclesDone = 0;
    midWalkPaused = false;
    enterState(PetState::StartWalk, "start", now);
    return true;
}

void Companion::chooseTarget(const Rect& area) {
    double reach = std::min(area.w * 0.6, strideSpeed() * companionRnd(3, 7));
    double left = position.x - area.minX();
    double right = area.maxX() - panelW() - position.x;
    double minimumWalk = strideSpeed() * 36 / 30 + 2;
    std::vector<std::pair<double, double>> dirs;
    if (left >= minimumWalk) dirs.push_back({-1, left});
    if (right >= minimumWalk) dirs.push_back({1, right});
    if (dirs.empty()) { stateTimeLeft = 5; return; }
    auto direction = dirs[companionRng() % dirs.size()];
    double length = companionRnd(minimumWalk, std::max(minimumWalk, std::min(reach, direction.second)));
    if (!planWalk(position.x + direction.first * length, area, host->uptime())) stateTimeLeft = 3;
}

void Companion::rest(double now) {
    visit.reset();
    facingLeft = false;
    enterState(PetState::Idle, "idle", now);
    stateTimeLeft = companionRnd(2.5, 5);
}

void Companion::advanceGait(const std::string& clip, const Rect& area) {
    LoadedClip& specClip = shown ? *shown : pack.clip(clip);
    double f = std::min(clipTime, double(specClip.spec.frames) / specClip.spec.fps) * 30.0;
    double d = gaitTravel(clip, f) - gaitTravel(clip, gaitClipTime);
    gaitClipTime = f;
    if (d <= 0) return;
    double ptPerUnit = strideSpeed() / (0.19 * 30.0);
    double dx = d * ptPerUnit * (facingLeft ? -1 : 1);
    if (walkGoal) {
        double remaining = *walkGoal - position.x;
        dx = dx < 0 ? std::max(dx, std::min(0.0, remaining)) : std::min(dx, std::max(0.0, remaining));
    }
    position.x = clampd(position.x + dx, area.minX(), area.maxX() - panelW());
    host->place(position);
}


