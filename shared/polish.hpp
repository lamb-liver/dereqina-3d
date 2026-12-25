#pragma once
#include "energy.hpp"
#include "geom.hpp"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <ctime>
#include <optional>
#include <string>

// Batch 3 helpers: motion director, rule layers, reminders, energy trust,
// and external-pack fallback. Header-only so host tests can cover them.

namespace Polish {

inline constexpr double kDragThreshold = 3.0;
inline constexpr double kLowDropHeight = 4.0;
inline constexpr double kFlightBlendLo = 96.0;
inline constexpr double kFlightBlendHi = 124.0;
inline constexpr double kMaxFrameDt = 0.12;
inline constexpr double kStaleEnergySeconds = 15 * 60;
inline constexpr double kStaleReminderSeconds = 30 * 60;
inline constexpr int kEnergyMax = 240;
inline constexpr int kEnergyMinutesPerPoint = 6;

inline double clampFrameDt(double elapsed) {
    if (!(elapsed > 0) || !std::isfinite(elapsed)) return 0;
    return std::min(elapsed, kMaxFrameDt);
}

inline bool walkClip(const std::string& clip) {
    return clip == "start" || clip == "walk" || clip == "stop" ||
           clip == "rightstart" || clip == "rightwalk" || clip == "rightstop";
}

inline bool opposingWalkFacing(bool prevFlip, bool nextFlip, const std::string& prevClip, const std::string& nextClip) {
    if (!walkClip(prevClip) || !walkClip(nextClip)) return false;
    // Dedicated right-facing clips and horizontal mirroring both change direction.
    const bool prevRight = (prevClip.compare(0, 5, "right") == 0) != prevFlip;
    const bool nextRight = (nextClip.compare(0, 5, "right") == 0) != nextFlip;
    return prevRight != nextRight;
}

inline bool allowCrossfade(bool prevFlip, bool nextFlip, const std::string& prevClip, const std::string& nextClip,
                           bool instantImpact, bool reduceMotion) {
    (void)reduceMotion;
    if (instantImpact) return false;
    if (opposingWalkFacing(prevFlip, nextFlip, prevClip, nextClip)) return false;
    return true;
}

inline bool seatedClip(const std::string& clip) {
    return clip == "sit" || clip == "perch" || clip == "rise" || clip == "swing" ||
           clip == "seatpat" || clip == "seattilt" || clip == "settle" || clip == "flight";
}

inline bool largePoseChange(const std::string& prevClip, const std::string& nextClip) {
    if (prevClip == nextClip) return false;
    if (walkClip(prevClip) || walkClip(nextClip)) return true;
    if (seatedClip(prevClip) != seatedClip(nextClip)) return true;
    if (prevClip == "stretch" || nextClip == "stretch" || prevClip == "rise" || nextClip == "rise") return true;
    // tuck is rendered 15 degrees off idle. A long blend shows two heads.
    if (prevClip == "tuck" || nextClip == "tuck") return true;
    return false;
}

inline bool dissimilarPose(double maskDiff) {
    return maskDiff > 0.008;
}

struct LandingCurve {
    double impact = 0;
    double crouch = 0;
    double squash = 0;
    double flightBlend = 0;
    bool skipDrop = false;
};

inline LandingCurve landingCurve(double height, double impactSpeed, double scale) {
    LandingCurve out;
    double size = clampd(scale, 0.75, 1.5);
    double h = std::max(0.0, height);
    if (h <= kLowDropHeight) {
        out.skipDrop = true;
        return out;
    }
    double heightU = clampd((h / size - kLowDropHeight) / 56.0, 0, 1);
    double speedU = clampd(std::abs(impactSpeed) / (780.0 * size), 0, 1);
    double u = 0.62 * heightU + 0.38 * speedU;
    out.impact = u * u * (3 - 2 * u);
    out.crouch = 0.04 + 0.16 * out.impact;
    out.squash = 0.018 + 0.122 * out.impact;
    double span = std::max(1.0, (kFlightBlendHi - kFlightBlendLo) * size);
    out.flightBlend = clampd((h - kFlightBlendLo * size) / span, 0, 1);
    out.flightBlend = out.flightBlend * out.flightBlend * (3 - 2 * out.flightBlend);
    return out;
}

inline bool reduceMotionActive(bool userPreference, bool systemPreference) {
    return userPreference || systemPreference;
}

enum class ActionPriority {
    Protection = 0,
    Drag = 1,
    Landing = 2,
    User = 3,
    Autonomous = 4
};

struct ActionQueue {
    std::optional<std::string> pending;
    ActionPriority pendingPriority = ActionPriority::Autonomous;

    void clear() {
        pending.reset();
        pendingPriority = ActionPriority::Autonomous;
    }

    bool offer(const std::string& clip, ActionPriority priority, ActionPriority busy) {
        if (clip.empty()) return false;
        if (int(priority) > int(busy)) return false;
        pending = clip;
        pendingPriority = priority;
        return true;
    }

