#pragma once
#include <algorithm>
#include <cmath>
#include <string>

struct Pt {
    double x = 0, y = 0;
};

struct Vec {
    double dx = 0, dy = 0;
};

struct Rect {
    double x = 0, y = 0, w = 0, h = 0;
    bool null = false;
    double minX() const { return x; }
    double minY() const { return y; }
    double maxX() const { return x + w; }
    double maxY() const { return y + h; }
    double midX() const { return x + w / 2; }
    double midY() const { return y + h / 2; }
    bool empty() const { return null || w <= 0 || h <= 0; }
    bool contains(double px, double py) const { return !null && px >= x && px < maxX() && py >= y && py < maxY(); }
    bool contains(const Rect& r) const {
        return !null && !r.null && r.x >= x && r.y >= y && r.maxX() <= maxX() && r.maxY() <= maxY();
    }
    Rect intersection(const Rect& o) const {
        if (null || o.null) return Rect{0, 0, 0, 0, true};
        double x0 = std::max(x, o.x), y0 = std::max(y, o.y);
        double x1 = std::min(maxX(), o.maxX()), y1 = std::min(maxY(), o.maxY());
        if (x1 < x0 || y1 < y0) return Rect{0, 0, 0, 0, true};
        return Rect{x0, y0, x1 - x0, y1 - y0};
    }
    Rect insetBy(double dx, double dy) const { return Rect{x + dx, y + dy, w - 2 * dx, h - 2 * dy}; }
    Rect offsetBy(double dx, double dy) const { return Rect{x + dx, y + dy, w, h}; }
    bool intersects(const Rect& o) const { return !intersection(o).empty(); }
    bool operator==(const Rect& o) const { return x == o.x && y == o.y && w == o.w && h == o.h && null == o.null; }
    bool operator!=(const Rect& o) const { return !(*this == o); }
};

inline double clampd(double v, double lo, double hi) { return std::min(hi, std::max(lo, v)); }
inline double hypot2(double a, double b) { return std::hypot(a, b); }
inline double ease(double u) {
    u = clampd(u, 0, 1);
    return u * u * (3 - 2 * u);
}
inline double mix(double a, double b, double u) { return a + (b - a) * ease(u); }

struct ScreenInfo {
    std::string key;
    std::string name;
    Rect frame;    // y-up
    Rect visible;  // y-up
    double scale = 1;
};

struct ActivityWindow {
    int pid = 0;
    Rect bounds; // y-up
    bool opaque = true;
    bool game = false;
    unsigned long long id = 0;
    bool onScreen = true;
    int layer = 0;
};
