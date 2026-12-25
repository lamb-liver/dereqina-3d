#pragma once
#include "physics.hpp"
#include <algorithm>
#include <string>

// Canonical companion rules for Linux/Windows. macOS mirrors the same numbers
// in macos/src/Rules.swift. Platforms only pass coordinates and, later, draw bubbles.
namespace Rules {

inline constexpr int kMorningStart = 6;
inline constexpr int kMorningEnd = 10;
inline constexpr int kSleepyStart = 23;
inline constexpr int kSleepyEnd = 6;
inline constexpr int kEveningStart = 18;
inline constexpr double kLineCooldown = 6.0;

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
    case PetTouch::Shoulder: return "shoulder";
    case PetTouch::Coat: return "coat";
    case PetTouch::LeftShoe: return "leftShoe";
    case PetTouch::RightShoe: return "rightShoe";
    }
    return "coat";
}

// 0.9 dialogue will call this. 0.8.4 only locks the rule: wait, and do not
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

}  // namespace Rules
