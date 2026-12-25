// 德蕾琪娜 3D 0.7.7 — Linux（GTK 3 / Cairo / X11）
#include <gtk/gtk.h>
#include <gdk/gdkx.h>
#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <curl/curl.h>
#include <libsecret/secret.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <fcntl.h>
#include <unistd.h>
#include <signal.h>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <fstream>
#include <string>
#include <thread>
#include <vector>
#include "../../shared/companion.hpp"
#include "../../shared/draw.hpp"
#include "../../shared/product.hpp"
#include "../../shared/safety.hpp"
#include "../../shared/version.hpp"
#include "x11scan.hpp"

static double mono() {
    using clock = std::chrono::steady_clock;
    static auto t0 = clock::now();
    return std::chrono::duration<double>(clock::now() - t0).count();
}

static std::string exeDir() {
    char buf[4096];
    ssize_t n = readlink("/proc/self/exe", buf, sizeof buf - 1);
    if (n <= 0) return ".";
    buf[n] = 0;
    std::string p(buf);
    auto i = p.find_last_of('/');
    return i == std::string::npos ? "." : p.substr(0, i);
}

static bool existsDir(const std::string& p) {
    return g_file_test(p.c_str(), G_FILE_TEST_IS_DIR);
}

static std::string findPack(const std::string& overridePack) {
    if (!overridePack.empty()) return overridePack;
    std::string exe = exeDir();
    std::vector<std::string> cands = {
        exe + "/pack", exe + "/Resources/pack", exe + "/../macos/pack",
        exe + "/../../macos/pack", std::string("macos/pack"), std::string("../macos/pack")};
    if (const char* env = getenv("DEREQINA_PACK")) cands.insert(cands.begin(), env);
    for (auto& c : cands) if (existsDir(c) && g_file_test((c + "/manifest.json").c_str(), G_FILE_TEST_EXISTS)) return c;
    return exe + "/../macos/pack";
}

static std::string findExtras(const std::string& pack) {
    auto slash = pack.find_last_of('/');
    std::string parent = slash == std::string::npos ? "." : pack.substr(0, slash);
    std::vector<std::string> cands = {parent + "/Extras", exeDir() + "/Extras", exeDir() + "/../macos/Extras", "../macos/Extras"};
    for (auto& c : cands) if (existsDir(c)) return c;
    return parent + "/Extras";
}

static std::string configDir() {
    const char* xdg = getenv("XDG_CONFIG_HOME");
    std::string base = xdg && *xdg ? xdg : std::string(getenv("HOME") ? getenv("HOME") : ".") + "/.config";
    std::string dir = base + "/dereqina-pet";
    g_mkdir_with_parents(dir.c_str(), 0755);
    return dir;
}

static const SecretSchema kSchema = {
    "local.dereqina3d.hoyolab", SECRET_SCHEMA_NONE,
    {{"account", SECRET_SCHEMA_ATTRIBUTE_STRING}, {nullptr, SECRET_SCHEMA_ATTRIBUTE_STRING}},
    0, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr};

struct LinuxHost;

struct LinuxApp {
    LinuxHost* host = nullptr;
    Companion pet;
    GtkWidget* panel = nullptr;
    GtkWidget* hover = nullptr;
    GtkWidget* hint = nullptr;
    GtkStatusIcon* tray = nullptr;
    GtkWidget* menu = nullptr;
    cairo_surface_t* frame = nullptr;
    Canvas canvas;
    X11Scanner scan;
    Display* dpy = nullptr;
    double rootH = 0;
    FILE* audit = nullptr;
    double quitAfter = 0, start = 0;
    int hoverIndex = -1;
    int hoverPressed = -1;
    std::string hintText;
    double hintUntil = 0;
    int hintWidth = 240;
    bool talking = false;
    bool hintBattery = false;
    double hintFrac = 1;
    guint tickId = 0, scanId = 0;
    int recoverFd = -1;
    bool passHotkeyLive = false, hideHotkeyLive = false;
    std::string hotkeyError;
};

