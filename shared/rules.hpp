#pragma once
#include "physics.hpp"
#include <algorithm>
#include <string>
#include <sstream>
#include <vector>
#include <limits>

// Canonical companion rules for Linux/Windows. macOS mirrors the same numbers
// in macos/src/Rules.swift. Platforms only pass coordinates and, later, draw bubbles.
namespace Rules {

inline constexpr int kMorningStart = 6;
inline constexpr int kMorningEnd = 10;
inline constexpr int kSleepyStart = 23;
inline constexpr int kSleepyEnd = 6;
inline constexpr int kEveningStart = 18;
inline constexpr double kLineCooldown = 6.0;
inline constexpr double kRepeatTapWindow = 3.0;
inline constexpr int kRepeatTapCount = 3;

enum class DayPart { Night, Morning, Day, Evening };

inline bool morningHour(int hour) {
    return hour >= kMorningStart && hour <= kMorningEnd;
}

inline bool sleepyHour(int hour) {
    return hour >= kSleepyStart || hour < kSleepyEnd;
}

inline DayPart dayPart(int hour) {
    if (sleepyHour(hour)) return DayPart::Night;
    if (morningHour(hour)) return DayPart::Morning;
    if (hour >= kEveningStart) return DayPart::Evening;
    return DayPart::Day;
}

inline PetTouch zoneAt(double x, double y, bool seated, const HitZones& zones = {}) {
    return touchZone(x, y, seated, zones);
}

inline const char* zoneName(PetTouch zone) {
    switch (zone) {
    case PetTouch::Head: return "head";
    case PetTouch::Beret: return "beret";
    case PetTouch::Shoulder: return "shoulder";
    case PetTouch::Coat: return "coat";
    case PetTouch::LeftShoe: return "leftShoe";
    case PetTouch::RightShoe: return "rightShoe";
    }
    return "coat";
}

// Count confirmed single taps of the same zone. Double-click and drag reset
// the streak so stretch never races a complaint line.
struct TapRepeat {
    std::string zone;
    int count = 0;
    double last = -std::numeric_limits<double>::infinity();
    void reset() {
        zone.clear();
        count = 0;
        last = -std::numeric_limits<double>::infinity();
    }
    bool note(const std::string& next, double now) {
        if (count > 0 && next == zone && now - last <= kRepeatTapWindow) ++count;
        else {
            zone = next;
            count = 1;
        }
        last = now;
        return count >= kRepeatTapCount;
    }
};

// Wait between lines and do not
// repeat any of the last three lines. pet.contacts.v1 is not consulted.
struct LineMemory {
    std::string last, prev, older;
    double cooldown = 0;
    void tick(double dt) { cooldown = std::max(0.0, cooldown - dt); }
    bool recent(const std::string& line) const {
        return !line.empty() && (line == last || line == prev || line == older);
    }
    bool allows(const std::string& line) const {
        return cooldown <= 0 && !recent(line);
    }
    void remember(const std::string& line) {
        older = prev;
        prev = last;
        last = line;
        cooldown = kLineCooldown;
    }
};

struct Dialogue {
    inline static constexpr char builtIn[] =
#include "../macos/dialogue.inc"
    ;
    std::string custom;
    LineMemory memory;
    double lastShown = -std::numeric_limits<double>::infinity();

    std::string candidate(const std::string& event, int hour, double now, unsigned pick) const {
        if (now - lastShown < kLineCooldown) return {};
        static const char* periods[] = {"night", "morning", "day", "evening"};
        const char* period = periods[static_cast<int>(dayPart(hour))];
        std::istringstream input(custom.empty() ? builtIn : custom);
        std::vector<std::string> direct, shoes, general;
        for (std::string row; std::getline(input, row); ) {
            auto a = row.find('|');
            if (a == std::string::npos) continue;
            auto b = row.find('|', a + 1);
            if (b == std::string::npos) continue;
            auto part = row.substr(a + 1, b - a - 1);
            if (part != "*" && part != period) continue;
            auto group = row.substr(0, a), line = row.substr(b + 1);
            if (line.empty() || memory.recent(line)) continue;
            if (group == event) direct.push_back(line);
            else if (group == "shoe" && (event == "leftShoe" || event == "rightShoe")) shoes.push_back(line);
            else if (group == "general") general.push_back(line);
        }
        const auto& choices = !direct.empty() ? direct : !shoes.empty() ? shoes : general;
        return choices.empty() ? std::string() : choices[pick % choices.size()];
    }
    void shown(const std::string& line, double now) {
        memory.remember(line);
        lastShown = now;
    }
};

// Desktop coordinates use a bottom-left origin, including negative monitor offsets.
inline std::optional<Rect> bubble(Rect pet, Rect area, double width, double height) {
    for (double x : {pet.maxX() + 6, pet.minX() - width - 6}) {
        Rect box{x, std::min(area.maxY() - height - 2, pet.y + pet.h * 0.74), width, height};
        if (area.contains(box)) return box;
    }
    return std::nullopt;
}

}  // namespace Rules
