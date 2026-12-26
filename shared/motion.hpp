#pragma once
#include "geom.hpp"
#include <algorithm>
#include <cmath>
#include <optional>
#include "rules.hpp"
#include <string>
#include <vector>

// Shared natural-motion helpers for Dereqina 3D. Header-only so Linux/Windows
// host tests can exercise easing, hysteresis, springs, petting and the
// behaviour scheduler without a windowing toolkit.

inline double smooth01(double u) {
    u = clampd(u, 0, 1);
    return u * u * (3 - 2 * u);
}

inline double walkEaseSeconds() { return 0.26; }

inline double walkEaseFactor(double elapsed, double remaining, double easeSec = 0.26) {
    easeSec = std::max(0.22, std::min(0.30, easeSec));
    double inn = elapsed <= 0 ? 0 : smooth01(elapsed / easeSec);
    double out = remaining <= 0 ? 0 : smooth01(remaining / easeSec);
    return std::max(0.0, std::min(inn, out));
}

inline double stridePlaybackRate(double horizontalSpeed, double cruiseSpeed) {
    double cruise = std::max(8.0, cruiseSpeed);
    return clampd(std::abs(horizontalSpeed) / cruise, 0.12, 1.14);
}

inline double edgeApproachFactor(double remainingToEdge, double panelW) {
    double span = std::max(36.0, panelW * 0.72);
    if (remainingToEdge >= span) return 1;
    if (remainingToEdge <= 4) return 0.18;
    return 0.18 + 0.82 * smooth01((remainingToEdge - 4) / (span - 4));
}

inline double crossfadeSeconds(bool instantImpact) {
    return instantImpact ? 0.0 : 0.18;
}

inline double crossfadeSeconds(bool instantImpact, bool gait) {
    if (instantImpact) return 0.0;
    return gait ? 0.12 : 0.18;
}

inline double crossfadeSeconds(bool instantImpact, bool gait, bool largePose) {
    if (instantImpact) return 0.0;
    if (largePose) return 0.06;
    return gait ? 0.12 : 0.18;
}

struct TurnGate {
    bool facingLeft = false;
    bool pending = false;
    bool pendingLeft = false;
    double settle = 0;
    double settleNeed = 0.22;
    bool request(bool wantLeft, double dt) {
        if (wantLeft == facingLeft) {
            pending = false;
            settle = 0;
            return true;
        }
        if (!pending || pendingLeft != wantLeft) {
            pending = true;
            pendingLeft = wantLeft;
            settle = 0;
        }
        settle += std::max(0.0, dt);
        if (settle >= settleNeed) {
            facingLeft = wantLeft;
            pending = false;
            settle = 0;
            return true;
        }
        return false;
    }
    void snap(bool left) {
        facingLeft = left;
        pending = false;
        settle = 0;
    }
};

struct GazeHysteresis {
    int side = 0; // -1 left, 0 center, 1 right
    double deadzone = 0.11;
    double release = 0.045;
    int observe(double dxNorm) {
        if (side == 0) {
            if (dxNorm <= -deadzone) side = -1;
            else if (dxNorm >= deadzone) side = 1;
        } else if (side < 0) {
            if (dxNorm >= release) side = dxNorm >= deadzone ? 1 : 0;
        } else {
            if (dxNorm <= -release) side = dxNorm <= -deadzone ? -1 : 0;
        }
        return side;
    }
};

struct Spring1D {
    double x = 0, v = 0;
    void reset(double value = 0) { x = value; v = 0; }
    void advance(double target, double freq, double damp, double dt) {
        dt = clampd(dt, 0, 0.05);
        int n = std::max(1, int(std::ceil(dt * 120)));
        double step = dt / n;
        for (int i = 0; i < n; i++) {
            v += (freq * freq * (target - x) - damp * freq * v) * step;
            x += v * step;
        }
    }
};

