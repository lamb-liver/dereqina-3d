#pragma once
#include "geom.hpp"
#include <cmath>
#include <optional>
#include <string>

struct DragMotion {
    Pt point;
    double stamp = 0;
    Vec speed;
    void begin(Pt p, double now) { point = p; stamp = now; speed = {}; }
    void sample(Pt p, double now) {
        double dt = now - stamp;
        if (dt < 0.004) return;
        Pt old = point;
        double oldStamp = stamp;
        point = p; stamp = now;
        if (dt > 0.12) { speed = {}; return; }
        double weight = 1 - std::exp(-dt / 0.035);
        auto axis = [&](double d, double prev) {
            double value = clampd(d / dt, -1100, 1100);
            return prev + (value - prev) * weight;
        };
        speed.dx = axis(p.x - old.x, speed.dx);
        speed.dy = axis(p.y - old.y, speed.dy);
        (void)oldStamp;
    }
    Vec velocity(double now) const {
        double u = clampd((now - stamp - 0.025) / 0.095, 0, 1);
        double remaining = 1 - u * u * (3 - 2 * u);
        return {speed.dx * remaining, speed.dy * remaining};
    }
    Vec release(double now) const {
        Vec v = velocity(now);
        double sideways = std::max(0.0, std::abs(v.dx) - 55) * 0.32;
        return {v.dx < 0 ? -sideways : sideways, std::max(0.0, -v.dy - 25)};
    }
};

enum class DropCause { Release, Departure, LostSupport, Interrupted };

struct DropPlan {
    DropCause cause = DropCause::Interrupted;
    double height = 0, initialSpeed = 0, topSpeed = 0, gravity = 0;
    double accelerationTime = 0, cruiseTime = 0, brakeTime = 0;
    double startPose = 31, airPose = 0, contactPose = 0, deepestPose = 0, compression = 0, recovery = 0;
    double startX = 0, drift = 0;
    double flightTime() const { return accelerationTime + cruiseTime + brakeTime; }
    double contactTime() const { return std::max(flightTime(), startPose < 12 ? 0.39 : 0); }
    double duration() const { return contactTime() + compression + recovery; }
    double horizontal(double t) const {
        double u = clampd(t / std::max(0.001, std::min(contactTime(), 0.42)), 0, 1);
        return startX + drift * (1 - std::pow(1 - u, 3));
    }
    DropPlan() = default;
    DropPlan(DropCause c, double h, double scale, double downward, double start, double x, double horizontal,
             double boundLo, double boundHi) {
        cause = c;
        height = std::max(0.0, h);
        double size = clampd(scale, 0.75, 1.5);
        double strength = std::min(1.0, std::sqrt(height / (420 * size)));
        double factor = std::sqrt(size);
        double entry = 0;
        switch (c) {
        case DropCause::Release: gravity = 1710 * factor; entry = clampd(downward * 0.40, 0, 260 * factor); break;
        case DropCause::Departure: gravity = 1550 * factor; entry = 22 * factor; break;
        case DropCause::LostSupport: gravity = 1850 * factor; entry = 65 * factor; break;
        case DropCause::Interrupted: gravity = 1680 * factor; entry = 36 * factor; break;
        }
        double brake = 9800.0 * factor;
        initialSpeed = std::min(entry, std::sqrt(2 * gravity * height) * 0.55);
        double cap = std::min(910.0, (650 + 215 * std::min(1.0, height / (800 * size))) * factor);
        double peak = std::sqrt((2 * height + initialSpeed * initialSpeed / gravity) / (1 / gravity + 1 / brake));
        topSpeed = std::min(cap, peak);
        accelerationTime = (topSpeed - initialSpeed) / gravity;
        brakeTime = topSpeed / brake;
        double ramp = (initialSpeed + topSpeed) * accelerationTime / 2 + topSpeed * brakeTime / 2;
        cruiseTime = std::max(0.0, height - ramp) / std::max(1.0, topSpeed);
        startX = x;
        double impulse = std::min(1.0, height / (160 * size)) * std::min(0.42, accelerationTime + cruiseTime + brakeTime);
        double travel = clampd(horizontal * impulse / 3, -36 * size, 36 * size);
        drift = c == DropCause::Release ? clampd(x + travel, boundLo, boundHi) - x : 0;
        startPose = clampd(start, 0, 35);
        double u = clampd((height / size - 4) / 48, 0, 1);
        double impact = u * u * (3 - 2 * u);
        double reach = std::min(1.0, height / (130 * size));
        double tuck = c == DropCause::LostSupport ? 11 : (c == DropCause::Departure ? 8 : 9);
        airPose = 31 - (1 + tuck * reach) * impact;
        contactPose = 31 - (2 + 3 * reach) * impact;
        double bend = (1 + (c == DropCause::Departure ? 4 : 5) * strength) * impact;
        deepestPose = std::max(19.0, contactPose - bend);
        compression = 0.035 + 0.032 * impact + 0.046 * strength;
        recovery = 0.055 + 0.080 * impact + 0.125 * strength;
    }
    double remaining(double t) const {
        if (t <= 0) return height;
        if (t >= contactTime()) return 0;
        t = t * flightTime() / contactTime();
        if (t < accelerationTime) return std::max(0.0, height - initialSpeed * t - gravity * t * t / 2);
        double left = flightTime() - t;
        if (left > brakeTime) return topSpeed * (left - brakeTime / 2);
        return topSpeed * left * left / (2 * std::max(0.00001, brakeTime));
    }
    double pose(double t) const {
        if (t < contactTime()) {
            if (contactPose > 29 && startPose >= 12) return mix(startPose, contactPose, t / std::max(0.001, contactTime()));
            bool seated = startPose < 12;
            double tuckTime = std::min(contactTime() * (seated ? 0.80 : 0.52), seated ? 0.18 : 0.24);
            double reachTime = std::min(contactTime() * (seated ? 0.19 : 0.32), 0.19);
            double extend = contactTime() - reachTime;
            double depth = clampd((extend - tuckTime) / 0.56, 0, 1);
            double gathered = std::max(18.0, airPose - 2 * depth);
            double ready = mix(airPose, 25, depth);
            if (t < tuckTime) {
                double u = t / std::max(0.001, tuckTime);
                return seated ? startPose + (gathered - startPose) * u : mix(startPose, gathered, u);
            }
            if (t < extend) return mix(gathered, ready, (t - tuckTime) / std::max(0.001, extend - tuckTime));
            return mix(ready, contactPose, (t - extend) / std::max(0.001, reachTime));
        }
        double since = t - contactTime();
        if (since < compression) return mix(contactPose, deepestPose, since / compression);
        return mix(deepestPose, 31, (since - compression) / recovery);
    }
    int index(double t, int frames) const {
        int last = std::max(0, frames - 1);
        return std::max(0, std::min(last, int(std::lround(pose(t) * last / 35.0))));
    }
};