struct LinuxHost : Host {
    LinuxApp* app = nullptr;
    double uptime() override { return mono(); }
    double unixNow() override { return double(std::time(nullptr)); }
    Pt cursor() override {
        GdkDisplay* gd = gdk_display_get_default();
        GdkSeat* seat = gdk_display_get_default_seat(gd);
        GdkDevice* pointer = gdk_seat_get_pointer(seat);
        int x = 0, y = 0;
        gdk_device_get_position(pointer, nullptr, &x, &y);
        return {double(x), app->rootH - y};
    }
    int buttons() override {
        GdkDisplay* gd = gdk_display_get_default();
        GdkSeat* seat = gdk_display_get_default_seat(gd);
        GdkDevice* pointer = gdk_seat_get_pointer(seat);
        GdkModifierType mask;
        gdk_device_get_state(pointer, gdk_get_default_root_window(), nullptr, &mask);
        return (mask & GDK_BUTTON1_MASK) ? 1 : 0;
    }
    std::vector<ScreenInfo> screens() override {
        std::vector<ScreenInfo> out;
        GdkDisplay* gd = gdk_display_get_default();
        int n = gdk_display_get_n_monitors(gd);
        for (int i = 0; i < n; i++) {
            GdkMonitor* m = gdk_display_get_monitor(gd, i);
            GdkRectangle f{}, w{};
            gdk_monitor_get_geometry(m, &f);
            gdk_monitor_get_workarea(m, &w);
            ScreenInfo s;
            s.key = std::to_string(i);
            s.name = gdk_monitor_get_model(m) ? gdk_monitor_get_model(m) : s.key;
            s.scale = gdk_monitor_get_scale_factor(m);
            s.frame = {double(f.x), app->rootH - (f.y + f.height), double(f.width), double(f.height)};
            s.visible = {double(w.x), app->rootH - (w.y + w.height), double(w.width), double(w.height)};
            out.push_back(s);
        }
        if (out.empty()) out.push_back(ScreenInfo{"0", "螢幕", {0, 0, 1920, 1080}, {0, 0, 1920, 1040}, 1});
        return out;
    }
    std::vector<ActivityWindow> windows() override {
        std::vector<ActivityWindow> out;
        auto screens = this->screens();
        std::vector<Rect> mon;
        for (auto& s : screens) mon.push_back({s.frame.x, app->rootH - s.frame.maxY(), s.frame.w, s.frame.h});
        for (auto& x : app->scan.scan(mon)) {
            ActivityWindow w;
            w.pid = x.pid;
            w.id = x.id;
            w.bounds = {x.frame.x, app->rootH - x.frame.maxY(), x.frame.w, x.frame.h};
            w.opaque = x.alpha >= 0.99 && x.layer == 0;
            w.onScreen = x.onScreen;
            w.layer = x.layer;
            GameIdentity g;
            g.wmClass = x.wmClass; g.wmInstance = x.wmInstance; g.title = x.title;
            X11Scanner::processInfo(x.pid, g);
            g.category = X11Scanner::category(x.wmClass);
            w.game = GameShield::isGame(g, {});
            if (x.system) w.game = false;
            out.push_back(w);
        }
        return out;
    }
    std::optional<int> frontPid() override {
        auto a = app->scan.active();
        if (!a) return std::nullopt;
        auto pid = app->scan.cards(*a, "_NET_WM_PID");
        if (pid.empty()) return std::nullopt;
        return int(pid[0]);
    }
    bool frontIsSystem() override {
        auto a = app->scan.active();
        if (!a) return true;
        XClassHint hint{};
        std::string cls;
        if (XGetClassHint(app->dpy, *a, &hint)) {
            if (hint.res_class) { cls = hint.res_class; XFree(hint.res_class); }
            if (hint.res_name) XFree(hint.res_name);
        }
        return GameShield::systemOwners().count(GameShield::lower(cls)) > 0;
    }
    bool classifyGame(const ActivityWindow& w) override { return w.game; }
    bool onBattery() override {
        for (int i = 0; i < 4; i++) {
            std::string path = "/sys/class/power_supply/BAT" + std::to_string(i) + "/status";
            std::ifstream f(path);
            std::string s;
            if (f && std::getline(f, s) && s == "Discharging") return true;
        }
        std::ifstream ac("/sys/class/power_supply/AC/online");
        int online = 1;
        if (ac) ac >> online;
        return online == 0 && g_file_test("/sys/class/power_supply/BAT0", G_FILE_TEST_EXISTS);
    }
    void place(Rect frame) override {
        if (!app->panel) return;
        int x = int(std::lround(frame.x));
        int y = int(std::lround(app->rootH - frame.maxY()));
        gtk_window_move(GTK_WINDOW(app->panel), x, y);
        gtk_window_resize(GTK_WINDOW(app->panel), int(std::lround(frame.w)), int(std::lround(frame.h)));
        gtk_window_set_keep_above(GTK_WINDOW(app->panel), app->pet.pinned ? TRUE : FALSE);
    }
    void hideChrome() override {
        if (app->hover) gtk_widget_hide(app->hover);
        if (app->hint) gtk_widget_hide(app->hint);
    }
    void setVisible(bool visible) override {
        if (!app->panel) return;
        if (visible) {
            gtk_widget_show(app->panel);
            gtk_widget_show_all(app->panel);
            if (GdkWindow* gw = gtk_widget_get_window(app->panel)) {
                gdk_window_show(gw);
                gdk_window_raise(gw);
            }
            place(app->pet.position);
        } else {
            gtk_widget_hide(app->panel);
            hideChrome();
        }
    }
    static void shapePass(GtkWidget* win, bool pass) {
        if (!win) return;
        GdkWindow* gw = gtk_widget_get_window(win);
        if (!gw) return;
        if (pass) {
            cairo_region_t* empty = cairo_region_create();
            gdk_window_input_shape_combine_region(gw, empty, 0, 0);
            cairo_region_destroy(empty);
        } else {
            gdk_window_input_shape_combine_region(gw, nullptr, 0, 0);
        }
    }
    void setPassThrough(bool pass) override {
        shapePass(app->panel, pass);
        shapePass(app->hint, true);
        bool hoverPass = pass || app->pet.passThrough() || !app->pet.interactive();
        shapePass(app->hover, hoverPass);
        if (hoverPass && app->hover) gtk_widget_hide(app->hover);
    }
    void requestRedraw() override { if (app->panel) gtk_widget_queue_draw(app->panel); }
    double doubleClickInterval() const override {
        int ms = 350;
        g_object_get(gtk_settings_get_default(), "gtk-double-click-time", &ms, nullptr);
        return ms / 1000.0;
    }
    bool showDialogue(const std::string& text, bool notice, bool battery) override {
        if (!app->hint || !gtk_widget_get_visible(app->panel) || (!notice && mono() < app->hintUntil)) return false;
        showHint(text, "dialogue", notice ? 6 : 3.2, battery, 1);
        return app->talking;
    }
    void showHint(const std::string& text, const std::string& glyph, double seconds, bool battery, double frac) override {
        if (!app->hint) return;
        PangoLayout* layout = gtk_widget_create_pango_layout(app->hint, text.c_str());
        int pixels = 0;
        pango_layout_get_pixel_size(layout, &pixels, nullptr);
        g_object_unref(layout);
        int width = std::max(100, pixels + (battery ? 44 : 26));
        app->talking = glyph == "dialogue";
        if (app->talking) {
            auto box = Rules::bubble(app->pet.position, app->pet.screen.visible, width, 30);
            if (!box) { app->talking = false; return; }
            gtk_window_move(GTK_WINDOW(app->hint), int(box->x), int(app->rootH - box->maxY()));
        }
        app->hintUntil = mono() + seconds;
        app->hintWidth = width;
        gtk_window_resize(GTK_WINDOW(app->hint), width, 30);
        app->hintText = text;
        app->hintBattery = battery;
        app->hintFrac = frac;
        gtk_widget_show(app->hint);
        shapePass(app->hint, true);
        gtk_widget_queue_draw(app->hint);
    }
    void announcePass(bool passing) override {
        std::string how = "系統匣選單恢復";
        auto pass = app->pet.advertisedPassShortcut();
        if (!pass.empty()) how = pass + "、" + how;
        else if (app->pet.hoverChrome) how = "懸停工具列或" + how;
        showHint(passing ? "穿透中 · " + how : "已恢復互動", "info", passing ? 3 : 1.6, false, 1);
    }
    void syncChrome() override;
    std::string configDir() override { return ::configDir(); }
    bool secretRead(const std::string& account, std::string& value) override {
        GError* err = nullptr;
        gchar* pw = secret_password_lookup_sync(&kSchema, nullptr, &err, "account", account.c_str(), nullptr);
        if (err) { g_error_free(err); return false; }
        if (!pw) return false;
        value = pw;
        secret_password_free(pw);
        return true;
    }
    bool secretWrite(const std::string& account, const std::string& value) override {
        GError* err = nullptr;
        gboolean ok = secret_password_store_sync(&kSchema, SECRET_COLLECTION_DEFAULT, "Dereqina HoYoLAB",
                                                 value.c_str(), nullptr, &err, "account", account.c_str(), nullptr);
        if (err) { g_error_free(err); return false; }
        return ok;
    }
    bool secretDelete(const std::string& account, std::string& error) override {
        GError* err = nullptr;
        gboolean ok = secret_password_clear_sync(&kSchema, nullptr, &err, "account", account.c_str(), nullptr);
        if (err) {
            error = err->message ? err->message : "無法刪除登入憑證，請稍後再試。";
            if (Safety::looksSensitive(error)) error = "無法刪除登入憑證，請稍後再試。";
            g_error_free(err);
            return false;
        }
        (void)ok;  // Secret Service treats a missing item as a successful clear.
        GError* verifyErr = nullptr;
        gchar* leftover = secret_password_lookup_sync(&kSchema, nullptr, &verifyErr, "account", account.c_str(), nullptr);
        if (verifyErr) {
            error = verifyErr->message ? verifyErr->message : "無法確認登入憑證已刪除，請稍後再試。";
            if (Safety::looksSensitive(error)) error = "無法確認登入憑證已刪除，請稍後再試。";
            g_error_free(verifyErr);
            if (leftover) secret_password_free(leftover);
            return false;
        }
        if (leftover) {
            secret_password_free(leftover);
            error = "登入憑證仍在密鑰庫中，請稍後再試。";
            return false;
        }
        error.clear();
        return true;
    }
    void httpGetNote(const std::string& role, const std::string& server, const std::string& uid,
                     const std::string& token, std::function<void(bool, ZZZNote, std::string)> done) override {
        std::thread([=] {
            std::string url = "https://sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/note?server=" + server + "&role_id=" + role;
            CURL* c = curl_easy_init();
            std::string body;
            auto write = [](char* p, size_t s, size_t n, void* u) {
                static_cast<std::string*>(u)->append(p, s * n);
                return s * n;
            };
            struct curl_slist* hdr = nullptr;
            std::string cookie = "Cookie: ltuid_v2=" + uid + "; ltoken_v2=" + token;
            std::string ds = "DS: " + hoyolabDS();
            hdr = curl_slist_append(hdr, cookie.c_str());
            hdr = curl_slist_append(hdr, "x-rpc-client_type: 5");
            hdr = curl_slist_append(hdr, "x-rpc-app_version: 1.5.0");
            hdr = curl_slist_append(hdr, "x-rpc-language: zh-tw");
            hdr = curl_slist_append(hdr, ds.c_str());
            hdr = curl_slist_append(hdr, "Origin: https://act.hoyolab.com");
            hdr = curl_slist_append(hdr, "Referer: https://act.hoyolab.com/");
            curl_easy_setopt(c, CURLOPT_URL, url.c_str());
            curl_easy_setopt(c, CURLOPT_HTTPHEADER, hdr);
            curl_easy_setopt(c, CURLOPT_WRITEFUNCTION, +write);
            curl_easy_setopt(c, CURLOPT_WRITEDATA, &body);
            curl_easy_setopt(c, CURLOPT_TIMEOUT, 15L);
            CURLcode rc = curl_easy_perform(c);
            curl_slist_free_all(hdr);
            curl_easy_cleanup(c);
            ZZZNote note;
            std::string err;
            bool ok = rc == CURLE_OK && parseZZZNote(body, note, err);
            if (rc != CURLE_OK) err = std::string("網路連線失敗：") + curl_easy_strerror(rc);
            g_idle_add_full(G_PRIORITY_DEFAULT, [](gpointer data) -> gboolean {
                auto* pack = static_cast<std::tuple<std::function<void(bool, ZZZNote, std::string)>, bool, ZZZNote, std::string>*>(data);
                std::get<0>(*pack)(std::get<1>(*pack), std::get<2>(*pack), std::get<3>(*pack));
                delete pack;
                return G_SOURCE_REMOVE;
            }, new std::tuple<std::function<void(bool, ZZZNote, std::string)>, bool, ZZZNote, std::string>(done, ok, note, err), nullptr);
        }).detach();
    }
};

static void canvasToSurface(const Canvas& c, cairo_surface_t*& surf) {
    if (!surf || cairo_image_surface_get_width(surf) != c.w || cairo_image_surface_get_height(surf) != c.h) {
        if (surf) cairo_surface_destroy(surf);
        surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, c.w, c.h);
    }
    unsigned char* dst = cairo_image_surface_get_data(surf);
    int stride = cairo_image_surface_get_stride(surf);
    for (int y = 0; y < c.h; y++) {
        auto* row = reinterpret_cast<uint32_t*>(dst + y * stride);
        for (int x = 0; x < c.w; x++) {
            const uint8_t* p = c.px.data() + (size_t(y) * c.w + x) * 4;
            row[x] = (uint32_t(p[3]) << 24) | (uint32_t(p[2]) << 16) | (uint32_t(p[1]) << 8) | p[0];
        }
    }
    cairo_surface_mark_dirty(surf);
}

static gboolean onDraw(GtkWidget*, cairo_t* cr, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    app->pet.render(app->canvas);
    canvasToSurface(app->canvas, app->frame);
    cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
    cairo_set_source_rgba(cr, 0, 0, 0, 0);
    cairo_paint(cr);
    if (app->frame) {
        cairo_set_operator(cr, CAIRO_OPERATOR_OVER);
        cairo_set_source_surface(cr, app->frame, 0, 0);
        cairo_paint(cr);
    }
    if (app->audit) {
        std::fprintf(app->audit, "t=%.2f state=%s pos=%.1f,%.1f\n", mono() - app->start, app->pet.activityName().c_str(),
                     app->pet.position.x, app->pet.position.y);
        std::fflush(app->audit);
    }
    return FALSE;
}

static gboolean onHoverDraw(GtkWidget*, cairo_t* cr, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    Canvas c; c.resize(Product::kHoverBarWidth, Product::kHoverBarHeight);
    drawHoverBar(c, app->hoverIndex, app->pet.passThrough());
    cairo_surface_t* s = nullptr;
    canvasToSurface(c, s);
    cairo_set_source_surface(cr, s, 0, 0);
    cairo_paint(cr);
    cairo_surface_destroy(s);
    return FALSE;
}