struct LandingSquash {
    Spring1D spring;
    double scaleY = 1, scaleX = 1;
    void impact(double fallSpeed, double scale) {
        double size = clampd(scale, 0.75, 1.5);
        double u = clampd(std::abs(fallSpeed) / (780 * size), 0, 1);
        spring.x = -0.055 - 0.085 * u;
        spring.v = -0.35 - 0.55 * u;
        apply();
    }
    void advance(double dt) {
        spring.advance(0, 16.5, 1.18, dt);
        apply();
    }
    void apply() {
        scaleY = clampd(1 + spring.x, 0.84, 1.06);
        scaleX = clampd(1 - spring.x * 0.62, 0.94, 1.12);
    }
};

struct DragSway {
    Spring1D spring;
    double angle = 0;
    double cap = 11.0;
    std::optional<Pt> grip;
    double previousVX = 0;
    // Mirror Motion.swift. Keep the rotation center until release has settled.
    void suspended(double vx, double dt, bool held, double freedom) {
        if (dt <= 0) return;
        double speed = held ? clampd(vx, -1100, 1100) : 0;
        double free = clampd(freedom, 0, 1);
        if (held) spring.v -= 0.115 * (speed - previousVX) * free;
        previousVX = speed;
        double target = -0.002 * speed * free;
        double t = std::min(dt, 0.5), omega = 13, decay = std::exp(-omega * t);
        double offset = angle - target, b = spring.v + omega * offset;
        angle = target + (offset + b * t) * decay;
        spring.v = (spring.v - omega * b * t) * decay;
        if (std::abs(angle) > 7) { angle = angle < 0 ? -7 : 7; spring.v = 0; }
        if (!held && std::abs(angle) < 0.05 && std::abs(spring.v) < 0.5) *this = DragSway{};
    }
    void advance(double vx, double dt, bool held, double freedom) {
        if (grip) { suspended(vx, dt, held, freedom); return; }
        double target = 0;
        if (held) target = clampd(-vx * 0.014, -cap, cap) * clampd(freedom, 0, 1);
        spring.advance(target, held ? 11.0 : 9.0, held ? 1.35 : 1.55, dt);
        angle = clampd(spring.x, -cap, cap);
        spring.x = angle;
    }
};

struct ShadowPose {
    double alpha = 0.82, width = 1, height = 1;
};

inline ShadowPose contactShadowPose(double clearance, double panelH, double motion, double squashY, bool seated) {
    ShadowPose s;
    double range = std::max(40.0, panelH * 0.65);
    double lift = clampd(clearance / range, 0, 1);
    s.alpha = 0.82 * (1 - lift) * (seated ? 0.92 : 1);
    s.width = 1 + lift * 0.38 + clampd(motion / 220.0, 0, 0.22) + (1 - squashY) * 0.55;
    s.height = 1 - lift * 0.28 + (1 - squashY) * 0.35;
    s.alpha *= 1 - lift * 0.15;
    return s;
}

struct SpriteXform {
    double scaleX = 1, scaleY = 1;
    double tiltDeg = 0;
    double pivotX = 0.5, pivotY = 0.032;
    std::optional<Pt> grip;
    double aspect = 1;
    bool identity() const {
        return std::abs(scaleX - 1) < 0.002 && std::abs(scaleY - 1) < 0.002 && std::abs(tiltDeg) < 0.05;
    }
};

inline void inverseSprite(double nx, double ny, const SpriteXform& xf, double& ox, double& oy) {
    double px = xf.pivotX, py = xf.pivotY;
    double x = nx - px, y = ny - py;
    if (std::abs(xf.tiltDeg) > 0.05) {
        double a = -xf.tiltDeg * 3.141592653589793 / 180.0;
        double c = std::cos(a), s = std::sin(a);
        double dx = xf.grip ? xf.grip->x - px : 0, dy = xf.grip ? xf.grip->y - py : 0;
        double u = (x - dx) * xf.aspect, v = y - dy;
        x = dx + (u * c - v * s) / xf.aspect;
        y = dy + u * s + v * c;
    }
    x /= std::max(0.2, xf.scaleX);
    y /= std::max(0.2, xf.scaleY);
    ox = x + px;
    oy = y + py;
}

enum class Mood { Curious, Relaxed, Playful, Sleepy };