    std::optional<std::string> take() {
        auto out = pending;
        clear();
        return out;
    }
};

inline bool quietAllowsUserClick(bool quiet, bool interactive, bool passThrough) {
    (void)quiet;
    return interactive && !passThrough;
}

inline bool quietAllowsAutonomy(bool quiet, bool interactive, bool passThrough, bool reduceMotion, bool lowPower) {
    return interactive && !passThrough && !quiet && !reduceMotion && !lowPower;
}

inline bool flyByTooFast(double cursorSpeed) {
    return cursorSpeed > 420.0;
}

inline bool pettingAllowed(bool enabled, bool buttonsDown, bool draggingExternal, double cursorSpeed, double dwell) {
    return enabled && !buttonsDown && !draggingExternal && !flyByTooFast(cursorSpeed) && dwell >= 0.18;
}

inline bool approachAllowed(bool enabled, bool buttonsDown, bool draggingExternal, double cursorSpeed) {
    return enabled && !buttonsDown && !draggingExternal && !flyByTooFast(cursorSpeed);
}

inline double approachStopX(double cursorX, double panelMidX, double panelW, double areaMin, double areaMax) {
    double gap = std::max(panelW * 0.94, 28.0);
    double target = cursorX < panelMidX ? cursorX + gap : cursorX - gap;
    return clampd(target - panelW * 0.5, areaMin, std::max(areaMin, areaMax - panelW));
}

inline bool dragExceeded(double dx, double dy) {
    return std::hypot(dx, dy) > kDragThreshold;
}

struct GrabAnchor {
    double x = 0, y = 0;
    double panelW = 144, panelH = 156;
};

inline GrabAnchor rescaleGrab(GrabAnchor grab, double newW, double newH) {
    if (grab.panelW <= 1 || grab.panelH <= 1) return grab;
    grab.x *= newW / grab.panelW;
    grab.y *= newH / grab.panelH;
    grab.panelW = newW;
    grab.panelH = newH;
    return grab;
}

struct VisibilitySources {
    bool asleep = false;
    bool manualHide = false;
    bool appHide = false;
    bool avoidance = false;
};

struct PassLayer {
    bool manual = false;
    bool timed = false;
    bool rule = false;
};

struct AutonomySources {
    bool preference = true;
    bool quiet = false;
    bool batterySaver = false;
    bool reduceMotion = false;
};

struct RuleOutputs {
    bool visible = true;
    bool clickThrough = false;
    bool autonomous = true;
};

inline RuleOutputs resolveRules(const VisibilitySources& vis, const PassLayer& pass, const AutonomySources& life) {
    RuleOutputs out;
    out.visible = !(vis.asleep || vis.manualHide || vis.appHide || vis.avoidance);
    out.clickThrough = pass.manual || pass.timed || pass.rule;
    out.autonomous = life.preference && !life.quiet && !life.batterySaver && !life.reduceMotion && out.visible;
    return out;
}

inline VisibilitySources clearManualHide(VisibilitySources s) { s.manualHide = false; return s; }
inline VisibilitySources clearAppHide(VisibilitySources s) { s.appHide = false; return s; }
inline PassLayer clearManualPass(PassLayer s) { s.manual = false; return s; }
inline PassLayer clearTimedPass(PassLayer s) { s.timed = false; return s; }
inline AutonomySources clearQuiet(AutonomySources s) { s.quiet = false; return s; }

inline std::string reminderTitle(const std::string& kind) {
    if (kind == "rest") return "休息一下";
    if (kind == "water") return "喝口水";
    if (kind == "zzzBattery") return "絕區零電量回滿";
    return kind;
}

inline std::string reminderReplacePrompt(const std::string& kind, const std::string& clock) {
    return "目前已有「" + reminderTitle(kind) + "」提醒，目標時間 " + clock + "。要改成新的提醒，還是取消？";
}

enum class ReminderDecision { Schedule, ConfirmReplace, Reject };

inline ReminderDecision reminderDecision(bool alreadyActive, bool userConfirmedReplace) {
    if (!alreadyActive) return ReminderDecision::Schedule;
    return userConfirmedReplace ? ReminderDecision::Schedule : ReminderDecision::ConfirmReplace;
}

enum class MissedReminder { DeliverOnce, SkipStale, Hold, RefreshEnergyFirst };

inline MissedReminder missedReminderPolicy(const std::string& kind, double overdueSeconds, bool blocked, bool alreadyDelivered) {
    if (alreadyDelivered) return MissedReminder::SkipStale;
    if (blocked) return MissedReminder::Hold;
    if (kind == "zzzBattery") return MissedReminder::RefreshEnergyFirst;
    if ((kind == "rest" || kind == "water") && overdueSeconds > kStaleReminderSeconds) return MissedReminder::SkipStale;
    return MissedReminder::DeliverOnce;
}

struct ManualEnergyCheck {
    bool ok = false;
    bool cancelled = false;
    int current = 0;
    double minutesToFull = 0;
    std::string error;
    std::string assumption = "上限 240、每 6 分鐘 +1";
    std::string estimate;
};

inline ManualEnergyCheck validateManualEnergy(const std::string& raw, bool cancelled) {
    ManualEnergyCheck out;
    if (cancelled) {
        out.cancelled = true;
        out.error = "已取消，原本的電量提醒保持不變。";
        return out;
    }
    std::string text = raw;
    while (!text.empty() && (text.front() == ' ' || text.front() == '\t')) text.erase(text.begin());
    while (!text.empty() && (text.back() == ' ' || text.back() == '\t' || text.back() == '\n')) text.pop_back();
    if (text.empty()) {
        out.error = "請輸入目前電量。";
        return out;
    }
    try {
        size_t idx = 0;
        int value = std::stoi(text, &idx);
        if (idx != text.size()) {
            out.error = "請輸入整數電量。";
            return out;
        }
        if (value < 0) {
            out.error = "電量不能是負數。";
            return out;
        }
        if (value > kEnergyMax) {
            out.error = "電量不能超過 240。";
            return out;
        }
        if (value >= kEnergyMax) {
            out.error = "電量已滿，不必再設回滿提醒。";
            return out;
        }
        out.ok = true;
        out.current = value;
        out.minutesToFull = double((kEnergyMax - value) * kEnergyMinutesPerPoint);
        out.estimate = "約 " + std::to_string(int(out.minutesToFull)) + " 分後滿";
        return out;
    } catch (...) {
        out.error = "請輸入整數電量。";
        return out;
    }
}

enum class EnergyFreshness { FirstLoad, Synced, Estimating, Stale, Offline, AuthExpired };

inline const char* freshnessLabel(EnergyFreshness kind) {
    switch (kind) {
    case EnergyFreshness::FirstLoad: return "首次載入";
    case EnergyFreshness::Synced: return "已同步";
    case EnergyFreshness::Estimating: return "推算中";
    case EnergyFreshness::Stale: return "資料過期";
    case EnergyFreshness::Offline: return "離線";
    case EnergyFreshness::AuthExpired: return "登入失效";
    }
    return "推算中";
}

inline std::string syncedClock(double fetchedAt) {
    if (fetchedAt <= 0) return "";
    std::time_t t = std::time_t(fetchedAt);
    std::tm tm{};
#ifdef _WIN32
    localtime_s(&tm, &t);
#else
    localtime_r(&t, &tm);
#endif
    char buf[8];
    std::snprintf(buf, sizeof buf, "%02d:%02d", tm.tm_hour, tm.tm_min);
    return buf;
}

inline EnergyFreshness classifyFreshness(bool linked, bool fetching, bool hasSnapshot, bool authExpired,
                                         bool offline, double fetchedAt, double now) {
    if (!linked) return EnergyFreshness::FirstLoad;
    if (authExpired) return EnergyFreshness::AuthExpired;
    if (!hasSnapshot) return fetching ? EnergyFreshness::FirstLoad : (offline ? EnergyFreshness::Offline : EnergyFreshness::FirstLoad);
    double age = std::max(0.0, now - fetchedAt);
    if (offline) return EnergyFreshness::Offline;
    if (age > kStaleEnergySeconds) return EnergyFreshness::Stale;
    if (age > 90) return EnergyFreshness::Estimating;
    return EnergyFreshness::Synced;
}

inline std::string freshnessText(EnergyFreshness kind, double fetchedAt) {
    if (kind == EnergyFreshness::Synced) {
        auto clock = syncedClock(fetchedAt);
        return clock.empty() ? std::string("已同步") : ("已同步 (" + clock + ")");
    }
    return freshnessLabel(kind);
}

inline bool snapshotConfirmedFull(const EnergySnapshot& snap) {
    return snap.current >= snap.max;
}

inline bool mayAnnounceFull(const EnergySnapshot& snap, double now, EnergyFreshness freshness, bool alreadyAnnounced) {
    if (alreadyAnnounced) return false;
    auto live = snap.live(now);
    if (live.current < live.max) return false;
    if (snapshotConfirmedFull(snap)) return freshness == EnergyFreshness::Synced || freshness == EnergyFreshness::Estimating;
    if (freshness == EnergyFreshness::Stale || freshness == EnergyFreshness::Offline ||
        freshness == EnergyFreshness::AuthExpired || freshness == EnergyFreshness::FirstLoad)
        return false;
    return freshness == EnergyFreshness::Synced;
}

inline bool packPathSafe(const std::string& path) {
    if (path.empty()) return false;
    if (path.find('\0') != std::string::npos) return false;
    std::string cur;
    for (size_t i = 0; i <= path.size(); i++) {
        char c = i < path.size() ? path[i] : '/';
        if (c == '/' || c == '\\') {
            if (cur == "..") return false;
            cur.clear();
        } else cur.push_back(c);
    }
    return true;
}

inline std::string packFallbackMessage(const std::string& detail) {
    std::string out = "無法載入外部影格包";
    if (!detail.empty()) out += "：" + detail;
    out += "。已保留目前角色，可回到內建素材。";
    return out;
}

}  // namespace Polish