static gboolean onHintDraw(GtkWidget* w, cairo_t* cr, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    int width = 240, height = 30;
    gtk_window_get_size(GTK_WINDOW(w), &width, &height);
    Canvas c; c.resize(width, height);
    drawHintPill(c, app->hintText, app->hintBattery, app->hintFrac);
    cairo_surface_t* s = nullptr;
    canvasToSurface(c, s);
    cairo_set_source_surface(cr, s, 0, 0);
    cairo_paint(cr);
    cairo_surface_destroy(s);
    PangoLayout* layout = gtk_widget_create_pango_layout(w, app->hintText.c_str());
    cairo_set_source_rgb(cr, 0.94, 0.94, 0.92);
    cairo_move_to(cr, app->hintBattery ? 30 : 12, 7);
    pango_cairo_show_layout(cr, layout);
    g_object_unref(layout);
    return FALSE;
}

static void placeChrome(LinuxApp* app) {
    if (!app->hover || !app->panel) return;
    int px, py, pw, ph;
    gtk_window_get_position(GTK_WINDOW(app->panel), &px, &py);
    gtk_window_get_size(GTK_WINDOW(app->panel), &pw, &ph);
    int hx = px + pw / 2 - Product::kHoverBarWidth / 2, hy = py - Product::kHoverBarHeight - 6;
    if (hy < 2) { hx = px + pw + 8; hy = py + ph / 2; }
    if (hx + Product::kHoverBarWidth > int(app->rootH) + 4000) hx = px - Product::kHoverBarWidth - 8;
    gtk_window_move(GTK_WINDOW(app->hover), hx, hy);
    if (app->hint && !app->talking && gtk_widget_get_visible(app->hint)) {
        const auto& area = app->pet.screen.visible;
        int x = int(clampd(px + (pw - app->hintWidth) / 2, area.minX(), area.maxX() - app->hintWidth));
        gtk_window_move(GTK_WINDOW(app->hint), x, std::max(2, hy - 34));
    }
}

void LinuxHost::syncChrome() {
    if (!app->panel) return;
    Pt c = cursor();
    bool near = app->pet.position.insetBy(-14, -14).contains(c.x, c.y);
    auto overlay = Safety::resolveOverlay(app->pet.lockClickThrough,
                                          app->pet.temporaryUntil && app->pet.host && app->pet.host->unixNow() < *app->pet.temporaryUntil,
                                          false, !app->pet.interactive(), app->pet.hoverChrome, app->pet.interactive(),
                                          app->pet.held.has_value(), app->pet.menuOpen);
    placeChrome(app);
    int hx = 0, hy = 0, hw = Product::kHoverBarWidth, hh = Product::kHoverBarHeight;
    if (app->hover) gtk_window_get_position(GTK_WINDOW(app->hover), &hx, &hy);
    bool onBar = app->hover && gtk_widget_get_visible(app->hover) &&
                 c.x >= hx && c.x <= hx + hw && (app->rootH - c.y) >= hy && (app->rootH - c.y) <= hy + hh;
    int px = 0, py = 0, pw = 0, ph = 0;
    if (app->panel) {
        gtk_window_get_position(GTK_WINDOW(app->panel), &px, &py);
        gtk_window_get_size(GTK_WINDOW(app->panel), &pw, &ph);
    }
    bool toward = Product::towardToolbar(c.x, c.y, px + pw / 2.0, app->rootH - py, hx, app->rootH - (hy + hh), hx + hw, app->rootH - hy);
    Product::HoverSample sample;
    sample.now = app->pet.host ? app->pet.host->uptime() : 0;
    sample.allowed = overlay.showHoverBar && !app->pet.dragged;
    sample.nearCharacter = near;
    sample.onBar = onBar;
    sample.towardBar = toward;
    bool show = Product::updateHover(app->pet.hoverMachine, sample);
    if (show) {
        gtk_widget_show(app->hover);
        shapePass(app->hover, overlay.hoverIgnoresMouse);
        placeChrome(app);
    } else gtk_widget_hide(app->hover);
    shapePass(app->hint, true);
    if (!app->pet.interactive() && app->hint) gtk_widget_hide(app->hint);
    if (app->tray) {
        Canvas icon; icon.resize(19, 18);
        drawTrayIcon(icon, app->pet.trayIndicator());
        cairo_surface_t* s = nullptr;
        canvasToSurface(icon, s);
        GdkPixbuf* pb = gdk_pixbuf_get_from_surface(s, 0, 0, 19, 18);
        gtk_status_icon_set_from_pixbuf(app->tray, pb);
        g_object_unref(pb);
        cairo_surface_destroy(s);
        gtk_status_icon_set_tooltip_text(app->tray, (std::string(DEREQINA_VERSION_LABEL) + " · " + app->pet.activityName()).c_str());
    }
}

static gboolean onTick(gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    app->pet.tick();
    if (app->hint && gtk_widget_get_visible(app->hint)) {
        if (mono() >= app->hintUntil) gtk_widget_hide(app->hint);
        else if (app->talking) {
            auto box = Rules::bubble(app->pet.position, app->pet.screen.visible, app->hintWidth, 30);
            if (box && !app->pet.refuge && app->pet.interactive())
                gtk_window_move(GTK_WINDOW(app->hint), int(box->x), int(app->rootH - box->maxY()));
            else gtk_widget_hide(app->hint);
        }
    }
    if (app->quitAfter > 0 && mono() - app->start >= app->quitAfter) gtk_main_quit();
    return TRUE;
}

static gboolean onScan(gpointer data) {
    static_cast<LinuxApp*>(data)->pet.refreshActivity();
    return TRUE;
}

static void rebuildMenu(LinuxApp* app);
static void requestReminder(LinuxApp* app, const std::string& kind, double minutes);
static void promptManualEnergy(LinuxApp* app);
static void promptHoYoLAB(LinuxApp* app);
static void unlinkHoYoLABFromUI(LinuxApp* app);

static gboolean onButton(GtkWidget*, GdkEventButton* e, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    Pt p{e->x_root, app->rootH - e->y_root};
    if (e->type == GDK_BUTTON_PRESS && e->button == 1) app->pet.grab(p);
    else if (e->type == GDK_BUTTON_RELEASE && e->button == 1) app->pet.release(e->type == GDK_2BUTTON_PRESS ? 2 : 1, p);
    else if (e->type == GDK_2BUTTON_PRESS && e->button == 1) app->pet.release(2, p);
    else if (e->type == GDK_BUTTON_PRESS && e->button == 3 && app->menu) {
        app->pet.menuOpen = true;
        rebuildMenu(app);
        gtk_menu_popup_at_pointer(GTK_MENU(app->menu), (GdkEvent*)e);
        app->pet.menuOpen = false;
    }
    return TRUE;
}

static gboolean onMotion(GtkWidget*, GdkEventMotion* e, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    if (app->pet.held) app->pet.drag({e->x_root, app->rootH - e->y_root});
    return TRUE;
}

static void rebuildMenu(LinuxApp* app);
static void showSettings(LinuxApp* app);

static gboolean onHoverButton(GtkWidget*, GdkEventButton* e, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    int i = int((e->x - 4) / 34);
    if (i < 0 || i >= Product::kHoverButtonCount) return TRUE;
    if (e->type == GDK_BUTTON_PRESS) {
        app->hoverPressed = i;
        app->hoverIndex = i;
        Product::hoverPress(app->pet.hoverMachine, i);
        return TRUE;
    }
    if (e->type != GDK_BUTTON_RELEASE) return TRUE;
    int activated = Product::hoverRelease(app->pet.hoverMachine, i, i == app->hoverPressed);
    app->hoverPressed = -1;
    if (activated == 0 && app->menu) {
        rebuildMenu(app);
        gtk_menu_popup_at_pointer(GTK_MENU(app->menu), (GdkEvent*)e);
    } else if (activated == 1) app->pet.togglePass();
    else if (activated == 2) app->pet.toggleHide();
    else if (activated == 3) gtk_main_quit();
    return TRUE;
}

static GtkWidget* makePopup(const char* title, int w, int h) {
    GtkWidget* win = gtk_window_new(GTK_WINDOW_POPUP);
    gtk_window_set_title(GTK_WINDOW(win), title);
    gtk_window_set_default_size(GTK_WINDOW(win), w, h);
    gtk_window_set_keep_above(GTK_WINDOW(win), TRUE);
    gtk_window_set_skip_taskbar_hint(GTK_WINDOW(win), TRUE);
    gtk_window_set_accept_focus(GTK_WINDOW(win), FALSE);
    gtk_window_set_focus_on_map(GTK_WINDOW(win), FALSE);
    gtk_window_set_type_hint(GTK_WINDOW(win), GDK_WINDOW_TYPE_HINT_UTILITY);
    gtk_widget_set_app_paintable(win, TRUE);
    GdkScreen* screen = gtk_widget_get_screen(win);
    GdkVisual* vis = gdk_screen_get_rgba_visual(screen);
    if (vis) gtk_widget_set_visual(win, vis);
    return win;
}

static void registerHotkeys(LinuxApp* app);
static bool captureHotkey(LinuxApp* app, bool pass);

static void addItem(GtkWidget* menu, const char* title, GCallback cb, gpointer data) {
    GtkWidget* it = gtk_menu_item_new_with_label(title);
    g_signal_connect(it, "activate", cb, data);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), it);
}