struct SillHop {
    Pt from, to;
    double prepare = 0, flight = 0, arc = 0;
    double duration() const { return prepare + flight; }
    SillHop() = default;
    SillHop(Pt a, Pt b, double scale, double ceiling) : from(a), to(b) {
        double rise = std::max(0.0, b.y - a.y);
        prepare = 0.14 + std::min(0.10, rise / (2200 * scale));
        flight = std::min(0.80, 0.23 + std::sqrt(rise / (1250 * scale)) + std::abs(b.x - a.x) / (950 * scale));
        arc = std::min(std::max(0.0, ceiling - b.y), std::min(32 * scale, 8 * scale + rise * 0.09));
    }
    Pt point(double t) const {
        double u = clampd((t - prepare) / flight, 0, 1);
        double e = u * u * (3 - 2 * u);
        double rise = to.y - from.y;
        double lift = std::sqrt(std::max(0.0, rise + arc)), drop = std::sqrt(arc);
        double y = from.y + lift * lift - std::pow(lift - (lift + drop) * u, 2);
        return {from.x + (to.x - from.x) * e, y};
    }
    int index(double t, int frames) const {
        double phase = clampd((t - prepare) / flight, 0, 1);
        double pose = t < prepare ? 31 - 10 * std::sin(3.141592653589793 * t / prepare)
                                  : 31 - 12 * std::sin(3.141592653589793 * phase) + 4 * phase;
        return std::min(frames - 1, std::max(0, int(std::lround(pose * (frames - 1) / 35.0))));
    }
};

