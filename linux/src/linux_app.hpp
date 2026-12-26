#pragma once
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
#include <optional>
#include <string>
#include <thread>
#include <tuple>
#include <vector>
#include "../../shared/companion.hpp"
#include "../../shared/draw.hpp"
#include "../../shared/product.hpp"
#include "../../shared/safety.hpp"
#include "../../shared/version.hpp"
#include "x11scan.hpp"

inline double mono() {
    using clock = std::chrono::steady_clock;
    static auto t0 = clock::now();
    return std::chrono::duration<double>(clock::now() - t0).count();
}

inline std::string exeDir() {
    char buf[4096];
    ssize_t n = readlink("/proc/self/exe", buf, sizeof buf - 1);
    if (n <= 0) return ".";
    buf[n] = 0;
    std::string p(buf);
    auto i = p.find_last_of('/');
    return i == std::string::npos ? "." : p.substr(0, i);
}

PangoLayout* hintLayout(GtkWidget* widget, const std::string& text, bool dialogue);

inline bool existsDir(const std::string& p) {
    return g_file_test(p.c_str(), G_FILE_TEST_IS_DIR);
}

inline std::string findPack(const std::string& overridePack) {
    if (!overridePack.empty()) return overridePack;
    std::string exe = exeDir();
    std::vector<std::string> cands = {
        exe + "/pack", exe + "/Resources/pack", exe + "/../macos/pack",
        exe + "/../../macos/pack", std::string("macos/pack"), std::string("../macos/pack")};
    if (const char* env = getenv("DEREQINA_PACK")) cands.insert(cands.begin(), env);
    for (auto& c : cands) if (existsDir(c) && g_file_test((c + "/manifest.json").c_str(), G_FILE_TEST_EXISTS)) return c;
    return exe + "/../macos/pack";
}

inline std::string findExtras(const std::string& pack) {
    auto slash = pack.find_last_of('/');
    std::string parent = slash == std::string::npos ? "." : pack.substr(0, slash);
    std::vector<std::string> cands = {parent + "/Extras", exeDir() + "/Extras", exeDir() + "/../macos/Extras", "../macos/Extras"};
    for (auto& c : cands) if (existsDir(c)) return c;
    return parent + "/Extras";
}

inline std::string configDir() {
    const char* xdg = getenv("XDG_CONFIG_HOME");
    std::string base = xdg && *xdg ? xdg : std::string(getenv("HOME") ? getenv("HOME") : ".") + "/.config";
    std::string dir = base + "/dereqina-pet";
    g_mkdir_with_parents(dir.c_str(), 0755);
    return dir;
}

inline std::string packsDir() {
    const char* xdg = getenv("XDG_DATA_HOME");
    std::string base = xdg && *xdg ? xdg : std::string(getenv("HOME") ? getenv("HOME") : ".") + "/.local/share";
    std::string dir = base + "/dereqina-pet/packs";
    g_mkdir_with_parents(dir.c_str(), 0755);
    return dir;
}

inline const SecretSchema kSchema = {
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
    bool dialogueFont = false;
    bool hintBattery = false;
    double hintFrac = 1;
    guint tickId = 0, scanId = 0;
    int recoverFd = -1;
    bool passHotkeyLive = false, hideHotkeyLive = false;
    std::string hotkeyError;
    std::vector<PackListing> menuPacks;
    guint packTimer = 0;
    ~LinuxApp() { if (packTimer) g_source_remove(packTimer); }
    void watchPack() {
        if (packTimer) return;
        packTimer = g_timeout_add(33, +[](gpointer data) -> gboolean {
            auto* app = static_cast<LinuxApp*>(data);
            app->pet.pollPack();
            if (app->pet.packWorker.valid()) return G_SOURCE_CONTINUE;
            app->packTimer = 0;
            if (app->pet.manualPackPending) {
                app->pet.manualPackPending = false;
                if (!app->pet.packError.empty()) {
                    GtkWidget* err = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_ERROR,
                        GTK_BUTTONS_NONE, "%s", Polish::packFallbackMessage(app->pet.packError).c_str());
                    gtk_dialog_add_button(GTK_DIALOG(err), "回到內建素材", GTK_RESPONSE_ACCEPT);
                    gtk_dialog_add_button(GTK_DIALOG(err), "關閉", GTK_RESPONSE_CANCEL);
                    if (gtk_dialog_run(GTK_DIALOG(err)) == GTK_RESPONSE_ACCEPT) app->selectBuiltin();
                    gtk_widget_destroy(err);
                }
            }
            return G_SOURCE_REMOVE;
        }, this);
    }
    void selectPack(const PackListing& item) {
        pet.requestPack(item);
        watchPack();
    }
    void selectBuiltin() { selectPack(pet.builtinListing()); }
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
        showHint(text, notice ? "dialogueNotice" : "dialogue", notice ? 6 : 3.2, false, 1);
        (void)battery;
        return app->talking;
    }
    void showHint(const std::string& text, const std::string& glyph, double seconds, bool battery, double frac) override {
        if (!app->hint) return;
        PangoLayout* layout = hintLayout(app->hint, text, glyph == "dialogue");
        int pixels = 0;
        pango_layout_get_pixel_size(layout, &pixels, nullptr);
        g_object_unref(layout);
        int width = std::max(100, pixels + (battery ? 44 : 26));
        app->talking = glyph == "dialogue" || glyph == "dialogueNotice";
        if (app->talking) {
            auto box = Rules::bubble(app->pet.position, app->pet.screen.visible, width, 30);
            if (!box) { app->talking = false; return; }
            gtk_window_move(GTK_WINDOW(app->hint), int(box->x), int(app->rootH - box->maxY()));
        }
        app->hintUntil = mono() + seconds;
        app->hintWidth = width;
        gtk_window_resize(GTK_WINDOW(app->hint), width, 30);
        app->dialogueFont = glyph == "dialogue";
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
    std::string packsDir() override { return ::packsDir(); }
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

void canvasToSurface(const Canvas& c, cairo_surface_t*& surf);
gboolean onDraw(GtkWidget*, cairo_t* cr, gpointer data);
gboolean onHoverDraw(GtkWidget*, cairo_t* cr, gpointer data);
gboolean onHintDraw(GtkWidget* w, cairo_t* cr, gpointer data);
void placeChrome(LinuxApp* app);
gboolean onTick(gpointer data);
gboolean onScan(gpointer data);
gboolean onButton(GtkWidget*, GdkEventButton* e, gpointer data);
gboolean onMotion(GtkWidget*, GdkEventMotion* e, gpointer data);
gboolean onHoverButton(GtkWidget*, GdkEventButton* e, gpointer data);
GtkWidget* makePopup(const char* title, int w, int h);
void rebuildMenu(LinuxApp* app);
void requestReminder(LinuxApp* app, const std::string& kind, double minutes);
void promptManualEnergy(LinuxApp* app);
void promptHoYoLAB(LinuxApp* app);
void unlinkHoYoLABFromUI(LinuxApp* app);
void showSettings(LinuxApp* app);
void buildMenu(LinuxApp* app);
void registerHotkeys(LinuxApp* app);
bool captureHotkey(LinuxApp* app, bool pass);
void ungrabHotkeys(LinuxApp* app);
GdkFilterReturn hotkeyFilter(GdkXEvent* xevent, GdkEvent*, gpointer data);
void showRecovery(LinuxApp* app);
gboolean onRecoverIO(GIOChannel*, GIOCondition, gpointer data);
std::string recoverSocketPath();
void notifyRunningInstance();