static Product::StatusInput linuxStatus(LinuxApp* app) {
    Product::StatusInput in;
    in.modeTitle = app->pet.mode == CompanionMode::Stay ? "原地陪伴" : app->pet.mode == CompanionMode::Quiet ? "安靜陪伴" : "自由活動";
    in.screenName = app->pet.screen.name.empty() ? "主螢幕" : app->pet.screen.name;
    in.hiddenManual = app->pet.snoozeUntil.has_value();
    if (app->pet.snoozeUntil && app->pet.host) {
        double left = *app->pet.snoozeUntil - app->pet.host->unixNow();
        if (left < 86400 * 30) in.hideMinutesLeft = std::max(1, int(std::ceil(left / 60.0)));
    }
    in.hiddenByAvoidance = (app->pet.shielded && *app->pet.shielded) && !app->pet.snoozeUntil;
    in.passManual = app->pet.lockClickThrough;
    in.passTimed = app->pet.temporaryUntil.has_value();
    in.quietMode = app->pet.mode == CompanionMode::Quiet;
    in.originalScreenMissing = app->pet.originalScreenMissing;
    in.onMainAfterFallback = app->pet.originalScreenMissing;
    in.perched = app->pet.seat.has_value();
    in.stayOnSill = app->pet.stayOnSill;
    if (app->pet.queuedAction) in.queuedAction = *app->pet.queuedAction;
    return in;
}

static void addDisabled(GtkWidget* menu, const std::string& title) {
    GtkWidget* it = gtk_menu_item_new_with_label(title.c_str());
    gtk_widget_set_sensitive(it, FALSE);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), it);
}

static void rebuildMenu(LinuxApp* app) {
    if (app->menu) gtk_widget_destroy(app->menu);
    app->menu = gtk_menu_new();
    auto status = linuxStatus(app);
    addDisabled(app->menu, Product::statusSummary(status));
    std::string recovery = Product::recoveryAction(status);
    std::string hideTitle = Product::hideShowTitle(status.hiddenManual);
    if (recovery != hideTitle) {
        if (recovery == "恢復互動") addItem(app->menu, "恢復互動", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.recoverInteraction(); }), app);
        else if (recovery == "查看生效規則…" || recovery == "編輯此規則…")
            addItem(app->menu, recovery.c_str(), G_CALLBACK(+[](GtkWidget*, gpointer d) {
                auto* app = static_cast<LinuxApp*>(d);
                GtkWidget* dlg = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_INFO, GTK_BUTTONS_OK, "%s", app->pet.recoverySummary().c_str());
                gtk_dialog_run(GTK_DIALOG(dlg));
                gtk_widget_destroy(dlg);
            }), app);
        else if (recovery == "取消下一個動作") addItem(app->menu, "取消下一個動作", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.queuedAction.reset(); }), app);
    }
    if (hideTitle == "顯示角色")
        addItem(app->menu, Safety::menuTitle(hideTitle, app->pet.hideHotkey).c_str(), G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.recoverShowCharacter(); }), app);
    else
        addItem(app->menu, Safety::menuTitle(hideTitle, app->pet.hideHotkey).c_str(), G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.toggleHide(); }), app);
    addItem(app->menu, Safety::menuTitle("滑鼠穿透", app->pet.passHotkey).c_str(), G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.togglePass(); }), app);
    auto passNote = Product::passAnnotation({app->pet.lockClickThrough, app->pet.temporaryUntil.has_value(), false, app->pet.mode == CompanionMode::Quiet});
    if (!passNote.empty()) addDisabled(app->menu, passNote);
    GtkWidget* timed = gtk_menu_item_new_with_label("計時選項");
    GtkWidget* timedMenu = gtk_menu_new();
    addItem(timedMenu, "收起 10 分鐘", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.hideFor(10); }), app);
    addItem(timedMenu, "收起 30 分鐘", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.hideFor(30); }), app);
    addItem(timedMenu, "收起 60 分鐘", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.hideFor(60); }), app);
    addItem(timedMenu, "滑鼠穿透 10 分鐘", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.temporaryUntil = app->pet.host->unixNow() + 600;
        app->pet.host->announcePass(true);
    }), app);
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(timed), timedMenu);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), timed);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), gtk_separator_menu_item_new());
    GtkWidget* modes = gtk_menu_item_new_with_label("陪伴模式");
    GtkWidget* modeMenu = gtk_menu_new();
    addItem(modeMenu, "自由活動", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setMode(CompanionMode::Free); }), app);
    addItem(modeMenu, "原地陪伴", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setMode(CompanionMode::Stay); }), app);
    addItem(modeMenu, "安靜陪伴", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setMode(CompanionMode::Quiet); }), app);
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(modes), modeMenu);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), modes);
    GtkWidget* interact = gtk_menu_item_new_with_label("互動");
    GtkWidget* interactMenu = gtk_menu_new();
    if (app->pet.seat) {
        addItem(interactMenu, app->pet.stayOnSill ? "取消留在這個窗沿" : "留在這個窗沿", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.stayHereOnSill(); }), app);
        addItem(interactMenu, "起身", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.trigger("rise"); }), app);
    }
    addItem(interactMenu, "打招呼", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.trigger("greeting"); }), app);
    addItem(interactMenu, "伸懶腰", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.trigger("stretch"); }), app);
    addItem(interactMenu, "整理頭髮", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.trigger("tuck"); }), app);
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(interact), interactMenu);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), interact);
    GtkWidget* place = gtk_menu_item_new_with_label("大小與位置");
    GtkWidget* placeMenu = gtk_menu_new();
    addItem(placeMenu, "小 · 108 pt", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setWidth(108); }), app);
    addItem(placeMenu, "標準 · 144 pt", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setWidth(144); }), app);
    addItem(placeMenu, "中大 · 180 pt", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setWidth(180); }), app);
    addItem(placeMenu, "大 · 216 pt", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setWidth(216); }), app);
    addItem(placeMenu, "自由桌面漫步（不強制掉落）", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.toggleFreeRoam(); }), app);
    addItem(placeMenu, "回到螢幕底部", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.returnToFloor(); }), app);
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(place), placeMenu);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), place);
    GtkWidget* remind = gtk_menu_item_new_with_label("提醒與電量");
    GtkWidget* remindMenu = gtk_menu_new();
    addItem(remindMenu, "25 分鐘後提醒休息", G_CALLBACK(+[](GtkWidget*, gpointer d) { requestReminder(static_cast<LinuxApp*>(d), "rest", 25); }), app);
    addItem(remindMenu, "45 分鐘後提醒喝水", G_CALLBACK(+[](GtkWidget*, gpointer d) { requestReminder(static_cast<LinuxApp*>(d), "water", 45); }), app);
    addItem(remindMenu, "手動輸入目前電量…", G_CALLBACK(+[](GtkWidget*, gpointer d) { promptManualEnergy(static_cast<LinuxApp*>(d)); }), app);
    if (app->pet.hoyolabLinked) {
        addDisabled(remindMenu, "UID " + app->pet.maskedRole() + " · " + zzzServerTitle(app->pet.hoyolabServer));
        addItem(remindMenu, "更改 HoYoLAB 連動…", G_CALLBACK(+[](GtkWidget*, gpointer d) { promptHoYoLAB(static_cast<LinuxApp*>(d)); }), app);
        addItem(remindMenu, "解除 HoYoLAB 連動", G_CALLBACK(+[](GtkWidget*, gpointer d) { unlinkHoYoLABFromUI(static_cast<LinuxApp*>(d)); }), app);
    } else {
        addItem(remindMenu, "連動 HoYoLAB 即時電量…", G_CALLBACK(+[](GtkWidget*, gpointer d) { promptHoYoLAB(static_cast<LinuxApp*>(d)); }), app);
    }
    if (!app->pet.reminderStatus().empty()) addDisabled(remindMenu, app->pet.reminderStatus());
    if (app->pet.hoyolabLinked) addDisabled(remindMenu, app->pet.hoyolabStatus(true));
    if (app->pet.packFallbackNotice) {
        addItem(remindMenu, "回到內建素材", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.restoreBuiltinPack(); }), app);
    }
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(remind), remindMenu);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), remind);
    GtkWidget* dialogueItem = gtk_menu_item_new_with_label("對話台詞");
    GtkWidget* lines = gtk_menu_new();
    addItem(lines, "開啟台詞檔…", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        if (app->pet.prepareDialogueFile()) {
            gchar* uri = g_filename_to_uri((configDir() + "/dialogue.txt").c_str(), nullptr, nullptr);
            bool ok = uri && gtk_show_uri_on_window(nullptr, uri, GDK_CURRENT_TIME, nullptr);
            g_free(uri);
            if (ok) return;
        }
        app->pet.host->showHint("無法開啟台詞檔，請檢查檔案與權限", "info", 5, false, 1);
    }), app);
    addItem(lines, "重新載入台詞", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        static_cast<LinuxApp*>(d)->pet.selectDialogue(false);
    }), app);
    addItem(lines, "恢復內建台詞（保留自訂檔）", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        static_cast<LinuxApp*>(d)->pet.selectDialogue(true);
    }), app);
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(dialogueItem), lines);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), dialogueItem);
    addItem(app->menu, "設定…", G_CALLBACK(+[](GtkWidget*, gpointer d) { showSettings(static_cast<LinuxApp*>(d)); }), app);
    addItem(app->menu, "操作說明", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        GtkWidget* dlg = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_INFO, GTK_BUTTONS_OK,
            "• 開啟選單：在她身上按右鍵、把滑鼠停在她身上再按頭頂的「⋯」，或點系統匣圖示。\n"
            "• 拖曳：按住她拖到窗沿，出現導引線時放手就會坐下。\n"
            "• 立即收起與結束是分開的操作。\n"
            "• 若角色收起或穿透後找不到，再執行一次程式即可叫出恢復選單。\n\n%s",
            Product::bundledVersionLabel().c_str());
        gtk_dialog_run(GTK_DIALOG(dlg));
        gtk_widget_destroy(dlg);
        (void)app;
    }), app);
    addItem(app->menu, "結束德蕾琪娜 3D", G_CALLBACK(+[](GtkWidget*, gpointer) { gtk_main_quit(); }), app);
    gtk_widget_show_all(app->menu);
}