struct FollowThrough {
    struct Spring {
        double x = 0, speed = 0;
        int bin = 0;
        void advance(double target, double frequency, double dt) {
            speed += (frequency * frequency * (target - x) - 1.25 * frequency * speed) * dt;
            x = clampd(x + speed * dt, -1.3, 1.3);
            if (std::abs(x) < 0.21) bin = 0;
            if (std::abs(x) > 0.39) bin = x < 0 ? -1 : 1;
        }
    };
    Spring hair, cloth, vertical;
    Vec previous;
    std::optional<double> lastTime;
    std::optional<int> sample(Vec velocity, double time, double scale) {
        double dt = time - lastTime.value_or(time);
        if (!lastTime || dt > 0.3) {
            *this = FollowThrough();
            lastTime = time;
            return std::nullopt;
        }
        if (dt >= 0.002) {
            double vx = velocity.dx / scale, vy = velocity.dy / scale;
            double ax = (vx - previous.dx) / dt, ay = (vy - previous.dy) / dt;
            int n = int(std::ceil(dt * 120));
            double step = dt / n;
            double drag = clampd(-vx / 950, -1, 1);
            double impulse = clampd(-ax / 5100, -3, 3);
            double heave = clampd(-ay / 6200 - vy / 1050, -2.2, 2.2);
            for (int i = 0; i < n; i++) {
                hair.advance(impulse + drag, 24, step);
                cloth.advance(impulse * 0.85 + drag, 14, step);
                vertical.advance(heave, 18, step);
            }
            previous = {vx, vy};
            lastTime = time;
        }
        if (vertical.bin != 0 && std::abs(vertical.x) > std::max(std::abs(hair.x), std::abs(cloth.x)) + 0.12)
            return vertical.bin > 0 ? 8 : 9;
        int cell = (cloth.bin + 1) * 3 + hair.bin + 1;
        if (cell == 4) return std::nullopt;
        return cell > 4 ? cell - 1 : cell;
    }
};

enum class PetTouch { Head, Shoulder, Coat, LeftShoe, RightShoe, Beret };

struct HitZones {
    double standHeadY = 0.765;
    double seatHeadY = 0.57;
    double standShoeY = 0.28;
    double seatShoeY = 0.30;
    double shoulderY = 0.42;
    double shoulderX = 0.089;
    // 0 keeps the old head band. Packs opt in with both beret keys.
    double standBeretY = 0;
    double seatBeretY = 0;
    bool hasBeret() const {
        return standBeretY > standHeadY && standBeretY < 0.95 &&
               seatBeretY > seatHeadY && seatBeretY < 0.95;
    }
};

inline PetTouch touchZone(double x, double y, bool seated, const HitZones& zones = {}) {
    if (zones.hasBeret() && y >= (seated ? zones.seatBeretY : zones.standBeretY)) return PetTouch::Beret;
    if (y >= (seated ? zones.seatHeadY : zones.standHeadY)) return PetTouch::Head;
    if (y < (seated ? zones.seatShoeY : zones.standShoeY)) return x < 0.5 ? PetTouch::LeftShoe : PetTouch::RightShoe;
    if (!seated && y > zones.shoulderY && std::abs(x - 0.5) > zones.shoulderX) return PetTouch::Shoulder;
    return PetTouch::Coat;
}

inline PetTouch touchFromName(const std::string& name) {
    if (name == "head") return PetTouch::Head;
    if (name == "beret") return PetTouch::Beret;
    if (name == "shoulder") return PetTouch::Shoulder;
    if (name == "leftShoe") return PetTouch::LeftShoe;
    if (name == "rightShoe") return PetTouch::RightShoe;
    return PetTouch::Coat;
}

inline bool headPatZone(PetTouch z) {
    return z == PetTouch::Head || z == PetTouch::Beret;
}

inline const char* touchReply(PetTouch z) {
    switch (z) {
    case PetTouch::Head: return "nuzzle";
    case PetTouch::Beret: return "nuzzle";
    case PetTouch::Coat: return "greeting";
    case PetTouch::Shoulder: return "tuck";
    case PetTouch::LeftShoe: return "boot";
    case PetTouch::RightShoe: return "leftboot";
    }
    return "greeting";
}