struct BehaviorScheduler {
    Mood mood = Mood::Relaxed;
    std::string last, prev, older;
    double coolLook = 0, coolTuck = 0, coolStretch = 0, coolBoot = 0, coolNuzzle = 0, coolGreet = 0, coolDrowsy = 0;
    double coolTilt = 0, coolTwirl = 0;
    double sinceInteract = 1e9;
    void tick(double dt) {
        auto cool = [&](double& v) { v = std::max(0.0, v - dt); };
        cool(coolLook); cool(coolTuck); cool(coolStretch); cool(coolBoot);
        cool(coolNuzzle); cool(coolGreet); cool(coolDrowsy);
        cool(coolTilt); cool(coolTwirl);
        sinceInteract += dt;
    }
    void noteInteraction() { sinceInteract = 0; }
    void updateMood(int hour, int contacts, double idleAway) {
        if (Rules::sleepyHour(hour) || idleAway >= 90) mood = Mood::Sleepy;
        else if (sinceInteract < 70 && contacts >= 3) mood = Mood::Playful;
        else if (sinceInteract < 40 || Rules::morningHour(hour)) mood = Mood::Curious;
        else mood = Mood::Relaxed;
    }
    double weight(const std::string& clip, int contacts, bool stretch, bool poses, bool tilt = false, bool twirl = false) const {
        if (clip == last || clip == prev || clip == older) return 0;
        if (clip == "stretch" && (!stretch || coolStretch > 0)) return 0;
        if ((clip == "boot" || clip == "leftboot") && (!poses || coolBoot > 0)) return 0;
        if ((clip == "nuzzle" || clip == "greeting") && (!poses || contacts < 3)) return 0;
        if (clip == "nuzzle" && coolNuzzle > 0) return 0;
        if (clip == "greeting" && coolGreet > 0) return 0;
        if (clip == "look" && coolLook > 0) return 0;
        if (clip == "tuck" && coolTuck > 0) return 0;
        if (clip == "drowsy" && coolDrowsy > 0) return 0;
        if (clip == "tilt" && (!tilt || coolTilt > 0)) return 0;
        if (clip == "twirl" && (!twirl || coolTwirl > 0)) return 0;
        double w = 1;
        switch (mood) {
        case Mood::Curious:
            w = clip == "tilt" ? 0.18 : clip == "twirl" ? 0.12
              : clip == "look" ? 3.2 : clip == "tuck" ? 1.6 : clip == "stretch" ? 1.3 : 0.8;
            break;
        case Mood::Relaxed:
            w = clip == "tilt" ? 0.18 : clip == "twirl" ? 0.12
              : clip == "tuck" ? 2.4 : clip == "look" ? 1.8 : clip == "stretch" ? 1.4 : 1.0;
            break;
        case Mood::Playful:
            w = clip == "tilt" ? 0.12 : clip == "twirl" ? 0.14
              : (clip == "nuzzle" || clip == "greeting" || clip == "boot" || clip == "leftboot") ? 2.6
              : clip == "stretch" ? 2.0 : 1.0;
            break;
        case Mood::Sleepy:
            w = clip == "tilt" ? 0.10 : clip == "twirl" ? 0.08
              : clip == "drowsy" ? 3.4 : clip == "tuck" ? 1.8 : clip == "look" ? 1.1 : 0.45;
            break;
        }
        return w;
    }
    std::string pick(double rnd01, int hour, int contacts, bool stretch, bool poses, double idleAway,
                     bool tilt = false, bool twirl = false) {
        updateMood(hour, contacts, idleAway);
        std::vector<std::string> pool = {"look", "tuck", "stretch", "boot", "leftboot", "nuzzle", "greeting", "drowsy"};
        if (tilt) pool.push_back("tilt");
        if (twirl) pool.push_back("twirl");
        std::vector<double> weights(pool.size());
        double sum = 0;
        for (size_t i = 0; i < pool.size(); i++) {
            weights[i] = weight(pool[i], contacts, stretch, poses, tilt, twirl);
            sum += weights[i];
        }
        if (sum <= 0) {
            std::string fallback = last == "tuck" ? "look" : "tuck";
            if (fallback == last || fallback == prev || fallback == older)
                fallback = last == "look" ? "stretch" : "look";
            remember(fallback);
            return fallback;
        }
        double t = clampd(rnd01, 0, 0.999999) * sum;
        std::string chosen = "look";
        for (size_t i = 0; i < pool.size(); i++) {
            t -= weights[i];
            if (t <= 0) { chosen = pool[i]; break; }
        }
        remember(chosen);
        return chosen;
    }
    void remember(const std::string& clip) {
        older = prev;
        prev = last;
        last = clip;
        if (clip == "look") coolLook = 16;
        else if (clip == "tuck") coolTuck = 18;
        else if (clip == "stretch") coolStretch = 42;
        else if (clip == "boot" || clip == "leftboot") coolBoot = 28;
        else if (clip == "nuzzle") coolNuzzle = 36;
        else if (clip == "greeting") coolGreet = 32;
        else if (clip == "drowsy") coolDrowsy = 48;
        else if (clip == "tilt") coolTilt = 32;
        else if (clip == "twirl") coolTwirl = 36;
    }
};