static void requestReminder(LinuxApp* app, const std::string& kind, double minutes) {
    if (!app->pet.reminderKind.empty()) {
        std::string clock = app->pet.reminderStatus();
        GtkWidget* dlg = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_QUESTION, GTK_BUTTONS_NONE,
            "%s", Polish::reminderReplacePrompt(app->pet.reminderKind, clock).c_str());
        gtk_dialog_add_button(GTK_DIALOG(dlg), "取代", GTK_RESPONSE_ACCEPT);
        gtk_dialog_add_button(GTK_DIALOG(dlg), "取消", GTK_RESPONSE_CANCEL);
        int resp = gtk_dialog_run(GTK_DIALOG(dlg));
        gtk_widget_destroy(dlg);
        if (resp != GTK_RESPONSE_ACCEPT) return;
        app->pet.remind(kind, minutes, true);
        return;
    }
    app->pet.remind(kind, minutes, true);
}

static void promptManualEnergy(LinuxApp* app) {
    GtkWidget* dlg = gtk_dialog_new_with_buttons("絕區零電量回滿提醒", nullptr, GTK_DIALOG_MODAL,
                                                 "開始倒數", GTK_RESPONSE_ACCEPT, "取消", GTK_RESPONSE_CANCEL, nullptr);
    gtk_window_set_default_size(GTK_WINDOW(dlg), 380, 160);
    GtkWidget* box = gtk_dialog_get_content_area(GTK_DIALOG(dlg));
    gtk_container_set_border_width(GTK_CONTAINER(box), 10);
    GtkWidget* entry = gtk_entry_new();
    gtk_entry_set_placeholder_text(GTK_ENTRY(entry), "例如 120");
    GtkWidget* note = gtk_label_new("上限 240、每 6 分鐘 +1");
    gtk_label_set_line_wrap(GTK_LABEL(note), TRUE);
    gtk_label_set_max_width_chars(GTK_LABEL(note), 42);
    gtk_label_set_xalign(GTK_LABEL(note), 0);
    gtk_box_pack_start(GTK_BOX(box), entry, FALSE, FALSE, 6);
    gtk_box_pack_start(GTK_BOX(box), note, FALSE, FALSE, 6);
    gtk_widget_show_all(dlg);
    while (true) {
        int resp = gtk_dialog_run(GTK_DIALOG(dlg));
        if (resp != GTK_RESPONSE_ACCEPT) {
            gtk_widget_destroy(dlg);
            return;
        }
        auto check = app->pet.previewManualEnergy(gtk_entry_get_text(GTK_ENTRY(entry)), false);
        if (check.ok) {
            app->pet.applyManualEnergy(gtk_entry_get_text(GTK_ENTRY(entry)));
            gtk_widget_destroy(dlg);
            return;
        }
        gtk_label_set_text(GTK_LABEL(note), (check.error + " · " + check.assumption).c_str());
    }
}

struct HoYoLABForm {
    LinuxApp* app = nullptr;
    GtkWidget* uid = nullptr;
    GtkWidget* server = nullptr;
    bool userPicked = false;
    bool filling = false;
};

static void hoyolabSelectServer(HoYoLABForm* form, const std::string& code) {
    for (int i = 0; i < 4; i++) {
        if (code == kZZZServers[i].code) {
            form->filling = true;
            gtk_combo_box_set_active(GTK_COMBO_BOX(form->server), i);
            form->filling = false;
            return;
        }
    }
}

static std::string hoyolabComboServer(HoYoLABForm* form) {
    int idx = gtk_combo_box_get_active(GTK_COMBO_BOX(form->server));
    if (idx < 0 || idx >= 4) return "prod_gf_jp";
    return kZZZServers[idx].code;
}

static void onHoYoLABUidChanged(GtkEditable*, gpointer data) {
    auto* form = static_cast<HoYoLABForm*>(data);
    if (form->userPicked) return;
    std::string uid = gtk_entry_get_text(GTK_ENTRY(form->uid));
    auto suggested = zzzSuggestedServer(uid, hoyolabComboServer(form), false);
    hoyolabSelectServer(form, suggested);
}

static void onHoYoLABServerChanged(GtkComboBox*, gpointer data) {
    auto* form = static_cast<HoYoLABForm*>(data);
    if (!form->filling) form->userPicked = true;
}

static void unlinkHoYoLABFromUI(LinuxApp* app) {
    if (!app->pet.unlinkHoYoLAB()) {
        GtkWidget* err = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_WARNING, GTK_BUTTONS_OK,
            "%s", app->pet.hoyolabError.empty() ? "無法解除 HoYoLAB 連動。" : app->pet.hoyolabError.c_str());
        gtk_dialog_run(GTK_DIALOG(err));
        gtk_widget_destroy(err);
        return;
    }
    GtkWidget* ok = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_INFO, GTK_BUTTONS_OK,
                                           "已解除 HoYoLAB 連動，登入憑證已從 Secret Service 刪除。");
    gtk_dialog_run(GTK_DIALOG(ok));
    gtk_widget_destroy(ok);
}

static void promptHoYoLAB(LinuxApp* app) {
    GtkWidget* dlg = gtk_dialog_new_with_buttons(app->pet.hoyolabLinked ? "HoYoLAB 絕區零帳號連動" : "連動 HoYoLAB 即時電量",
                                                 nullptr, GTK_DIALOG_MODAL,
                                                 "儲存並連動", GTK_RESPONSE_ACCEPT, "取消", GTK_RESPONSE_CANCEL, nullptr);
    gtk_window_set_default_size(GTK_WINDOW(dlg), 440, 280);
    GtkWidget* box = gtk_dialog_get_content_area(GTK_DIALOG(dlg));
    gtk_container_set_border_width(GTK_CONTAINER(box), 10);
    GtkWidget* hint = gtk_label_new("這是非官方連動。會把 UID、伺服器與 ltuid_v2、ltoken_v2 送到 HoYoLAB。可改用手動電量估算。請勿輸入密碼。已存憑證不會填回此表單。");
    gtk_label_set_line_wrap(GTK_LABEL(hint), TRUE);
    gtk_label_set_xalign(GTK_LABEL(hint), 0);
    gtk_box_pack_start(GTK_BOX(box), hint, FALSE, FALSE, 4);
    GtkWidget* grid = gtk_grid_new();
    gtk_grid_set_row_spacing(GTK_GRID(grid), 6);
    gtk_grid_set_column_spacing(GTK_GRID(grid), 8);
    GtkWidget* uid = gtk_entry_new();
    gtk_entry_set_placeholder_text(GTK_ENTRY(uid), "遊戲內 UID，例如 15xxxxxxxx");
    if (!app->pet.hoyolabRole.empty()) gtk_entry_set_text(GTK_ENTRY(uid), app->pet.hoyolabRole.c_str());
    GtkWidget* server = gtk_combo_box_text_new();
    for (auto& s : kZZZServers)
        gtk_combo_box_text_append(GTK_COMBO_BOX_TEXT(server), s.code, zzzServerMenuTitle(s.code).c_str());
    GtkWidget* ltuid = gtk_entry_new();
    gtk_entry_set_placeholder_text(GTK_ENTRY(ltuid), "ltuid_v2");
    GtkWidget* ltoken = gtk_entry_new();
    gtk_entry_set_placeholder_text(GTK_ENTRY(ltoken), "ltoken_v2");
    gtk_entry_set_visibility(GTK_ENTRY(ltoken), FALSE);
    // Do not refill saved cookies into the form. The user pastes them again to change accounts.
    gtk_grid_attach(GTK_GRID(grid), gtk_label_new("UID"), 0, 0, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), uid, 1, 0, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), gtk_label_new("伺服器"), 0, 1, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), server, 1, 1, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), gtk_label_new("ltuid_v2"), 0, 2, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), ltuid, 1, 2, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), gtk_label_new("ltoken_v2"), 0, 3, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), ltoken, 1, 3, 1, 1);
    gtk_box_pack_start(GTK_BOX(box), grid, FALSE, FALSE, 4);
    GtkWidget* status = gtk_label_new(app->pet.hoyolabLinked ? ("目前 UID " + app->pet.maskedRole()).c_str() : " ");
    gtk_label_set_line_wrap(GTK_LABEL(status), TRUE);
    gtk_label_set_xalign(GTK_LABEL(status), 0);
    gtk_box_pack_start(GTK_BOX(box), status, FALSE, FALSE, 4);
    HoYoLABForm form{app, uid, server, app->pet.hoyolabLinked, true};
    hoyolabSelectServer(&form, zzzSavedServer(app->pet.hoyolabServer));
    form.filling = false;
    g_signal_connect(uid, "changed", G_CALLBACK(onHoYoLABUidChanged), &form);
    g_signal_connect(server, "changed", G_CALLBACK(onHoYoLABServerChanged), &form);
    gtk_widget_show_all(dlg);
    while (true) {
        int resp = gtk_dialog_run(GTK_DIALOG(dlg));
        if (resp != GTK_RESPONSE_ACCEPT) {
            gtk_widget_destroy(dlg);
            return;
        }
        std::string role = gtk_entry_get_text(GTK_ENTRY(uid));
        std::string id = gtk_entry_get_text(GTK_ENTRY(ltuid));
        std::string token = gtk_entry_get_text(GTK_ENTRY(ltoken));
        std::string code = zzzSavedServer(hoyolabComboServer(&form));
        bool digits = !role.empty();
        for (char c : role) if (c < '0' || c > '9') digits = false;
        std::string parsedUid, parsedToken;
        if (!digits || !hoyolabCredentials(id, token, parsedUid, parsedToken)) {
            gtk_label_set_text(GTK_LABEL(status), "請填寫數字 UID、ltuid_v2 與 ltoken_v2。");
            continue;
        }
        app->pet.linkHoYoLAB(role, code, id, token);
        if (!app->pet.hoyolabLinked) {
            gtk_label_set_text(GTK_LABEL(status), "無法寫入 Secret Service，請確認密鑰庫可用。");
            continue;
        }
        gtk_widget_destroy(dlg);
        return;
    }
}

