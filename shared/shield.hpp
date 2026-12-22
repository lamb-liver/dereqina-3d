#pragma once
#include "geom.hpp"
#include <map>
#include <optional>
#include <set>
#include <string>
#include <vector>

namespace GameShield {

inline bool exposed(const Rect& rect, const std::vector<Rect>& covers) {
    std::vector<Rect> parts = {rect};
    for (auto& cover : covers) {
        std::vector<Rect> next;
        for (auto& part : parts) {
            Rect cut = part.intersection(cover);
            if (cut.empty()) { next.push_back(part); continue; }
            Rect strips[4] = {
                Rect{part.minX(), part.minY(), part.w, cut.minY() - part.minY()},
                Rect{part.minX(), cut.maxY(), part.w, part.maxY() - cut.maxY()},
                Rect{part.minX(), cut.minY(), cut.minX() - part.minX(), cut.h},
                Rect{cut.maxX(), cut.minY(), part.maxX() - cut.maxX(), cut.h}};
            for (auto& s : strips) if (!s.empty()) next.push_back(s);
        }
        parts.swap(next);
        if (parts.empty()) return false;
    }
    return !parts.empty();
}

struct Destination {
    enum Kind { Normal, Hidden, Rest } kind = Normal;
    int index = -1;
    bool operator==(const Destination& o) const { return kind == o.kind && (kind != Rest || index == o.index); }
    static Destination normal() { return {Normal, -1}; }
    static Destination hidden() { return {Hidden, -1}; }
    static Destination rest(int i) { return {Rest, i}; }
};

inline Destination destination(std::optional<int> front, bool activeGame, const std::vector<ActivityWindow>& windows,
                               const std::vector<Rect>& displays, const std::vector<bool>& fits,
                               std::optional<int> preferred, const std::set<int>& playing = {},
                               bool avoidFullscreen = true) {
    if (displays.empty() || fits.size() != displays.size()) return Destination::hidden();
    std::vector<Rect> covers;
    std::set<int> blocked, occupied;
    bool locatedFront = false;
    for (auto& w : windows) {
        for (size_t i = 0; i < displays.size(); i++) {
            Rect inter = w.bounds.intersection(displays[i]);
            if (inter.empty()) continue;
            bool foregroundGame = activeGame && front && w.pid == *front && w.game;
            if (foregroundGame) locatedFront = true;
            bool full = w.bounds.insetBy(-2, -2).contains(displays[i]);
            double displayArea = displays[i].w * displays[i].h;
            bool nearFull = avoidFullscreen && !w.game && w.layer == 0 && front && w.pid == *front && displayArea > 0 &&
                            (inter.w * inter.h) >= displayArea * 0.95;
            bool fullCover = full || nearFull;
            if (foregroundGame || (w.game && playing.count(w.pid)) ||
                (((avoidFullscreen && fullCover) || w.game) && exposed(inter, covers))) {
                if (w.game || (avoidFullscreen && front && w.pid == *front)) blocked.insert(int(i));
                if (fullCover) occupied.insert(int(i));
            }
        }
        if (w.opaque) covers.push_back(w.bounds);
    }
    if (activeGame && !locatedFront) return Destination::hidden();
    if (blocked.empty()) return Destination::normal();
    std::vector<int> safe;
    for (size_t i = 0; i < displays.size(); i++)
        if (fits[i] && !blocked.count(int(i)) && !occupied.count(int(i))) safe.push_back(int(i));
    if (preferred && std::find(safe.begin(), safe.end(), *preferred) != safe.end()) return Destination::rest(*preferred);
    return safe.empty() ? Destination::hidden() : Destination::rest(safe.front());
}

}  // namespace GameShield

class PlaySession {
    std::map<unsigned long long, int> owners;
    std::optional<int> startingPID;
    double launchDeadline = 0;
public:
    bool includeWindow(const ActivityWindow& w, std::optional<int> front, bool frontIsSystem,
                       const std::vector<Rect>& displays) const {
        if (w.layer == 0 || w.game) return true;
        auto it = owners.find(w.id);
        bool tracked = it != owners.end() && it->second == w.pid;
        bool frontOwner = !frontIsSystem && front && w.pid == *front;
        if (!tracked && !frontOwner) return false;
        for (auto& d : displays)
            if (w.bounds.insetBy(-2, -2).contains(d)) return true;
        return false;
    }
    GameShield::Destination destination(std::optional<int> front, bool activeGame, const std::vector<ActivityWindow>& windows,
                                        const std::vector<Rect>& displays, const std::vector<bool>& fits,
                                        std::optional<int> preferred, double now, bool avoidFullscreen = true) {
        std::optional<int> activePID = activeGame ? front : std::nullopt;
        if (startingPID != activePID) { startingPID = activePID; launchDeadline = now + 2; }
        std::vector<ActivityWindow> visible;
        for (auto& w : windows) if (w.onScreen) visible.push_back(w);
        std::map<unsigned long long, int> next;
        std::set<int> playing;
        for (auto& w : visible) {
            bool full = false;
            for (auto& d : displays) if (w.bounds.insetBy(-2, -2).contains(d)) full = true;
            if (w.layer > 0 && full) next[w.id] = w.pid;
            auto o = owners.find(w.id);
            if (w.game && ((front && w.pid == *front) || (o != owners.end() && o->second == w.pid) || full)) {
                playing.insert(w.pid);
                next[w.id] = w.pid;
            }
        }
        owners = next;
        bool effectiveActive = activeGame && (now < launchDeadline || [&] {
            for (auto& w : visible) if (front && w.pid == *front && w.game) return true;
            return false;
        }());
        return GameShield::destination(front, effectiveActive, visible, displays, fits, preferred, playing, avoidFullscreen);
    }
};
