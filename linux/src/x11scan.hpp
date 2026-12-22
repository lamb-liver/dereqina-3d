// X11 / EWMH window enumeration (replaces CGWindowListCopyWindowInfo + NSRunningApplication).
#pragma once
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <unistd.h>
#include <fstream>
#include <map>
#include <set>
#include <string>
#include <vector>
#include "../../shared/geom.hpp"
#include "detect.hpp"

struct XWin {
    Window id = 0;
    int pid = 0;             // _NET_WM_PID, or a negative per-window stand-in when missing
    Rect frame;              // root coordinates (top-left origin), frame extents included
    bool onScreen = true, fullscreen = false, system = false;
    int layer = 0;           // 0 = normal window, 3 = above / utility (floating)
    double alpha = 1;
    std::string wmClass, wmInstance, title;
};

class X11Scanner {
public:
    Display* dpy = nullptr;
    Window root = 0;
    double scale = 1;
    std::set<Window> own;
    Atom a(const char* n) { return XInternAtom(dpy, n, False); }
    void init(Display* d) { dpy = d; root = DefaultRootWindow(d); }

    static int ignore(Display*, XErrorEvent*) { return 0; }

    std::vector<unsigned long> cards(Window w, const char* prop) {
        std::vector<unsigned long> out;
        Atom type; int fmt; unsigned long n, after; unsigned char* data = nullptr;
        if (XGetWindowProperty(dpy, w, a(prop), 0, 4096, False, AnyPropertyType, &type, &fmt, &n, &after, &data) == Success && data) {
            if (fmt == 32) { auto* l = (unsigned long*)data; out.assign(l, l + n); }
            XFree(data);
        }
        return out;
    }
    std::string text(Window w, const char* prop) {
        std::string out;
        Atom type; int fmt; unsigned long n, after; unsigned char* data = nullptr;
        if (XGetWindowProperty(dpy, w, a(prop), 0, 4096, False, AnyPropertyType, &type, &fmt, &n, &after, &data) == Success && data) {
            if (fmt == 8) out.assign((char*)data, n);
            XFree(data);
        }
        return out;
    }
    std::optional<Window> active() {
        auto v = cards(root, "_NET_ACTIVE_WINDOW");
        if (!v.empty() && v[0]) return Window(v[0]);
        if (!v.empty()) return std::nullopt;
        Window f; int rev; XGetInputFocus(dpy, &f, &rev);   // no EWMH window manager: use input focus
        if (f == None || f == PointerRoot || f == root) return std::nullopt;
        // climb to the top-level child of root
        for (int guard = 0; guard < 32; guard++) {
            Window r, parent, *kids = nullptr; unsigned int nk;
            if (!XQueryTree(dpy, f, &r, &parent, &kids, &nk)) return std::nullopt;
            if (kids) XFree(kids);
            if (parent == root || parent == None) break;
            f = parent;
        }
        return f;
    }
    // Front-to-back list of managed top-level windows.
    std::vector<XWin> scan(const std::vector<Rect>& monitors) {
        auto old = XSetErrorHandler(ignore);
        std::vector<Window> order;
        auto stack = cards(root, "_NET_CLIENT_LIST_STACKING");
        if (stack.empty()) stack = cards(root, "_NET_CLIENT_LIST");
        if (!stack.empty()) for (auto it = stack.rbegin(); it != stack.rend(); ++it) order.push_back(Window(*it));
        else {
            Window r, p, *kids = nullptr; unsigned int nk = 0;
            if (XQueryTree(dpy, root, &r, &p, &kids, &nk) && kids) {
                for (int i = int(nk) - 1; i >= 0; i--) order.push_back(kids[i]);
                XFree(kids);
            }
        }
        auto curDesk = cards(root, "_NET_CURRENT_DESKTOP");
        Atom aHidden = a("_NET_WM_STATE_HIDDEN"), aFull = a("_NET_WM_STATE_FULLSCREEN"), aAbove = a("_NET_WM_STATE_ABOVE");
        Atom tDesktop = a("_NET_WM_WINDOW_TYPE_DESKTOP"), tDock = a("_NET_WM_WINDOW_TYPE_DOCK"),
             tNotif = a("_NET_WM_WINDOW_TYPE_NOTIFICATION"), tUtil = a("_NET_WM_WINDOW_TYPE_UTILITY"),
             tToolbar = a("_NET_WM_WINDOW_TYPE_TOOLBAR"), tSplash = a("_NET_WM_WINDOW_TYPE_SPLASH"),
             tMenu = a("_NET_WM_WINDOW_TYPE_MENU"), tPopup = a("_NET_WM_WINDOW_TYPE_POPUP_MENU"),
             tDrop = a("_NET_WM_WINDOW_TYPE_DROPDOWN_MENU"), tTip = a("_NET_WM_WINDOW_TYPE_TOOLTIP");
        std::vector<XWin> out;
        for (Window w : order) {
            if (own.count(w)) continue;
            XWindowAttributes at;
            if (!XGetWindowAttributes(dpy, w, &at) || at.c_class == InputOnly) continue;
            if (stack.empty() && (at.override_redirect || at.map_state != IsViewable)) continue;
            XWin x; x.id = w;
            Window child; int rx = 0, ry = 0;
            XTranslateCoordinates(dpy, w, root, 0, 0, &rx, &ry, &child);
            double l = 0, r = 0, t = 0, b = 0;
            auto ext = cards(w, "_NET_FRAME_EXTENTS");
            if (ext.size() == 4) { l = ext[0]; r = ext[1]; t = ext[2]; b = ext[3]; }
            x.frame = Rect{(rx - l) / scale, (ry - t) / scale, (at.width + l + r) / scale, (at.height + t + b) / scale};
            auto pid = cards(w, "_NET_WM_PID");
            x.pid = pid.empty() ? -int(w & 0x3fffffff) : int(pid[0]);
            XClassHint hint{};
            if (XGetClassHint(dpy, w, &hint)) {
                if (hint.res_name) { x.wmInstance = hint.res_name; XFree(hint.res_name); }
                if (hint.res_class) { x.wmClass = hint.res_class; XFree(hint.res_class); }
            }
            x.title = text(w, "_NET_WM_NAME");
            if (x.title.empty()) x.title = text(w, "WM_NAME");
            bool hidden = false, above = false;
            for (auto s : cards(w, "_NET_WM_STATE")) {
                if (s == aHidden) hidden = true; else if (s == aFull) x.fullscreen = true; else if (s == aAbove) above = true;
            }
            auto types = cards(w, "_NET_WM_WINDOW_TYPE");
            Atom type = types.empty() ? 0 : Atom(types[0]);
            if (type == tDesktop || type == tDock || type == tNotif || type == tMenu || type == tPopup || type == tDrop || type == tTip) x.system = true;
            if (GameShield::systemOwners().count(GameShield::lower(x.wmInstance)) || GameShield::systemOwners().count(GameShield::lower(x.wmClass))) x.system = true;
            x.layer = (above || type == tUtil || type == tToolbar || type == tSplash) ? 3 : 0;
            auto op = cards(w, "_NET_WM_WINDOW_OPACITY");
            if (!op.empty()) x.alpha = double(op[0] & 0xffffffffUL) / 4294967295.0;
            auto desk = cards(w, "_NET_WM_DESKTOP");
            bool otherDesk = !desk.empty() && !curDesk.empty() && desk[0] != 0xFFFFFFFFUL && (desk[0] & 0xFFFFFFFFUL) != curDesk[0];
            x.onScreen = at.map_state == IsViewable && !hidden && !otherDesk;
            if (x.fullscreen) {   // a full-screen client covers its whole monitor
                double best = 0;
                for (auto& m : monitors) { Rect i = m.intersection(x.frame); double ar = i.empty() ? 0 : i.w * i.h; if (ar > best) { best = ar; x.frame = m; } }
            }
            out.push_back(x);
        }
        XSetErrorHandler(old);
        return out;
    }
    // Process identity from /proc for game detection.
    static void processInfo(int pid, GameIdentity& g) {
        if (pid <= 0) return;
        char buf[4096];
        std::string p = "/proc/" + std::to_string(pid);
        ssize_t n = readlink((p + "/exe").c_str(), buf, sizeof buf - 1);
        if (n > 0) { buf[n] = 0; g.exe = buf; }
        std::ifstream c(p + "/cmdline", std::ios::binary);
        if (c) g.cmdline.assign((std::istreambuf_iterator<char>(c)), std::istreambuf_iterator<char>());
        std::ifstream m(p + "/comm");
        if (m) { std::getline(m, g.comm); }
    }
    // Categories= from a matching .desktop entry (LSApplicationCategoryType equivalent).
    static std::string category(const std::string& wmClass) {
        static std::map<std::string, std::string> cache;
        std::string key = GameShield::lower(wmClass);
        if (key.empty()) return "";
        auto it = cache.find(key); if (it != cache.end()) return it->second;
        std::string result;
        const char* home = getenv("HOME");
        std::vector<std::string> dirs = {std::string(home ? home : "") + "/.local/share/applications", "/usr/local/share/applications",
                                         "/usr/share/applications", "/var/lib/flatpak/exports/share/applications"};
        for (auto& d : dirs) {
            for (auto name : {wmClass, key}) {
                std::ifstream f(d + "/" + name + ".desktop");
                std::string line;
                while (f && std::getline(f, line)) if (line.rfind("Categories=", 0) == 0) { result = line.substr(11); break; }
                if (!result.empty()) break;
            }
            if (!result.empty()) break;
        }
        cache[key] = result;
        return result;
    }
};