static void buildMenu(LinuxApp* app) { rebuildMenu(app); }

static void showSettings(LinuxApp* app) {
    GtkWidget* win = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_title(GTK_WINDOW(win), "德蕾琪娜 3D 設定");
    gtk_window_set_default_size(GTK_WINDOW(win), 420, 380);
    GtkWidget* notebook = gtk_notebook_new();
    gtk_container_add(GTK_CONTAINER(win), notebook);
    auto page = [&](const char* title) {
        GtkWidget* box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 6);
        gtk_container_set_border_width(GTK_CONTAINER(box), 12);
        gtk_notebook_append_page(GTK_NOTEBOOK(notebook), box, gtk_label_new(title));
        return box;
    };
    auto check = [&](GtkWidget* box, const char* title, bool on, GCallback cb) {
        GtkWidget* b = gtk_check_button_new_with_label(title);
        gtk_toggle_button_set_active(GTK_TOGGLE_BUTTON(b), on);
        g_signal_connect(b, "toggled", cb, app);
        gtk_box_pack_start(GTK_BOX(box), b, FALSE, FALSE, 0);
    };
    GtkWidget* general = page("一般");
    gtk_box_pack_start(GTK_BOX(general), gtk_label_new("快捷鍵預設未指定，可在此設定或清除。"), FALSE, FALSE, 0);
    GtkWidget* passBtn = gtk_button_new_with_label("設定穿透快捷鍵…");
    g_signal_connect(passBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { captureHotkey(static_cast<LinuxApp*>(d), true); }), app);
    gtk_box_pack_start(GTK_BOX(general), passBtn, FALSE, FALSE, 0);
    GtkWidget* hideBtn = gtk_button_new_with_label("設定收起快捷鍵…");
    g_signal_connect(hideBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { captureHotkey(static_cast<LinuxApp*>(d), false); }), app);
    gtk_box_pack_start(GTK_BOX(general), hideBtn, FALSE, FALSE, 0);
    GtkWidget* clearBtn = gtk_button_new_with_label("清除快捷鍵");
    g_signal_connect(clearBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.passHotkey = {};
        app->pet.hideHotkey = {};
        app->pet.savePrefs();
        registerHotkeys(app);
    }), app);
    gtk_box_pack_start(GTK_BOX(general), clearBtn, FALSE, FALSE, 0);
    GtkWidget* replay = gtk_button_new_with_label("重播操作提示");
    g_signal_connect(replay, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.seenIntro = false;
        app->pet.introAt = 0;
        app->pet.maybeShowIntro(app->pet.host->uptime());
    }), app);
    gtk_box_pack_start(GTK_BOX(general), replay, FALSE, FALSE, 0);
    GtkWidget* appear = page("外觀");
    GtkWidget* size = gtk_spin_button_new_with_range(108, 216, 1);
    gtk_spin_button_set_value(GTK_SPIN_BUTTON(size), app->pet.widthPt);
    g_signal_connect(size, "value-changed", G_CALLBACK(+[](GtkSpinButton* s, gpointer d) {
        static_cast<LinuxApp*>(d)->pet.setWidth(gtk_spin_button_get_value_as_int(s));
    }), app);
    gtk_box_pack_start(GTK_BOX(appear), size, FALSE, FALSE, 0);
    check(appear, "浮動工具列", app->pet.hoverChrome, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.hoverChrome = gtk_toggle_button_get_active(b);
        app->pet.savePrefs();
    }));
    check(appear, "減少動態效果", app->pet.reduceMotion, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.reduceMotion = gtk_toggle_button_get_active(b);
        app->pet.queuedAction.reset();
        app->pet.savePrefs();
    }));
    GtkWidget* behavior = page("行為");
    auto lifeNote = Product::lifeAnnotation({app->pet.lifeEnabled, app->pet.lowPower(), app->pet.quiet()});
    check(behavior, "自主動作", app->pet.lifeEnabled, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.lifeEnabled = gtk_toggle_button_get_active(b);
        app->pet.savePrefs();
    }));
    if (!lifeNote.empty()) gtk_box_pack_start(GTK_BOX(behavior), gtk_label_new(lifeNote.c_str()), FALSE, FALSE, 0);
    check(behavior, "靠近游標", app->pet.approachCursor, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.approachCursor = gtk_toggle_button_get_active(b);
        app->pet.exploreEnabled = app->pet.approachCursor || app->pet.seekSill;
        app->pet.savePrefs();
    }));
    check(behavior, "自己找窗沿", app->pet.seekSill, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.seekSill = gtk_toggle_button_get_active(b);
        app->pet.exploreEnabled = app->pet.approachCursor || app->pet.seekSill;
        app->pet.savePrefs();
    }));
    check(behavior, "觸摸分區與輕撫", app->pet.strokesEnabled, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.strokesEnabled = gtk_toggle_button_get_active(b);
        app->pet.savePrefs();
    }));
    check(behavior, "眼神注視", app->pet.responsive, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.responsive = gtk_toggle_button_get_active(b);
        app->pet.savePrefs();
    }));
    check(behavior, "安靜模式", app->pet.mode == CompanionMode::Quiet, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        static_cast<LinuxApp*>(d)->pet.setMode(gtk_toggle_button_get_active(b) ? CompanionMode::Quiet : CompanionMode::Free);
    }));
    GtkWidget* desktop = page("桌面");
    check(desktop, "永遠置頂", app->pet.pinned, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        bool want = gtk_toggle_button_get_active(b);
        if (want != app->pet.pinned) app->pet.togglePinned();
        if (app->panel) gtk_window_set_keep_above(GTK_WINDOW(app->panel), app->pet.pinned);
    }));
    GtkWidget* remind = page("提醒");
    GtkWidget* rest = gtk_button_new_with_label("25 分鐘後提醒休息");
    g_signal_connect(rest, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { requestReminder(static_cast<LinuxApp*>(d), "rest", 25); }), app);
    gtk_box_pack_start(GTK_BOX(remind), rest, FALSE, FALSE, 0);
    GtkWidget* water = gtk_button_new_with_label("45 分鐘後提醒喝水");
    g_signal_connect(water, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { requestReminder(static_cast<LinuxApp*>(d), "water", 45); }), app);
    gtk_box_pack_start(GTK_BOX(remind), water, FALSE, FALSE, 0);
    GtkWidget* energyBtn = gtk_button_new_with_label("手動輸入目前電量…");
    g_signal_connect(energyBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { promptManualEnergy(static_cast<LinuxApp*>(d)); }), app);
    gtk_box_pack_start(GTK_BOX(remind), energyBtn, FALSE, FALSE, 0);
    GtkWidget* hoyoBtn = gtk_button_new_with_label(app->pet.hoyolabLinked ? "更改 HoYoLAB 連動…" : "連動 HoYoLAB 即時電量…");
    g_signal_connect(hoyoBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { promptHoYoLAB(static_cast<LinuxApp*>(d)); }), app);
    gtk_box_pack_start(GTK_BOX(remind), hoyoBtn, FALSE, FALSE, 0);
    if (app->pet.hoyolabLinked) {
        GtkWidget* unlinkBtn = gtk_button_new_with_label("解除 HoYoLAB 連動");
        g_signal_connect(unlinkBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { unlinkHoYoLABFromUI(static_cast<LinuxApp*>(d)); }), app);
        gtk_box_pack_start(GTK_BOX(remind), unlinkBtn, FALSE, FALSE, 0);
        gtk_box_pack_start(GTK_BOX(remind), gtk_label_new(("UID " + app->pet.maskedRole() + " · " + zzzServerTitle(app->pet.hoyolabServer)).c_str()), FALSE, FALSE, 0);
        gtk_box_pack_start(GTK_BOX(remind), gtk_label_new(app->pet.hoyolabStatus(false).c_str()), FALSE, FALSE, 0);
    }
    if (!app->pet.reminderStatus().empty()) gtk_box_pack_start(GTK_BOX(remind), gtk_label_new(app->pet.reminderStatus().c_str()), FALSE, FALSE, 0);
    GtkWidget* support = page("支援");
    gtk_box_pack_start(GTK_BOX(support), gtk_label_new(Product::bundledVersionLabel().c_str()), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(support), gtk_label_new("偏好存在本機設定檔。HoYoLAB 憑證存在 Secret Service。"), FALSE, FALSE, 0);
    GtkWidget* packBtn = gtk_button_new_with_label("選擇影格包…");
    g_signal_connect(packBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        GtkWidget* chooser = gtk_file_chooser_dialog_new("選擇影格包資料夾", nullptr, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
                                                         "取消", GTK_RESPONSE_CANCEL, "選擇", GTK_RESPONSE_ACCEPT, nullptr);
        if (gtk_dialog_run(GTK_DIALOG(chooser)) == GTK_RESPONSE_ACCEPT) {
            char* folder = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(chooser));
            if (folder) {
                if (!app->pet.tryExternalPack(folder, findExtras(folder))) {
                    GtkWidget* err = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_ERROR, GTK_BUTTONS_NONE,
                        "%s", Polish::packFallbackMessage(app->pet.packError).c_str());
                    gtk_dialog_add_button(GTK_DIALOG(err), "回到內建素材", GTK_RESPONSE_ACCEPT);
                    gtk_dialog_add_button(GTK_DIALOG(err), "關閉", GTK_RESPONSE_CANCEL);
                    if (gtk_dialog_run(GTK_DIALOG(err)) == GTK_RESPONSE_ACCEPT) app->pet.restoreBuiltinPack();
                    gtk_widget_destroy(err);
                }
                g_free(folder);
            }
        }
        gtk_widget_destroy(chooser);
    }), app);
    gtk_box_pack_start(GTK_BOX(support), packBtn, FALSE, FALSE, 0);
    GtkWidget* builtinBtn = gtk_button_new_with_label("回到內建素材");
    g_signal_connect(builtinBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.restoreBuiltinPack(); }), app);
    gtk_box_pack_start(GTK_BOX(support), builtinBtn, FALSE, FALSE, 0);
    GtkWidget* reset = gtk_button_new_with_label("重設為預設值…");
    g_signal_connect(reset, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        GtkWidget* dlg = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_QUESTION, GTK_BUTTONS_OK_CANCEL, "%s", Product::resetConfirmationText().c_str());
        if (gtk_dialog_run(GTK_DIALOG(dlg)) == GTK_RESPONSE_OK) app->pet.resetToDefaults();
        gtk_widget_destroy(dlg);
    }), app);
    gtk_box_pack_start(GTK_BOX(support), reset, FALSE, FALSE, 0);
    gtk_widget_show_all(win);
}