struct PettingDetector {
    bool active = false;
    double travel = 0, began = 0, lastX = 0, lastY = 0, lastReaction = -1e300;
    int turns = 0;
    double lastSign = 0;
    void interrupt() { active = false; travel = 0; turns = 0; lastSign = 0; }
    // nx, ny in 0-1 panel space, y-up. Upper body / head only. Buttons must be up.
    std::optional<std::string> sample(double nx, double ny, double now, bool overBody, bool buttonsDown) {
        if (buttonsDown || !overBody || ny < 0.52 || ny > 0.995 || nx < 0.08 || nx > 0.92) {
            interrupt();
            return std::nullopt;
        }
        if (now - lastReaction < 2.4) return std::nullopt;
        if (!active) {
            active = true;
            began = now;
            lastX = nx;
            lastY = ny;
            travel = 0;
            turns = 0;
            lastSign = 0;
            return std::nullopt;
        }
        double dx = nx - lastX, dy = ny - lastY;
        double step = std::hypot(dx, dy);
        if (step < 0.004) return std::nullopt;
        travel += step;
        double sign = dx == 0 ? lastSign : (dx > 0 ? 1 : -1);
        if (lastSign != 0 && sign != 0 && sign != lastSign) turns += 1;
        if (sign != 0) lastSign = sign;
        lastX = nx;
        lastY = ny;
        if (now - began > 2.8) { interrupt(); return std::nullopt; }
        if (travel < 0.16 || (turns < 1 && travel < 0.28)) return std::nullopt;
        interrupt();
        lastReaction = now;
        return ny >= 0.76 ? std::string("nuzzle") : std::string("greeting");
    }
};

struct InactivityWatch {
    double lastActive = 0;
    bool primed = false;
    bool welcomed = true;
    void note(double now) {
        lastActive = now;
        primed = true;
        welcomed = true;
    }
    bool observe(double now, bool userMoved, double idleNeed = 900) {
        if (!primed) {
            lastActive = now;
            primed = true;
            welcomed = true;
            return false;
        }
        if (!userMoved) {
            if (now - lastActive >= idleNeed) welcomed = false;
            return false;
        }
        bool welcome = !welcomed && now - lastActive >= idleNeed;
        lastActive = now;
        welcomed = true;
        return welcome;
    }
};

struct GlanceWatch {
    double watching = 0, cooldown = 0, hold = 2.1;
    bool armed = false;
    void tick(double dt) { cooldown = std::max(0.0, cooldown - dt); }
    bool allowFollow(bool nearby, bool cursorMoved, double dt) {
        tick(dt);
        if (!nearby) {
            watching = 0;
            armed = false;
            return false;
        }
        if (cooldown > 0) return false;
        if (cursorMoved) armed = true;
        if (!armed && watching <= 0) return false;
        watching += dt;
        if (watching >= hold) {
            watching = 0;
            armed = false;
            cooldown = 5.5;
            return false;
        }
        return true;
    }
};

inline double midWalkPauseChance(Mood mood, int cyclesDone, int cyclesLeft) {
    if (cyclesDone < 1 || cyclesLeft < 1) return 0;
    if (mood == Mood::Playful) return 0.22;
    if (mood == Mood::Curious) return 0.18;
    if (mood == Mood::Sleepy) return 0.28;
    return 0.14;
}