struct Curiosity {
    std::optional<Pt> last, target;
    double elapsed = 0, cooldown = 0;
    void reset(double seconds = 0) {
        target.reset();
        elapsed = 0;
        cooldown = std::max(cooldown, seconds);
    }
    std::optional<double> observe(Pt cursor, Rect frame, Rect area, double dt, bool eligible) {
        cooldown = std::max(0.0, cooldown - dt);
        auto old = last;
        last = cursor;
        double w = frame.w, dx = cursor.x - frame.midX();
        if (!eligible || cooldown > 0 || !old || !area.contains(cursor.x, cursor.y) ||
            std::abs(dx) < 1.43 * w || std::abs(dx) > 3.7 * w ||
            cursor.y < frame.minY() || cursor.y > frame.minY() + 1.8 * frame.h) {
            reset();
            return std::nullopt;
        }
        if (target && hypot2(cursor.x - target->x, cursor.y - target->y) > 10) {
            target = cursor;
            elapsed = 0;
        }
        if (!target && hypot2(cursor.x - old->x, cursor.y - old->y) >= 3) target = cursor;
        if (!target) return std::nullopt;
        elapsed += dt;
        if (elapsed < 0.78) return std::nullopt;
        double travel = std::min(1.65 * w, std::abs(dx) - w * 0.94);
        reset(32);
        return frame.minX() + (dx < 0 ? -travel : travel);
    }
};

struct SocialState {
    int contacts = 0;
    double lastCredit = -1e300;
    double away = 0;
    int stage = 0;
    std::optional<Pt> lastCursor;
    double gazeX = 0, gazeY = 0, watching = 0;
    void rest() { away = 0; stage = 0; }
    bool contact(double time) {
        rest();
        if (time - lastCredit < 4 || contacts >= 8) return false;
        contacts += 1;
        lastCredit = time;
        return true;
    }
    int lookIndex(double dx, double dy, double dt, double phase) {
        double rate = 1 - std::exp(-dt * 10);
        gazeX += (clampd(dx, -1, 1) - gazeX) * rate;
        gazeY += (clampd(dy, -1, 1) - gazeY) * rate;
        double blink = std::fmod(phase, 3.65);
        if (blink < 0) blink += 3.65;
        return (blink > 3.51 ? 45 : 0) + 9 * (2 + int(std::lround(gazeY * 2))) + 4 + int(std::lround(gazeX * 4));
    }
};

struct HeadStroke {
    std::optional<double> start;
    double extreme = 0, last = 0, sign = 0, began = 0, lastMotion = 0, lastReaction = -1e300;
    int stage = 0;
    void interrupt() { start.reset(); sign = 0; }
    bool awaitingReturn(double now) const { return sign != 0 && now - lastMotion <= 0.48 && now - began <= 1.35; }
    std::optional<std::string> sample(double x, double now) {
        const double distance = 0.043;
        if (now - lastReaction < 1.2) { interrupt(); return std::nullopt; }
        if (!start || now - lastMotion > 0.48 || now - began > 1.35) {
            start = x; last = x; extreme = x; sign = 0; began = now; lastMotion = now;
            return std::nullopt;
        }
        if (std::abs(x - last) < 0.003) return std::nullopt;
        last = x; lastMotion = now;
        if (sign == 0) {
            if (std::abs(x - *start) < distance) return std::nullopt;
            sign = x > *start ? 1 : -1;
            extreme = x;
            return std::nullopt;
        }
        if ((x - extreme) * sign > 0) { extreme = x; return std::nullopt; }
        if ((extreme - x) * sign < distance) return std::nullopt;
        interrupt();
        if (now - began < 0.10) return std::nullopt;
        if (now - lastReaction > 14) stage = 0;
        const char* sequence[] = {"look", "tuck", "drowsy"};
        std::string reaction = sequence[stage];
        stage = (stage + 1) % 3;
        lastReaction = now;
        return reaction;
    }
};

inline double gaitTravel(const std::string& clip, double frame) {
    const double v = 0.19;
    if (clip == "start") {
        double t = std::max(0.0, frame - 14);
        return v * (t <= 16 ? t * t / 32 : t - 8);
    }
    if (clip == "stop") {
        double t = std::min(20.0, std::max(0.0, frame));
        return v * (t - t * t / 40);
    }
    return 0;
}

inline double panelHeight(int widthPt, int frameWidth = 288, int frameHeight = 312) {
    int fw = frameWidth < 1 ? 288 : frameWidth;
    int fh = frameHeight < 1 ? 312 : frameHeight;
    return std::round(widthPt * double(fh) / double(fw));
}
inline int physicalWidthPx(int widthPt, unsigned dpi) {
    unsigned used = dpi < 48 ? 96u : dpi;
    return int(std::lround(double(widthPt) * double(used) / 96.0));
}