static int gGrabErrors = 0;
static int grabErrorHandler(Display*, XErrorEvent*) {
    gGrabErrors += 1;
    return 0;
}

static unsigned linuxModsFromState(unsigned state) {
    unsigned mods = 0;
    if (state & Mod1Mask) mods |= Safety::LinuxAlt;
    if (state & Mod4Mask) mods |= Safety::LinuxSuper;
    if (state & ShiftMask) mods |= Safety::LinuxShift;
    if (state & ControlMask) mods |= Safety::LinuxControl;
    return mods;
}

static unsigned xMods(unsigned mods) {
    unsigned out = 0;
    if (mods & Safety::LinuxAlt) out |= Mod1Mask;
    if (mods & Safety::LinuxSuper) out |= Mod4Mask;
    if (mods & Safety::LinuxShift) out |= ShiftMask;
    if (mods & Safety::LinuxControl) out |= ControlMask;
    return out;
}

static void ungrabHotkeys(LinuxApp* app) {
    if (!app->dpy) return;
    Window root = DefaultRootWindow(app->dpy);
    unsigned extras[] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};
    auto drop = [&](const Safety::HotkeyChord& chord) {
        if (!chord.assigned || !chord.key) return;
        KeySym sym = chord.key;
        int code = XKeysymToKeycode(app->dpy, sym);
        if (!code) return;
        unsigned base = xMods(chord.modifiers);
        for (auto extra : extras) XUngrabKey(app->dpy, code, base | extra, root);
    };
    drop(app->pet.passHotkey);
    drop(app->pet.hideHotkey);
    app->passHotkeyLive = false;
    app->hideHotkeyLive = false;
}

static bool grabOne(LinuxApp* app, const Safety::HotkeyChord& chord, std::string& error) {
    if (!chord.assigned || !chord.key) return false;
    if (Safety::conflictsWithSystem(Safety::Platform::Linux, chord.key, chord.modifiers)) {
        error = "這個組合與系統快捷鍵衝突，未註冊。";
        return false;
    }
    int code = XKeysymToKeycode(app->dpy, chord.key);
    if (!code) {
        error = "無法辨識這個按鍵。";
        return false;
    }
    Window root = DefaultRootWindow(app->dpy);
    unsigned extras[] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};
    XSync(app->dpy, False);
    gGrabErrors = 0;
    auto old = XSetErrorHandler(grabErrorHandler);
    unsigned base = xMods(chord.modifiers);
    for (auto extra : extras) XGrabKey(app->dpy, code, base | extra, root, True, GrabModeAsync, GrabModeAsync);
    XSync(app->dpy, False);
    XSetErrorHandler(old);
    if (gGrabErrors) {
        error = "快捷鍵註冊失敗，可能已被其他程式占用。";
        unsigned extras2[] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};
        for (auto extra : extras2) XUngrabKey(app->dpy, code, base | extra, root);
        return false;
    }
    error.clear();
    return true;
}

static void registerHotkeys(LinuxApp* app) {
    ungrabHotkeys(app);
    std::string passErr, hideErr;
    bool passOK = grabOne(app, app->pet.passHotkey, passErr);
    bool hideOK = grabOne(app, app->pet.hideHotkey, hideErr);
    app->passHotkeyLive = passOK;
    app->hideHotkeyLive = hideOK;
    app->pet.applyHotkeyRegistration(passOK, hideOK, passErr, hideErr);
    app->hotkeyError.clear();
    if (app->pet.passHotkey.assigned && !passOK) app->hotkeyError += "穿透快捷鍵：" + passErr + " ";
    if (app->pet.hideHotkey.assigned && !hideOK) app->hotkeyError += "收起快捷鍵：" + hideErr;
}

static GdkFilterReturn hotkeyFilter(GdkXEvent* xevent, GdkEvent*, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    XEvent* e = static_cast<XEvent*>(xevent);
    if (e->type == KeyPress) {
        KeySym ks = XLookupKeysym(&e->xkey, 0);
        unsigned mods = linuxModsFromState(e->xkey.state);
        unsigned key = unsigned(ks);
        if (ks >= XK_a && ks <= XK_z) key = unsigned(ks - 32);
        if (app->passHotkeyLive && app->pet.passHotkey.assigned && key == Safety::asciiUpper(app->pet.passHotkey.key) &&
            mods == app->pet.passHotkey.modifiers)
            app->pet.togglePass();
        if (app->hideHotkeyLive && app->pet.hideHotkey.assigned && key == Safety::asciiUpper(app->pet.hideHotkey.key) &&
            mods == app->pet.hideHotkey.modifiers)
            app->pet.toggleHide();
    }
    return GDK_FILTER_CONTINUE;
}

static void showRecovery(LinuxApp* app) {
    std::string text = app->pet.recoverySummary();
    if (!app->hotkeyError.empty()) text += "\n" + app->hotkeyError;
    GtkWidget* dlg = gtk_dialog_new_with_buttons("德蕾琪娜 3D · 恢復控制", nullptr, GTK_DIALOG_MODAL,
                                                 "顯示角色", 1, "恢復互動", 2, "查看生效規則", 3, "結束", 4, "關閉", 5, nullptr);
    GtkWidget* label = gtk_label_new(text.c_str());
    gtk_label_set_line_wrap(GTK_LABEL(label), TRUE);
    gtk_container_add(GTK_CONTAINER(gtk_dialog_get_content_area(GTK_DIALOG(dlg))), label);
    gtk_widget_show_all(dlg);
    int resp = gtk_dialog_run(GTK_DIALOG(dlg));
    gtk_widget_destroy(dlg);
    if (resp == 1 && !app->pet.recoverShowCharacter()) showRecovery(app);
    else if (resp == 2 && !app->pet.recoverInteraction()) showRecovery(app);
    else if (resp == 3) {
        GtkWidget* rules = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_INFO, GTK_BUTTONS_OK, "%s", app->pet.recoverySummary().c_str());
        gtk_dialog_run(GTK_DIALOG(rules));
        gtk_widget_destroy(rules);
    } else if (resp == 4) gtk_main_quit();
}

static gboolean onRecoverIO(GIOChannel*, GIOCondition, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    if (app->recoverFd >= 0) {
        char buf[32];
        while (recv(app->recoverFd, buf, sizeof buf, MSG_DONTWAIT) > 0) {}
    }
    showRecovery(app);
    return TRUE;
}

static std::string recoverSocketPath() {
    return std::string(getenv("XDG_RUNTIME_DIR") ? getenv("XDG_RUNTIME_DIR") : "/tmp") + "/dereqina-pet.recover";
}

static void notifyRunningInstance() {
    int fd = socket(AF_UNIX, SOCK_DGRAM, 0);
    if (fd < 0) return;
    sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    std::string path = recoverSocketPath();
    std::snprintf(addr.sun_path, sizeof addr.sun_path, "%s", path.c_str());
    sendto(fd, "recover", 7, 0, reinterpret_cast<sockaddr*>(&addr), sizeof addr);
    close(fd);
}

struct HotkeyCapture { LinuxApp* app; bool pass; bool done = false; };

static gboolean onCaptureKey(GtkWidget* w, GdkEventKey* e, gpointer data) {
    auto* cap = static_cast<HotkeyCapture*>(data);
    if (e->keyval == GDK_KEY_Escape) { gtk_dialog_response(GTK_DIALOG(w), GTK_RESPONSE_CANCEL); return TRUE; }
    guint key = e->keyval;
    if (key >= GDK_KEY_a && key <= GDK_KEY_z) key -= 32;
    if (key < 32 || key > 126) return TRUE;
    unsigned mods = 0;
    if (e->state & GDK_MOD1_MASK) mods |= Safety::LinuxAlt;
    if (e->state & GDK_MOD4_MASK) mods |= Safety::LinuxSuper;
    if (e->state & GDK_SHIFT_MASK) mods |= Safety::LinuxShift;
    if (e->state & GDK_CONTROL_MASK) mods |= Safety::LinuxControl;
    if (!mods) return TRUE;
    Safety::HotkeyChord chord{true, unsigned(key), mods, false, Safety::conflictsWithSystem(Safety::Platform::Linux, key, mods),
                              Safety::linuxLabel(key, mods)};
    if (cap->pass) cap->app->pet.passHotkey = chord;
    else cap->app->pet.hideHotkey = chord;
    cap->done = true;
    gtk_dialog_response(GTK_DIALOG(w), GTK_RESPONSE_OK);
    return TRUE;
}

static bool captureHotkey(LinuxApp* app, bool pass) {
    GtkWidget* dlg = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_INFO, GTK_BUTTONS_CANCEL,
                                            "請按下新的快捷鍵（需包含修飾鍵），或取消。");
    gtk_widget_add_events(dlg, GDK_KEY_PRESS_MASK);
    HotkeyCapture cap{app, pass, false};
    g_signal_connect(dlg, "key-press-event", G_CALLBACK(onCaptureKey), &cap);
    gtk_dialog_run(GTK_DIALOG(dlg));
    gtk_widget_destroy(dlg);
    if (!cap.done) return false;
    cap.app->pet.savePrefs();
    registerHotkeys(cap.app);
    if (!cap.app->hotkeyError.empty()) {
        GtkWidget* err = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_WARNING, GTK_BUTTONS_OK, "%s", cap.app->hotkeyError.c_str());
        gtk_dialog_run(GTK_DIALOG(err));
        gtk_widget_destroy(err);
    }
    return true;
}

int main(int argc, char** argv) {
    std::string packOverride, extrasOverride;
    bool selfTest = false, checkMasks = false;
    double quitAfter = 0;
    std::string verify;
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        if (a == "--self-test") selfTest = true;
        else if (a == "--check-masks") checkMasks = true;
        else if (a == "--version") { std::printf("dereqina-pet %s (Linux)\n", DEREQINA_VERSION); return 0; }
        else if (a == "--pack" && i + 1 < argc) packOverride = argv[++i];
        else if (a == "--extras" && i + 1 < argc) extrasOverride = argv[++i];
        else if (a == "--quit-after" && i + 1 < argc) quitAfter = std::atof(argv[++i]);
        else if (a == "--verify" && i + 1 < argc) verify = argv[++i];
        else if (a == "--verify-seconds" && i + 1 < argc) ++i;
    }
    std::string pack = findPack(packOverride);
    std::string extras = extrasOverride.empty() ? findExtras(pack) : extrasOverride;
    if (selfTest || checkMasks) {
        Companion pet;
        if (!pet.loadPack(pack, extras)) {
            std::fprintf(stderr, "ERROR: %s\n", pet.pack.error.c_str());
            return 1;
        }
        std::string report = pet.selfTest();
        if (report.rfind("ERROR:", 0) == 0) { std::fputs(report.c_str(), stderr); return 1; }
        std::fputs(report.c_str(), stdout);
        return 0;
    }

    gdk_set_allowed_backends("x11");
    gtk_init(&argc, &argv);
    curl_global_init(CURL_GLOBAL_DEFAULT);

    std::string lockPath = std::string(getenv("XDG_RUNTIME_DIR") ? getenv("XDG_RUNTIME_DIR") : "/tmp") + "/dereqina-pet.lock";
    int lockfd = open(lockPath.c_str(), O_CREAT | O_RDWR, 0644);
    if (lockfd >= 0 && flock(lockfd, LOCK_EX | LOCK_NB) != 0) {
        notifyRunningInstance();
        return 0;
    }

    LinuxApp app;
    LinuxHost host;
    host.app = &app;
    app.host = &host;
    app.pet.host = &host;
    app.dpy = gdk_x11_get_default_xdisplay();
    app.rootH = DisplayHeight(app.dpy, DefaultScreen(app.dpy));
    app.scan.init(app.dpy);
    app.quitAfter = quitAfter;
    app.start = mono();
    if (!verify.empty()) app.audit = std::fopen(verify.c_str(), "w");

    if (!app.pet.loadPack(pack, extras)) {
        std::fprintf(stderr, "ERROR: %s\n", app.pet.pack.error.c_str());
        return 1;
    }
    app.pet.platform = Safety::Platform::Linux;
    app.pet.loadPrefs(configDir() + "/settings.json");
    app.pet.loadDialoguePreferences();
    if (app.pet.packFallbackNotice) {
        GtkWidget* err = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_WARNING, GTK_BUTTONS_NONE,
            "%s", Polish::packFallbackMessage(app.pet.packError).c_str());
        gtk_dialog_add_button(GTK_DIALOG(err), "回到內建素材", GTK_RESPONSE_ACCEPT);
        gtk_dialog_run(GTK_DIALOG(err));
        gtk_widget_destroy(err);
        app.pet.restoreBuiltinPack();
    }
    app.pet.start(mono());

    app.panel = makePopup("德蕾琪娜 3D", int(app.pet.panelW()), int(app.pet.panelH()));
    gtk_widget_add_events(app.panel, GDK_BUTTON_PRESS_MASK | GDK_BUTTON_RELEASE_MASK | GDK_POINTER_MOTION_MASK);
    g_signal_connect(app.panel, "draw", G_CALLBACK(onDraw), &app);
    g_signal_connect(app.panel, "button-press-event", G_CALLBACK(onButton), &app);
    g_signal_connect(app.panel, "button-release-event", G_CALLBACK(onButton), &app);
    g_signal_connect(app.panel, "motion-notify-event", G_CALLBACK(onMotion), &app);
    gtk_widget_show(app.panel);
    host.place(app.pet.position);

    app.hover = makePopup("德蕾琪娜工具列", Product::kHoverBarWidth, Product::kHoverBarHeight);
    gtk_widget_add_events(app.hover, GDK_BUTTON_PRESS_MASK | GDK_BUTTON_RELEASE_MASK);
    g_signal_connect(app.hover, "draw", G_CALLBACK(onHoverDraw), &app);
    g_signal_connect(app.hover, "button-press-event", G_CALLBACK(onHoverButton), &app);
    g_signal_connect(app.hover, "button-release-event", G_CALLBACK(onHoverButton), &app);

    app.hint = makePopup("德蕾琪娜提示", 240, 30);
    gtk_widget_set_sensitive(app.hint, FALSE);
    g_signal_connect(app.hint, "draw", G_CALLBACK(onHintDraw), &app);

    app.tray = gtk_status_icon_new();
    gtk_status_icon_set_visible(app.tray, TRUE);
    buildMenu(&app);
    g_signal_connect(app.tray, "popup-menu", G_CALLBACK(+[](GtkStatusIcon*, guint button, guint time, gpointer data) {
        auto* app = static_cast<LinuxApp*>(data);
        rebuildMenu(app);
        gtk_menu_popup(GTK_MENU(app->menu), nullptr, nullptr, gtk_status_icon_position_menu, app->tray, button, time);
    }), &app);
    g_signal_connect(app.tray, "activate", G_CALLBACK(+[](GtkStatusIcon*, gpointer data) {
        auto* app = static_cast<LinuxApp*>(data);
        rebuildMenu(app);
        gtk_menu_popup(GTK_MENU(app->menu), nullptr, nullptr, gtk_status_icon_position_menu, app->tray, 0, gtk_get_current_event_time());
    }), &app);

    gdk_window_add_filter(nullptr, hotkeyFilter, &app);
    registerHotkeys(&app);
    if (app.pet.hotkeyUpgradeNotice || !app.hotkeyError.empty()) {
        std::string msg = app.pet.hotkeyUpgradeNotice
            ? "先前的預設快捷鍵可能與系統衝突，已改為未註冊。請從系統匣選單重新指定。"
            : app.hotkeyError;
        host.showHint(msg, "info", 6, false, 1);
        app.pet.hotkeyUpgradeNotice = false;
    }

    unlink(recoverSocketPath().c_str());
    app.recoverFd = socket(AF_UNIX, SOCK_DGRAM, 0);
    if (app.recoverFd >= 0) {
        sockaddr_un addr{};
        addr.sun_family = AF_UNIX;
        std::snprintf(addr.sun_path, sizeof addr.sun_path, "%s", recoverSocketPath().c_str());
        if (bind(app.recoverFd, reinterpret_cast<sockaddr*>(&addr), sizeof addr) == 0) {
            GIOChannel* ch = g_io_channel_unix_new(app.recoverFd);
            g_io_add_watch(ch, G_IO_IN, onRecoverIO, &app);
            g_io_channel_unref(ch);
        }
    }

    app.pet.refreshActivity();
    app.tickId = g_timeout_add(33, onTick, &app);
    app.scanId = g_timeout_add(1000, onScan, &app);
    gtk_main();
    if (app.tickId) g_source_remove(app.tickId);
    if (app.scanId) g_source_remove(app.scanId);
    ungrabHotkeys(&app);
    gdk_window_remove_filter(nullptr, hotkeyFilter, &app);
    if (app.hover) gtk_widget_hide(app.hover);
    if (app.hint) gtk_widget_hide(app.hint);
    if (app.panel) gtk_widget_hide(app.panel);
    if (app.tray) gtk_status_icon_set_visible(app.tray, FALSE);
    if (app.recoverFd >= 0) {
        close(app.recoverFd);
        app.recoverFd = -1;
    }
    unlink(recoverSocketPath().c_str());
    app.pet.savePrefs();
    if (app.audit) std::fclose(app.audit);
    if (lockfd >= 0) close(lockfd);
    return 0;
}
