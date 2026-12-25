// 德蕾琪娜 3D 0.7.7 — Windows x64（Win32 分層視窗、系統匣、認證管理員、WinHTTP）
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#ifndef UNICODE
#define UNICODE
#endif
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <windowsx.h>
#include <shellapi.h>
#include <shlobj.h>
#include <commdlg.h>
#include <wincred.h>
#include <winhttp.h>
#include <dwmapi.h>
#include <shellscalingapi.h>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <map>
#include <string>
#include <thread>
#include <vector>
#include "../../shared/companion.hpp"
#include "../../shared/draw.hpp"
#include "../../shared/product.hpp"
#include "../../shared/safety.hpp"
#include "../../shared/version.hpp"
#include "win_decide.hpp"

#pragma comment(lib, "winhttp.lib")
#pragma comment(lib, "credui.lib")

static std::wstring W(const std::string& s) {
    if (s.empty()) return L"";
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), nullptr, 0);
    std::wstring w(n, 0);
    MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), &w[0], n);
    return w;
}
static std::string U(const std::wstring& w) {
    if (w.empty()) return "";
    int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), int(w.size()), nullptr, 0, nullptr, nullptr);
    std::string s(n, 0);
    WideCharToMultiByte(CP_UTF8, 0, w.data(), int(w.size()), &s[0], n, nullptr, nullptr);
    return s;
}

static double mono() {
    using clock = std::chrono::steady_clock;
    static auto t0 = clock::now();
    return std::chrono::duration<double>(clock::now() - t0).count();
}

static std::wstring exeDir() {
    wchar_t buf[MAX_PATH];
    GetModuleFileNameW(nullptr, buf, MAX_PATH);
    std::wstring p(buf);
    auto i = p.find_last_of(L"\\/");
    return i == std::wstring::npos ? L"." : p.substr(0, i);
}

static bool dirExists(const std::wstring& p) {
    DWORD a = GetFileAttributesW(p.c_str());
    return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY);
}

struct WinApp;
struct WinHost : Host {
    WinApp* app = nullptr;
    double uptime() override;
    double unixNow() override;
    Pt cursor() override;
    int buttons() override;
    std::vector<ScreenInfo> screens() override;
    std::vector<ActivityWindow> windows() override;
    std::optional<int> frontPid() override;
    bool frontIsSystem() override;
    bool classifyGame(const ActivityWindow& w) override;
    bool onBattery() override;
    void place(Rect frame) override;
    void setVisible(bool visible) override;
    void setPassThrough(bool pass) override;
    void requestRedraw() override;
    void showHint(const std::string& text, const std::string& glyph, double seconds, bool battery, double frac) override;
    double doubleClickInterval() const override { return GetDoubleClickTime() / 1000.0; }
    bool showDialogue(const std::string& text, bool notice, bool battery) override;
    void announcePass(bool passing) override;
    void syncChrome() override;
    std::string configDir() override;
    bool secretRead(const std::string& account, std::string& value) override;
    bool secretWrite(const std::string& account, const std::string& value) override;
    bool secretDelete(const std::string& account, std::string& error) override;
    void hideChrome() override;
    void httpGetNote(const std::string& role, const std::string& server, const std::string& uid,
                     const std::string& token, std::function<void(bool, ZZZNote, std::string)> done) override;
};

struct Surface {
    HBITMAP dib = nullptr;
    HDC screen = nullptr;
    HDC mem = nullptr;
    void* bits = nullptr;
    int w = 0, h = 0;
    int x = 0, y = 0;
    bool placed = false;
    std::vector<uint8_t> pixels;
};

struct WinApp {
    WinHost host;
    Companion pet;
    HWND panel = nullptr, hover = nullptr, hint = nullptr, trayWnd = nullptr;
    Canvas canvas;
    Surface panelSurf, hoverSurf, hintSurf;
    std::vector<ActivityWindow> cachedWins;
    double winsAt = -1;
    NOTIFYICONDATAW nid{};
    bool pass = false;
    std::string hintText;
    double hintUntil = 0;
    bool hintCheck = false, talking = false;
    UINT trayMsg = WM_APP + 1;
    double quitAfter = 0, start = 0;
    HANDLE recoverEvent = nullptr;
    HANDLE mutex = nullptr;
    bool passHotkeyLive = false, hideHotkeyLive = false;
    std::string hotkeyError;
};

static WinApp* gApp = nullptr;
static const UINT WM_TRAY = WM_APP + 1;
static const UINT WM_NOTE = WM_APP + 2;
static const UINT WM_RECOVER = WM_APP + 3;
static const int HOT_PASS = 1, HOT_HIDE = 2;

double WinHost::uptime() { return mono(); }
double WinHost::unixNow() { return double(time(nullptr)); }
Pt WinHost::cursor() {
    POINT p; GetCursorPos(&p);
    int sh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    int sy = GetSystemMetrics(SM_YVIRTUALSCREEN);
    return {double(p.x), desktopYUp(sy, sh, p.y)};
}
int WinHost::buttons() { return (GetAsyncKeyState(VK_LBUTTON) & 0x8000) ? 1 : 0; }

static BOOL CALLBACK monitorEnum(HMONITOR mon, HDC, LPRECT, LPARAM lp) {
    auto* out = reinterpret_cast<std::vector<ScreenInfo>*>(lp);
    MONITORINFOEXW mi{}; mi.cbSize = sizeof mi;
    GetMonitorInfoW(mon, &mi);
    int virtH = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    int virtY = GetSystemMetrics(SM_YVIRTUALSCREEN);
    ScreenInfo s;
    s.key = U(mi.szDevice);
    s.name = s.key;
    auto conv = [&](RECT r) {
        return Rect{double(r.left), desktopYUp(virtY, virtH, r.bottom), double(r.right - r.left), double(r.bottom - r.top)};
    };
    s.frame = conv(mi.rcMonitor);
    s.visible = conv(mi.rcWork);
    UINT dpiX = 96, dpiY = 96;
    if (GetDpiForMonitor(mon, MDT_EFFECTIVE_DPI, &dpiX, &dpiY) != S_OK || dpiX < 48) dpiX = 96;
    s.scale = double(dpiX) / 96.0;
    out->push_back(s);
    return TRUE;
}

std::vector<ScreenInfo> WinHost::screens() {
    std::vector<ScreenInfo> out;
    EnumDisplayMonitors(nullptr, nullptr, monitorEnum, reinterpret_cast<LPARAM>(&out));
    if (out.empty()) out.push_back(ScreenInfo{"0", "螢幕", {0, 0, 1920, 1080}, {0, 40, 1920, 1040}, 1});
    return out;
}

static bool looksLikeGame(const std::string& path, const std::string& title) {
    std::string p = path, t = title;
    for (auto& c : p) if (c >= 'A' && c <= 'Z') c = char(c - 'A' + 'a');
    for (auto& c : t) if (c >= 'A' && c <= 'Z') c = char(c - 'A' + 'a');
    return p.find("steamapps\\common") != std::string::npos || p.find("steamapps/common") != std::string::npos ||
           p.find("zenlesszonezero") != std::string::npos || p.find("league of legends") != std::string::npos ||
           t.find("絕區零") != std::string::npos || t.find("zenless") != std::string::npos;
}

static int frameExtended = 0, frameRect = 0;

static bool windowFrame(HWND hwnd, RECT& r) {
    RECT ext{};
    HRESULT hr = DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, &ext, sizeof(ext));
    if (SUCCEEDED(hr) && frameUsable(ext.right - ext.left, ext.bottom - ext.top)) {
        r = ext;
        frameExtended++;
        return true;
    }
    if (!GetWindowRect(hwnd, &r)) return false;
    if (!frameUsable(r.right - r.left, r.bottom - r.top)) return false;
    frameRect++;
    return true;
}

static BOOL CALLBACK enumWins(HWND hwnd, LPARAM lp) {
    auto* pack = reinterpret_cast<std::pair<std::vector<ActivityWindow>*, std::map<DWORD, std::string>>*>(lp);
    auto* out = pack->first;
    if (!IsWindowVisible(hwnd) || hwnd == gApp->panel || hwnd == gApp->hover || hwnd == gApp->hint) return TRUE;
    RECT r{};
    if (!windowFrame(hwnd, r)) return TRUE;
    DWORD pid = 0; GetWindowThreadProcessId(hwnd, &pid);
    int virtH = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    int virtY = GetSystemMetrics(SM_YVIRTUALSCREEN);
    ActivityWindow w;
    w.pid = int(pid);
    w.id = reinterpret_cast<unsigned long long>(hwnd);
    w.bounds = {double(r.left), desktopYUp(virtY, virtH, r.bottom), double(r.right - r.left), double(r.bottom - r.top)};
    w.onScreen = true;
    w.layer = (GetWindowLongW(hwnd, GWL_EXSTYLE) & WS_EX_TOPMOST) ? 3 : 0;
    w.opaque = w.layer == 0;
    wchar_t title[512]; GetWindowTextW(hwnd, title, 512);
    std::string windowTitle = U(title);
    std::string path;
    auto known = pack->second.find(pid);
    if (known != pack->second.end()) path = known->second;
    else {
        HANDLE proc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
        if (proc) {
            wchar_t buf[MAX_PATH]; DWORD n = MAX_PATH;
            if (QueryFullProcessImageNameW(proc, 0, buf, &n)) path = U(buf);
            CloseHandle(proc);
        }
        pack->second[pid] = path;
    }
    w.game = looksLikeGame(path, windowTitle);
    out->push_back(w);
    return TRUE;
}

std::vector<ActivityWindow> WinHost::windows() {
    double now = uptime();
    if (app->winsAt >= 0 && now - app->winsAt < 0.25) return app->cachedWins;
    std::vector<ActivityWindow> out;
    std::pair<std::vector<ActivityWindow>*, std::map<DWORD, std::string>> pack{&out, {}};
    EnumWindows(enumWins, reinterpret_cast<LPARAM>(&pack));
    app->cachedWins = out;
    app->winsAt = now;
    return out;
}
std::optional<int> WinHost::frontPid() {
    HWND f = GetForegroundWindow();
    if (!f) return std::nullopt;
    DWORD pid = 0; GetWindowThreadProcessId(f, &pid);
    return int(pid);
}
bool WinHost::frontIsSystem() {
    HWND f = GetForegroundWindow();
    if (!f) return true;
    wchar_t cls[128]; GetClassNameW(f, cls, 128);
    std::wstring c(cls);
    return c == L"Shell_TrayWnd" || c == L"Progman" || c == L"WorkerW" || c == L"DV2ControlHost";
}
bool WinHost::classifyGame(const ActivityWindow& w) { return w.game; }
bool WinHost::onBattery() {
    SYSTEM_POWER_STATUS st{};
    if (!GetSystemPowerStatus(&st)) return false;
    return st.ACLineStatus == 0;
}

static int fullPresents = 0, movePresents = 0, skipPresents = 0, trayModifies = 0;
static int resGdi0 = -1, resUser0 = -1, resHandle0 = -1;
static int trayAdds = 0, hintTextPx = -1;
static int lastTray = -1;
static std::wstring lastTip;
static UINT wmTaskbarCreated = 0;

static Surface* surfaceFor(WinApp* app, HWND hwnd) {
    if (hwnd == app->hover) return &app->hoverSurf;
    if (hwnd == app->hint) return &app->hintSurf;
    return &app->panelSurf;
}

static void ensureSurface(Surface& s, int w, int h) {
    if (s.dib && s.mem && s.w == w && s.h == h) return;
    if (s.mem) { DeleteDC(s.mem); s.mem = nullptr; }
    if (s.dib) { DeleteObject(s.dib); s.dib = nullptr; }
    if (s.screen) { ReleaseDC(nullptr, s.screen); s.screen = nullptr; }
    BITMAPINFO bi{};
    bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bi.bmiHeader.biWidth = w;
    bi.bmiHeader.biHeight = -h;
    bi.bmiHeader.biPlanes = 1;
    bi.bmiHeader.biBitCount = 32;
    bi.bmiHeader.biCompression = BI_RGB;
    s.screen = GetDC(nullptr);
    s.dib = CreateDIBSection(s.screen, &bi, DIB_RGB_COLORS, &s.bits, nullptr, 0);
    s.mem = CreateCompatibleDC(s.screen);
    SelectObject(s.mem, s.dib);
    s.w = w;
    s.h = h;
    s.pixels.clear();
    s.placed = false;
}

static void present(WinApp* app, HWND hwnd, const Canvas& c, int x, int y) {
    Surface& s = *surfaceFor(app, hwnd);
    bool samePx = s.w == c.w && s.h == c.h && s.pixels.size() == c.px.size()
        && std::memcmp(s.pixels.data(), c.px.data(), c.px.size()) == 0;
    switch (presentKind(samePx, s.placed, s.x == x && s.y == y, s.w == c.w && s.h == c.h)) {
    case PresentKind::Skip: skipPresents++; return;
    case PresentKind::Move:
        SetWindowPos(hwnd, nullptr, x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
        s.x = x; s.y = y;
        movePresents++;
        return;
    case PresentKind::Full: break;
    }
    ensureSurface(s, c.w, c.h);
    std::memcpy(s.bits, c.px.data(), c.px.size());
    s.pixels = c.px;
    POINT pt{ x, y };
    SIZE sz{ c.w, c.h };
    POINT src{0, 0};
    BLENDFUNCTION bf{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
    UpdateLayeredWindow(hwnd, s.screen, &pt, &sz, s.mem, &src, 0, &bf, ULW_ALPHA);
    s.x = x; s.y = y; s.placed = true;
    fullPresents++;
}

void WinHost::place(Rect frame) {
    if (!app->panel) return;
    int virtH = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    int virtY = GetSystemMetrics(SM_YVIRTUALSCREEN);
    int x = int(std::lround(frame.x));
    int y = desktopYDown(virtY, virtH, frame.maxY());
    SetWindowPos(app->panel, app->pet.pinned ? HWND_TOPMOST : HWND_NOTOPMOST, x, y, int(std::lround(frame.w)), int(std::lround(frame.h)), SWP_NOACTIVATE);
}
void WinHost::hideChrome() {
    if (app->hover) ShowWindow(app->hover, SW_HIDE);
    if (app->hint) ShowWindow(app->hint, SW_HIDE);
}
void WinHost::setVisible(bool visible) {
    if (app->panel) ShowWindow(app->panel, visible ? SW_SHOWNOACTIVATE : SW_HIDE);
    if (!visible) hideChrome();
}
static void setTransparent(HWND hwnd, bool pass) {
    if (!hwnd) return;
    LONG ex = GetWindowLongW(hwnd, GWL_EXSTYLE);
    LONG next = pass ? (ex | WS_EX_TRANSPARENT) : (ex & ~WS_EX_TRANSPARENT);
    if (next != ex) SetWindowLongW(hwnd, GWL_EXSTYLE, next);
}
void WinHost::setPassThrough(bool pass) {
    app->pass = pass;
    setTransparent(app->panel, pass);
    setTransparent(app->hint, true);
    bool hoverPass = pass || app->pet.passThrough() || !app->pet.interactive();
    setTransparent(app->hover, hoverPass);
    if (hoverPass && app->hover) ShowWindow(app->hover, SW_HIDE);
}
void WinHost::requestRedraw() {
    if (!app->panel || !IsWindowVisible(app->panel)) return;
    app->pet.render(app->canvas);
    Canvas& c = app->canvas;
    RECT r; GetWindowRect(app->panel, &r);
    present(app, app->panel, c, r.left, r.top);
}
static void paintHintText(Canvas& c, HFONT font, const std::wstring& text, int left) {
    if (!font || text.empty() || c.w < 8 || c.h < 8) return;
    BITMAPINFO bi{};
    bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bi.bmiHeader.biWidth = c.w;
    bi.bmiHeader.biHeight = -c.h;
    bi.bmiHeader.biPlanes = 1;
    bi.bmiHeader.biBitCount = 32;
    bi.bmiHeader.biCompression = BI_RGB;
    void* bits = nullptr;
    HDC screen = GetDC(nullptr);
    HBITMAP dib = CreateDIBSection(screen, &bi, DIB_RGB_COLORS, &bits, nullptr, 0);
    HDC mem = dib ? CreateCompatibleDC(screen) : nullptr;
    ReleaseDC(nullptr, screen);
    if (!dib || !mem || !bits) {
        if (mem) DeleteDC(mem);
        if (dib) DeleteObject(dib);
        return;
    }
    HGDIOBJ oldBmp = SelectObject(mem, dib);
    HGDIOBJ oldFont = SelectObject(mem, font);
    SetBkMode(mem, TRANSPARENT);
    SetTextColor(mem, RGB(240, 240, 240));
    RECT rc{left, 0, c.w - 8, c.h};
    DrawTextW(mem, text.c_str(), -1, &rc, DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
    auto* src = static_cast<uint8_t*>(bits);
    int bright = 0;
    for (int y = 0; y < c.h; y++) {
        for (int x = 0; x < c.w; x++) {
            uint8_t* s = src + (size_t(y) * c.w + x) * 4;
            int cov = s[0];
            if (s[1] > cov) cov = s[1];
            if (s[2] > cov) cov = s[2];
            if (cov < 24) continue;
            c.blendPixel(x, y, 240, 240, 240, uint8_t(cov));
            if (cov > 180) bright++;
        }
    }
    hintTextPx = bright;
    SelectObject(mem, oldFont);
    SelectObject(mem, oldBmp);
    DeleteDC(mem);
    DeleteObject(dib);
}

bool WinHost::showDialogue(const std::string& text, bool notice, bool battery) {
    if (!app->hint || !IsWindowVisible(app->panel) || (!notice && mono() < app->hintUntil)) return false;
    showHint(text, "dialogue", notice ? 6 : 3.2, battery, 1);
    return app->talking;
}

void WinHost::showHint(const std::string& text, const std::string& glyph, double seconds, bool battery, double frac) {
    if (!app->hint) return;
    std::wstring ws = W(text);
    int left = battery ? 30 : 12;
    HFONT font = CreateFontW(-16, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                              OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY,
                              DEFAULT_PITCH | FF_DONTCARE, L"Microsoft JhengHei UI");
    HDC screen = GetDC(nullptr);
    HGDIOBJ old = SelectObject(screen, font);
    SIZE sz{};
    if (!ws.empty()) GetTextExtentPoint32W(screen, ws.c_str(), int(ws.size()), &sz);
    SelectObject(screen, old);
    ReleaseDC(nullptr, screen);
    int width = hintWidthPx(int(sz.cx), left);
    Canvas c;
    c.resize(width, 32);
    drawHintPill(c, text, battery, frac);
    paintHintText(c, font, ws, left);
    if (font) DeleteObject(font);
    RECT r{};
    GetWindowRect(app->panel, &r);
    int x = r.left + (r.right - r.left) / 2 - c.w / 2, y = std::max(0, int(r.top) - 68);
    app->talking = glyph == "dialogue";
    if (app->talking) {
        auto box = Rules::bubble(app->pet.position, app->pet.screen.visible, c.w, c.h);
        if (!box) { app->talking = false; return; }
        x = int(box->x);
        y = desktopYDown(GetSystemMetrics(SM_YVIRTUALSCREEN), GetSystemMetrics(SM_CYVIRTUALSCREEN), box->maxY());
    }
    app->hintText = text;
    app->hintUntil = mono() + hintDurationSec(seconds);
    present(app, app->hint, c, x, y);
    ShowWindow(app->hint, SW_SHOWNOACTIVATE);
    if (app->hintCheck)
        std::fprintf(stderr, "hint textpx=%d w=%d sec=%.1f\n", hintTextPx, c.w, seconds);
}
void WinHost::announcePass(bool passing) {
    std::string how = "系統匣選單恢復";
    auto pass = app->pet.advertisedPassShortcut();
    if (!pass.empty()) how = pass + "、" + how;
    else if (app->pet.hoverChrome) how = "懸停工具列或" + how;
    showHint(passing ? "穿透中 · " + how : "已恢復互動", "info", 3, false, 1);
}
void WinHost::syncChrome() {
    if (!app->panel) return;
    POINT p; GetCursorPos(&p);
    RECT r; GetWindowRect(app->panel, &r);
    bool nearby = p.x >= r.left - 14 && p.x <= r.right + 14 && p.y >= r.top - 14 && p.y <= r.bottom + 14;
    auto overlay = Safety::resolveOverlay(app->pet.lockClickThrough,
                                          app->pet.temporaryUntil && app->pet.host && app->pet.host->unixNow() < *app->pet.temporaryUntil,
                                          false, !app->pet.interactive(), app->pet.hoverChrome, app->pet.interactive(),
                                          app->pet.held.has_value(), app->pet.menuOpen);
    int hx = (r.left + r.right) / 2 - Product::kHoverBarWidth / 2, hy = r.top - Product::kHoverBarHeight - 6;
    if (hy < 2) { hx = r.right + 8; hy = (r.top + r.bottom) / 2; }
    RECT hr{};
    if (app->hover) GetWindowRect(app->hover, &hr);
    bool onBar = app->hover && IsWindowVisible(app->hover) && p.x >= hr.left && p.x <= hr.right && p.y >= hr.top && p.y <= hr.bottom;
    bool toward = Product::towardToolbar(p.x, p.y, (r.left + r.right) / 2.0, r.top, hx, hy, hx + Product::kHoverBarWidth, hy + Product::kHoverBarHeight);
    Product::HoverSample sample;
    sample.now = app->pet.host ? app->pet.host->uptime() : 0;
    sample.allowed = overlay.showHoverBar && !app->pet.dragged;
    sample.nearCharacter = nearby;
    sample.onBar = onBar;
    sample.towardBar = toward;
    bool show = Product::updateHover(app->pet.hoverMachine, sample);
    setTransparent(app->hint, true);
    if (!app->pet.interactive()) hideChrome();
    static bool hoverShown = false;
    static bool hoverPass = false;
    static int hoverX = 0, hoverY = 0;
    if (show && app->hover) {
        bool pass = overlay.hoverIgnoresMouse;
        if (!hoverShown || hoverPass != pass || hoverX != hx || hoverY != hy) {
            setTransparent(app->hover, pass);
            Canvas c; c.resize(Product::kHoverBarWidth, Product::kHoverBarHeight);
            drawHoverBar(c, -1, app->pet.passThrough());
            present(app, app->hover, c, hx, hy);
            ShowWindow(app->hover, SW_SHOWNOACTIVATE);
            hoverShown = true; hoverPass = pass; hoverX = hx; hoverY = hy;
        }
    } else if (app->hover) {
        if (hoverShown) ShowWindow(app->hover, SW_HIDE);
        hoverShown = false;
    }
    int ind = app->pet.trayIndicator();
    std::wstring tip = W(std::string(DEREQINA_VERSION_LABEL) + " · " + app->pet.activityName());
    if (trayUnchanged(lastTray, ind, tip == lastTip)) return;
    Canvas icon; icon.resize(19, 18);
    drawTrayIcon(icon, ind);
    ICONINFO ii{};
    HDC dc = GetDC(nullptr);
    BITMAPINFO bi{};
    bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bi.bmiHeader.biWidth = 19; bi.bmiHeader.biHeight = -18;
    bi.bmiHeader.biPlanes = 1; bi.bmiHeader.biBitCount = 32;
    void* bits = nullptr;
    HBITMAP color = CreateDIBSection(dc, &bi, DIB_RGB_COLORS, &bits, nullptr, 0);
    memcpy(bits, icon.px.data(), icon.px.size());
    HBITMAP mask = CreateBitmap(19, 18, 1, 1, nullptr);
    ii.fIcon = TRUE; ii.hbmColor = color; ii.hbmMask = mask;
    HICON hi = CreateIconIndirect(&ii);
    DeleteObject(color); DeleteObject(mask); ReleaseDC(nullptr, dc);
    app->nid.hIcon = hi;
    wcsncpy(app->nid.szTip, tip.c_str(), 127);
    Shell_NotifyIconW(NIM_MODIFY, &app->nid);
    if (hi) DestroyIcon(hi);
    lastTray = ind;
    lastTip = tip;
    trayModifies++;
}

std::string WinHost::configDir() {
    wchar_t path[MAX_PATH] = {};
    SHGetFolderPathW(nullptr, CSIDL_APPDATA, nullptr, SHGFP_TYPE_CURRENT, path);
    std::wstring dir = std::wstring(path) + L"\\DereqinaPet";
    CreateDirectoryW(dir.c_str(), nullptr);
    return U(dir);
}

static std::wstring credTarget(const std::string& account) {
    return L"local.dereqina3d.hoyolab/" + W(account);
}
bool WinHost::secretRead(const std::string& account, std::string& value) {
    PCREDENTIALW cred = nullptr;
    if (!CredReadW(credTarget(account).c_str(), CRED_TYPE_GENERIC, 0, &cred)) return false;
    value.assign(reinterpret_cast<char*>(cred->CredentialBlob), cred->CredentialBlobSize);
    CredFree(cred);
    return true;
}
bool WinHost::secretWrite(const std::string& account, const std::string& value) {
    CREDENTIALW cred{};
    cred.Type = CRED_TYPE_GENERIC;
    auto target = credTarget(account);
    cred.TargetName = const_cast<wchar_t*>(target.c_str());
    cred.CredentialBlobSize = DWORD(value.size());
    cred.CredentialBlob = (LPBYTE)value.data();
    cred.Persist = CRED_PERSIST_LOCAL_MACHINE;
    cred.UserName = const_cast<wchar_t*>(L"hoyolab");
    return CredWriteW(&cred, 0);
}
bool WinHost::secretDelete(const std::string& account, std::string& error) {
    BOOL deleted = CredDeleteW(credTarget(account).c_str(), CRED_TYPE_GENERIC, 0);
    DWORD code = deleted ? ERROR_SUCCESS : GetLastError();
    auto result = Safety::interpretSecretDelete(deleted == TRUE, code == ERROR_NOT_FOUND, "無法刪除登入憑證，請稍後再試。");
    if (!result.ok) {
        error = result.error;
        return false;
    }
    PCREDENTIALW leftover = nullptr;
    if (CredReadW(credTarget(account).c_str(), CRED_TYPE_GENERIC, 0, &leftover)) {
        CredFree(leftover);
        error = "登入憑證仍在認證管理員中，請稍後再試。";
        return false;
    }
    error.clear();
    return true;
}

void WinHost::httpGetNote(const std::string& role, const std::string& server, const std::string& uid,
                          const std::string& token, std::function<void(bool, ZZZNote, std::string)> done) {
    std::thread([=] {
        std::wstring path = L"/event/game_record_zzz/api/zzz/note?server=" + W(server) + L"&role_id=" + W(role);
        std::wstring agent = W(std::string("Dereqina3D/") + DEREQINA_VERSION);
        HINTERNET ses = WinHttpOpen(agent.c_str(), WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, nullptr, nullptr, 0);
        HINTERNET con = WinHttpConnect(ses, L"sg-act-public-api.hoyolab.com", INTERNET_DEFAULT_HTTPS_PORT, 0);
        HINTERNET req = WinHttpOpenRequest(con, L"GET", path.c_str(), nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE);
        std::wstring headers = L"Cookie: ltuid_v2=" + W(uid) + L"; ltoken_v2=" + W(token) +
            L"\r\nx-rpc-client_type: 5\r\nx-rpc-app_version: 1.5.0\r\nx-rpc-language: zh-tw\r\nDS: " + W(hoyolabDS()) +
            L"\r\nOrigin: https://act.hoyolab.com\r\nReferer: https://act.hoyolab.com/\r\n";
        std::string body;
        bool net = req && WinHttpSendRequest(req, headers.c_str(), DWORD(-1), nullptr, 0, 0, 0) && WinHttpReceiveResponse(req, nullptr);
        if (net) {
            DWORD avail = 0;
            while (WinHttpQueryDataAvailable(req, &avail) && avail) {
                std::string chunk(avail, 0);
                DWORD got = 0;
                WinHttpReadData(req, chunk.data(), avail, &got);
                chunk.resize(got);
                body += chunk;
            }
        }
        if (req) WinHttpCloseHandle(req);
        if (con) WinHttpCloseHandle(con);
        if (ses) WinHttpCloseHandle(ses);
        ZZZNote note; std::string err;
        bool ok = net && parseZZZNote(body, note, err);
        if (!net) err = "網路連線失敗";
        auto* pack = new std::tuple<std::function<void(bool, ZZZNote, std::string)>, bool, ZZZNote, std::string>(done, ok, note, err);
        PostMessageW(gApp->trayWnd, WM_NOTE, 0, reinterpret_cast<LPARAM>(pack));
    }).detach();
}

static Product::StatusInput winStatus() {
    Product::StatusInput in;
    auto& pet = gApp->pet;
    in.modeTitle = pet.mode == CompanionMode::Stay ? "原地陪伴" : pet.mode == CompanionMode::Quiet ? "安靜陪伴" : "自由活動";
    in.screenName = pet.screen.name.empty() ? "主螢幕" : pet.screen.name;
    in.hiddenManual = pet.snoozeUntil.has_value();
    if (pet.snoozeUntil && pet.host) {
        double left = *pet.snoozeUntil - pet.host->unixNow();
        if (left < 86400 * 30) in.hideMinutesLeft = std::max(1, int(std::ceil(left / 60.0)));
    }
    in.hiddenByAvoidance = (pet.shielded && *pet.shielded) && !pet.snoozeUntil;
    in.passManual = pet.lockClickThrough;
    in.passTimed = pet.temporaryUntil.has_value();
    in.quietMode = pet.mode == CompanionMode::Quiet;
    in.originalScreenMissing = pet.originalScreenMissing;
    in.onMainAfterFallback = pet.originalScreenMissing;
    in.perched = pet.seat.has_value();
    in.stayOnSill = pet.stayOnSill;
    if (pet.queuedAction) in.queuedAction = *pet.queuedAction;
    return in;
}

static std::wstring gPromptText;
static int gPromptResult = IDCANCEL;

static LRESULT CALLBACK promptProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_COMMAND && (LOWORD(wp) == IDOK || LOWORD(wp) == IDCANCEL)) {
        gPromptResult = LOWORD(wp);
        if (LOWORD(wp) == IDOK) {
            wchar_t buf[64] = L"";
            GetDlgItemTextW(hwnd, 101, buf, 64);
            gPromptText = buf;
        } else gPromptText.clear();
        DestroyWindow(hwnd);
        return 0;
    }
    if (msg == WM_CLOSE) { gPromptResult = IDCANCEL; gPromptText.clear(); DestroyWindow(hwnd); return 0; }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static bool promptText(HWND owner, const wchar_t* title, const wchar_t* hint) {
    WNDCLASSW wc{};
    wc.lpfnWndProc = promptProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = L"DereqinaPrompt";
    wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
    RegisterClassW(&wc);
    gPromptResult = IDCANCEL;
    gPromptText.clear();
    HWND dlg = CreateWindowExW(WS_EX_DLGMODALFRAME, L"DereqinaPrompt", title,
                               WS_POPUP | WS_CAPTION | WS_SYSMENU, 240, 240, 360, 160,
                               owner, nullptr, wc.hInstance, nullptr);
    CreateWindowW(L"STATIC", hint, WS_CHILD | WS_VISIBLE, 12, 12, 320, 36, dlg, nullptr, wc.hInstance, nullptr);
    HWND edit = CreateWindowW(L"EDIT", L"", WS_CHILD | WS_VISIBLE | WS_BORDER | ES_AUTOHSCROLL, 12, 52, 320, 24, dlg, (HMENU)101, wc.hInstance, nullptr);
    CreateWindowW(L"BUTTON", L"確定", WS_CHILD | WS_VISIBLE | BS_DEFPUSHBUTTON, 160, 88, 80, 26, dlg, (HMENU)IDOK, wc.hInstance, nullptr);
    CreateWindowW(L"BUTTON", L"取消", WS_CHILD | WS_VISIBLE, 250, 88, 80, 26, dlg, (HMENU)IDCANCEL, wc.hInstance, nullptr);
    ShowWindow(dlg, SW_SHOW);
    SetFocus(edit);
    MSG msg;
    while (IsWindow(dlg) && GetMessageW(&msg, nullptr, 0, 0)) {
        if (!IsDialogMessageW(dlg, &msg)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
    return gPromptResult == IDOK;
}

static void promptHoYoLAB(HWND hwnd);
static void unlinkHoYoLABFromUI(HWND hwnd);

static void promptManualEnergy(HWND hwnd) {
    while (true) {
        if (!promptText(hwnd, L"手動輸入目前電量", L"上限 240、每 6 分鐘 +1")) {
            gApp->pet.previewManualEnergy("", true);
            return;
        }
        auto check = gApp->pet.previewManualEnergy(U(gPromptText), false);
        if (check.ok) {
            gApp->pet.applyManualEnergy(U(gPromptText));
            return;
        }
        MessageBoxW(hwnd, W(check.error + " · " + check.assumption).c_str(), L"電量輸入無效", MB_OK | MB_ICONWARNING);
    }
}

static void chooseExternalPack(HWND hwnd) {
    BROWSEINFOW bi{};
    bi.hwndOwner = hwnd;
    bi.lpszTitle = L"選擇影格包資料夾";
    bi.ulFlags = BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE;
    PIDLIST_ABSOLUTE pidl = SHBrowseForFolderW(&bi);
    if (!pidl) return;
    wchar_t path[MAX_PATH] = L"";
    SHGetPathFromIDListW(pidl, path);
    CoTaskMemFree(pidl);
    std::string folder = U(path);
    std::string extras = folder;
    auto slash = extras.find_last_of("\\/");
    extras = (slash == std::string::npos ? "." : extras.substr(0, slash)) + "\\Extras";
    if (!gApp->pet.tryExternalPack(folder, extras)) {
        int choice = MessageBoxW(hwnd, W(Polish::packFallbackMessage(gApp->pet.packError)).c_str(),
                                 L"未更換影格包", MB_YESNO | MB_ICONWARNING);
        if (choice == IDYES) gApp->pet.restoreBuiltinPack();
    }
}

static void showSettings(HWND hwnd) {
    auto& pet = gApp->pet;
    std::wstring text = L"設定會立即套用。\n\n";
    text += L"靠近游標："; text += pet.approachCursor ? L"開" : L"關";
    text += L"\n自己找窗沿："; text += pet.seekSill ? L"開" : L"關";
    text += L"\n永遠置頂："; text += pet.pinned ? L"開" : L"關";
    text += L"\nHoYoLAB："; text += pet.hoyolabLinked ? (L"已連動 · UID " + W(pet.maskedRole()) + L" · " + W(zzzServerTitle(pet.hoyolabServer))) : L"尚未連動";
    text += L"\n\n是：切換靠近游標\n否：切換自己找窗沿\n取消：關閉";
    int cmd = MessageBoxW(hwnd, text.c_str(), L"德蕾琪娜 3D 設定", MB_YESNOCANCEL | MB_ICONINFORMATION);
    if (cmd == IDYES) pet.toggleApproachCursor();
    else if (cmd == IDNO) pet.toggleSeekSill();
}

struct HoYoLABWinForm {
    HWND uid = nullptr, server = nullptr, ltuid = nullptr, ltoken = nullptr, status = nullptr;
    bool userPicked = false;
    bool filling = false;
    int result = IDCANCEL;
    std::wstring role, id, token;
    std::string serverCode = "prod_gf_jp";
};

static std::wstring gHoYoText(HWND h) {
    int n = GetWindowTextLengthW(h);
    std::wstring w(n, 0);
    if (n) GetWindowTextW(h, &w[0], n + 1);
    return w;
}

static std::string hoyolabWinServer(HWND combo) {
    int idx = int(SendMessageW(combo, CB_GETCURSEL, 0, 0));
    if (idx < 0 || idx >= 4) return "prod_gf_jp";
    return kZZZServers[idx].code;
}

static void hoyolabWinSelect(HoYoLABWinForm* form, const std::string& code) {
    for (int i = 0; i < 4; i++) {
        if (code == kZZZServers[i].code) {
            form->filling = true;
            SendMessageW(form->server, CB_SETCURSEL, i, 0);
            form->filling = false;
            return;
        }
    }
}

static LRESULT CALLBACK hoyolabProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    auto* form = reinterpret_cast<HoYoLABWinForm*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (msg == WM_COMMAND && form) {
        int id = LOWORD(wp);
        int code = HIWORD(wp);
        if (id == 102 && code == CBN_SELCHANGE && !form->filling) form->userPicked = true;
        if (id == 101 && code == EN_CHANGE && !form->userPicked) {
            std::string uid = U(gHoYoText(form->uid));
            hoyolabWinSelect(form, zzzSuggestedServer(uid, hoyolabWinServer(form->server), false));
        }
        if (id == IDOK || id == IDCANCEL) {
            form->result = id;
            if (id == IDOK) {
                form->role = gHoYoText(form->uid);
                form->id = gHoYoText(form->ltuid);
                form->token = gHoYoText(form->ltoken);
                form->serverCode = hoyolabWinServer(form->server);
            }
            DestroyWindow(hwnd);
            return 0;
        }
    }
    if (msg == WM_CLOSE) {
        if (form) form->result = IDCANCEL;
        DestroyWindow(hwnd);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static void unlinkHoYoLABFromUI(HWND hwnd) {
    if (!gApp->pet.unlinkHoYoLAB()) {
        MessageBoxW(hwnd, W(gApp->pet.hoyolabError.empty() ? "無法解除 HoYoLAB 連動。" : gApp->pet.hoyolabError).c_str(),
                    L"解除連動失敗", MB_OK | MB_ICONWARNING);
        return;
    }
    MessageBoxW(hwnd, L"已解除 HoYoLAB 連動，登入憑證已從認證管理員刪除。", L"HoYoLAB", MB_OK | MB_ICONINFORMATION);
}

static void promptHoYoLAB(HWND owner) {
    WNDCLASSW wc{};
    wc.lpfnWndProc = hoyolabProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = L"DereqinaHoYoLAB";
    wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
    RegisterClassW(&wc);
    HoYoLABWinForm form;
    form.userPicked = gApp->pet.hoyolabLinked;
    HWND dlg = CreateWindowExW(WS_EX_DLGMODALFRAME, L"DereqinaHoYoLAB",
                               gApp->pet.hoyolabLinked ? L"HoYoLAB 絕區零帳號連動" : L"連動 HoYoLAB 即時電量",
                               WS_POPUP | WS_CAPTION | WS_SYSMENU, 220, 180, 460, 320,
                               owner, nullptr, wc.hInstance, nullptr);
    SetWindowLongPtrW(dlg, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(&form));
    CreateWindowW(L"STATIC", L"非官方連動。會送出 UID 與兩個 Cookie。可改手動估算。請勿輸入密碼。已存憑證不會填回。",
                  WS_CHILD | WS_VISIBLE, 12, 10, 420, 36, dlg, nullptr, wc.hInstance, nullptr);
    CreateWindowW(L"STATIC", L"UID", WS_CHILD | WS_VISIBLE, 12, 52, 80, 20, dlg, nullptr, wc.hInstance, nullptr);
    form.uid = CreateWindowW(L"EDIT", W(gApp->pet.hoyolabRole).c_str(), WS_CHILD | WS_VISIBLE | WS_BORDER | ES_AUTOHSCROLL,
                             100, 50, 330, 24, dlg, (HMENU)101, wc.hInstance, nullptr);
    CreateWindowW(L"STATIC", L"伺服器", WS_CHILD | WS_VISIBLE, 12, 84, 80, 20, dlg, nullptr, wc.hInstance, nullptr);
    form.server = CreateWindowW(L"COMBOBOX", L"", WS_CHILD | WS_VISIBLE | CBS_DROPDOWNLIST | WS_VSCROLL,
                                100, 82, 330, 140, dlg, (HMENU)102, wc.hInstance, nullptr);
    for (auto& s : kZZZServers)
        SendMessageW(form.server, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(W(zzzServerMenuTitle(s.code)).c_str()));
    CreateWindowW(L"STATIC", L"ltuid_v2", WS_CHILD | WS_VISIBLE, 12, 116, 80, 20, dlg, nullptr, wc.hInstance, nullptr);
    form.ltuid = CreateWindowW(L"EDIT", L"", WS_CHILD | WS_VISIBLE | WS_BORDER | ES_AUTOHSCROLL,
                               100, 114, 330, 24, dlg, (HMENU)103, wc.hInstance, nullptr);
    CreateWindowW(L"STATIC", L"ltoken_v2", WS_CHILD | WS_VISIBLE, 12, 148, 80, 20, dlg, nullptr, wc.hInstance, nullptr);
    form.ltoken = CreateWindowW(L"EDIT", L"", WS_CHILD | WS_VISIBLE | WS_BORDER | ES_AUTOHSCROLL | ES_PASSWORD,
                                100, 146, 330, 24, dlg, (HMENU)104, wc.hInstance, nullptr);
    form.status = CreateWindowW(L"STATIC", gApp->pet.hoyolabLinked ? W("目前 UID " + gApp->pet.maskedRole()).c_str() : L"",
                                WS_CHILD | WS_VISIBLE, 12, 180, 420, 36, dlg, nullptr, wc.hInstance, nullptr);
    CreateWindowW(L"BUTTON", L"儲存並連動", WS_CHILD | WS_VISIBLE | BS_DEFPUSHBUTTON, 230, 230, 100, 28, dlg, (HMENU)IDOK, wc.hInstance, nullptr);
    CreateWindowW(L"BUTTON", L"取消", WS_CHILD | WS_VISIBLE, 340, 230, 90, 28, dlg, (HMENU)IDCANCEL, wc.hInstance, nullptr);
    // Do not refill saved cookies into the form.
    form.filling = true;
    hoyolabWinSelect(&form, zzzSavedServer(gApp->pet.hoyolabServer));
    form.filling = false;
    ShowWindow(dlg, SW_SHOW);
    SetFocus(form.uid);
    MSG msg;
    while (IsWindow(dlg) && GetMessageW(&msg, nullptr, 0, 0)) {
        if (!IsDialogMessageW(dlg, &msg)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
    if (form.result != IDOK) return;
    std::string role = U(form.role);
    std::string id = U(form.id);
    std::string token = U(form.token);
    std::string server = zzzSavedServer(form.serverCode);
    bool digits = !role.empty();
    for (char c : role) if (c < '0' || c > '9') digits = false;
    std::string parsedUid, parsedToken;
    if (!digits || !hoyolabCredentials(id, token, parsedUid, parsedToken)) {
        MessageBoxW(owner, L"請填寫數字 UID、ltuid_v2 與 ltoken_v2。", L"HoYoLAB", MB_OK | MB_ICONWARNING);
        promptHoYoLAB(owner);
        return;
    }
    gApp->pet.linkHoYoLAB(role, server, id, token);
    if (!gApp->pet.hoyolabLinked)
        MessageBoxW(owner, L"無法寫入認證管理員，請稍後再試。", L"HoYoLAB", MB_OK | MB_ICONWARNING);
}

static void showMenu(HWND hwnd) {
    HMENU m = CreatePopupMenu();
    auto status = winStatus();
    AppendMenuW(m, MF_STRING | MF_GRAYED, 0, W(Product::statusSummary(status)).c_str());
    std::string recovery = Product::recoveryAction(status);
    std::string hideTitleUtf8 = Product::hideShowTitle(status.hiddenManual);
    if (recovery != hideTitleUtf8) {
        if (recovery == "恢復互動") AppendMenuW(m, MF_STRING, 41, L"恢復互動");
        else if (recovery == "查看生效規則…" || recovery == "編輯此規則…") AppendMenuW(m, MF_STRING, 42, W(recovery).c_str());
        else if (recovery == "取消下一個動作") AppendMenuW(m, MF_STRING, 46, L"取消下一個動作");
    }
    std::wstring hideTitle = W(hideTitleUtf8);
    if (hideTitleUtf8 == "顯示角色") AppendMenuW(m, MF_STRING, 40, hideTitle.c_str());
    else AppendMenuW(m, MF_STRING, 31, hideTitle.c_str());
    AppendMenuW(m, MF_STRING, 30, W(Safety::menuTitle("滑鼠穿透", gApp->pet.passHotkey)).c_str());
    auto note = Product::passAnnotation({gApp->pet.lockClickThrough, gApp->pet.temporaryUntil.has_value(), false, gApp->pet.mode == CompanionMode::Quiet});
    if (!note.empty()) AppendMenuW(m, MF_STRING | MF_GRAYED, 0, W(note).c_str());
    HMENU timed = CreatePopupMenu();
    AppendMenuW(timed, MF_STRING, 50, L"收起 10 分鐘");
    AppendMenuW(timed, MF_STRING, 51, L"收起 30 分鐘");
    AppendMenuW(timed, MF_STRING, 52, L"收起 60 分鐘");
    AppendMenuW(timed, MF_STRING, 53, L"滑鼠穿透 10 分鐘");
    AppendMenuW(m, MF_POPUP, reinterpret_cast<UINT_PTR>(timed), L"計時選項");
    AppendMenuW(m, MF_SEPARATOR, 0, nullptr);
    HMENU modes = CreatePopupMenu();
    AppendMenuW(modes, MF_STRING, 10, L"自由活動");
    AppendMenuW(modes, MF_STRING, 11, L"原地陪伴");
    AppendMenuW(modes, MF_STRING, 12, L"安靜陪伴");
    AppendMenuW(m, MF_POPUP, reinterpret_cast<UINT_PTR>(modes), L"陪伴模式");
    HMENU interact = CreatePopupMenu();
    if (gApp->pet.seat) {
        AppendMenuW(interact, MF_STRING, 60, gApp->pet.stayOnSill ? L"取消留在這個窗沿" : L"留在這個窗沿");
        AppendMenuW(interact, MF_STRING, 61, L"起身");
    }
    AppendMenuW(interact, MF_STRING, 1, L"打招呼");
    AppendMenuW(interact, MF_STRING, 2, L"伸懶腰");
    AppendMenuW(interact, MF_STRING, 3, L"整理頭髮");
    AppendMenuW(m, MF_POPUP, reinterpret_cast<UINT_PTR>(interact), L"互動");
    HMENU place = CreatePopupMenu();
    AppendMenuW(place, MF_STRING, 20, L"小 · 108 pt");
    AppendMenuW(place, MF_STRING, 21, L"標準 · 144 pt");
    AppendMenuW(place, MF_STRING, 22, L"中大 · 180 pt");
    AppendMenuW(place, MF_STRING, 23, L"大 · 216 pt");
    AppendMenuW(place, MF_STRING, 34, L"自由桌面漫步（不強制掉落）");
    AppendMenuW(place, MF_STRING, 35, L"回到螢幕底部");
    AppendMenuW(m, MF_POPUP, reinterpret_cast<UINT_PTR>(place), L"大小與位置");
    HMENU remind = CreatePopupMenu();
    AppendMenuW(remind, MF_STRING, 32, L"25 分鐘後提醒休息");
    AppendMenuW(remind, MF_STRING, 33, L"45 分鐘後提醒喝水");
    AppendMenuW(remind, MF_STRING, 37, L"手動輸入目前電量…");
    if (gApp->pet.hoyolabLinked) {
        AppendMenuW(remind, MF_STRING | MF_GRAYED, 0, W("UID " + gApp->pet.maskedRole() + " · " + zzzServerTitle(gApp->pet.hoyolabServer)).c_str());
        AppendMenuW(remind, MF_STRING, 80, L"更改 HoYoLAB 連動…");
        AppendMenuW(remind, MF_STRING, 81, L"解除 HoYoLAB 連動");
    } else {
        AppendMenuW(remind, MF_STRING, 80, L"連動 HoYoLAB 即時電量…");
    }
    if (!gApp->pet.reminderStatus().empty()) AppendMenuW(remind, MF_STRING | MF_GRAYED, 0, W(gApp->pet.reminderStatus()).c_str());
    if (gApp->pet.hoyolabLinked) AppendMenuW(remind, MF_STRING | MF_GRAYED, 0, W(gApp->pet.hoyolabStatus(true)).c_str());
    AppendMenuW(remind, MF_STRING, 38, L"選擇影格包…");
    AppendMenuW(remind, MF_STRING, 39, L"回到內建素材");
    AppendMenuW(m, MF_POPUP, reinterpret_cast<UINT_PTR>(remind), L"提醒與電量");
    HMENU lines = CreatePopupMenu();
    AppendMenuW(lines, MF_STRING, 73, L"開啟台詞檔…");
    AppendMenuW(lines, MF_STRING, 74, L"重新載入台詞");
    AppendMenuW(lines, MF_STRING, 75, L"恢復內建台詞（保留自訂檔）");
    AppendMenuW(m, MF_POPUP, reinterpret_cast<UINT_PTR>(lines), L"對話台詞");
    AppendMenuW(m, MF_STRING, 70, L"設定…");
    AppendMenuW(m, MF_STRING, 43, L"設定穿透快捷鍵…");
    AppendMenuW(m, MF_STRING, 44, L"設定收起快捷鍵…");
    AppendMenuW(m, MF_STRING, 45, L"清除快捷鍵");
    AppendMenuW(m, MF_STRING, 36, L"操作說明");
    AppendMenuW(m, MF_STRING, 71, L"重播操作提示");
    AppendMenuW(m, MF_STRING, 72, L"重設為預設值…");
    AppendMenuW(m, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(m, MF_STRING | MF_GRAYED, 0, W(Product::bundledVersionLabel()).c_str());
    AppendMenuW(m, MF_STRING, 99, L"結束德蕾琪娜 3D");
    POINT p; GetCursorPos(&p);
    SetForegroundWindow(hwnd);
    int cmd = TrackPopupMenu(m, TPM_RETURNCMD | TPM_RIGHTBUTTON, p.x, p.y, 0, hwnd, nullptr);
    DestroyMenu(m);
    auto& pet = gApp->pet;
    switch (cmd) {
    case 1: pet.trigger("greeting"); break;
    case 2: pet.trigger("stretch"); break;
    case 3: pet.trigger("tuck"); break;
    case 10: pet.setMode(CompanionMode::Free); break;
    case 11: pet.setMode(CompanionMode::Stay); break;
    case 12: pet.setMode(CompanionMode::Quiet); break;
    case 20: pet.setWidth(108); break;
    case 21: pet.setWidth(144); break;
    case 22: pet.setWidth(180); break;
    case 23: pet.setWidth(216); break;
    case 30: pet.togglePass(); break;
    case 31: pet.toggleHide(); break;
    case 40:
        if (!pet.recoverShowCharacter())
            MessageBoxW(hwnd, W(pet.recoverySummary()).c_str(), L"無法顯示角色", MB_OK | MB_ICONINFORMATION);
        break;
    case 41:
        if (!pet.recoverInteraction())
            MessageBoxW(hwnd, W(pet.recoverySummary()).c_str(), L"無法恢復互動", MB_OK | MB_ICONINFORMATION);
        break;
    case 42:
        MessageBoxW(hwnd, W(pet.recoverySummary()).c_str(), L"生效規則", MB_OK | MB_ICONINFORMATION);
        break;
    case 46:
        pet.queuedAction.reset();
        break;
    case 43:
    case 44:
    case 45:
        PostMessageW(gApp->trayWnd, WM_RECOVER, WPARAM(cmd), 0);
        break;
    case 32:
    case 33: {
        const char* kind = cmd == 32 ? "rest" : "water";
        double minutes = cmd == 32 ? 25 : 45;
        if (!pet.reminderKind.empty()) {
            auto prompt = Polish::reminderReplacePrompt(pet.reminderKind, pet.reminderStatus());
            if (MessageBoxW(hwnd, W(prompt).c_str(), L"已有提醒", MB_OKCANCEL | MB_ICONQUESTION) != IDOK) break;
            pet.remind(kind, minutes, true);
        } else pet.remind(kind, minutes, true);
        break;
    }
    case 37: promptManualEnergy(hwnd); break;
    case 80: promptHoYoLAB(hwnd); break;
    case 81: unlinkHoYoLABFromUI(hwnd); break;
    case 38: chooseExternalPack(hwnd); break;
    case 39: pet.restoreBuiltinPack(); break;
    case 34: pet.toggleFreeRoam(); break;
    case 35: pet.returnToFloor(); break;
    case 36:
        MessageBoxW(hwnd,
            L"• 開啟選單：在她身上按右鍵、把滑鼠停在她身上再按頭頂的「⋯」，或點系統匣圖示。\n"
            L"• 拖曳：按住她拖到窗沿，出現導引線時放手就會坐下。\n"
            L"• 立即收起與結束是分開的操作。\n"
            L"• 若角色收起或穿透後找不到，再執行一次程式即可叫出恢復選單。\n",
            L"德蕾琪娜 3D · 操作說明", MB_OK | MB_ICONINFORMATION);
        break;
    case 50: pet.hideFor(10); break;
    case 51: pet.hideFor(30); break;
    case 52: pet.hideFor(60); break;
    case 53: pet.temporaryUntil = pet.host->unixNow() + 600; pet.host->announcePass(true); break;
    case 60: pet.stayHereOnSill(); break;
    case 61: pet.trigger("rise"); break;
    case 73: {
        auto path = W(pet.host->configDir()) + L"\\dialogue.txt";
        if (!pet.prepareDialogueFile() ||
            reinterpret_cast<INT_PTR>(ShellExecuteW(hwnd, L"open", path.c_str(), nullptr, nullptr, SW_SHOWNORMAL)) <= 32)
            MessageBoxW(hwnd, L"無法開啟台詞檔，請檢查檔案與權限", L"對話台詞", MB_OK | MB_ICONWARNING);
        break;
    }
    case 74: pet.selectDialogue(false); break;
    case 75: pet.selectDialogue(true); break;
    case 70: showSettings(hwnd); break;
    case 71: pet.seenIntro = false; pet.introAt = 0; pet.maybeShowIntro(pet.host->uptime()); break;
    case 72:
        if (MessageBoxW(hwnd, W(Product::resetConfirmationText()).c_str(), L"重設為預設值？", MB_OKCANCEL | MB_ICONQUESTION) == IDOK)
            pet.resetToDefaults();
        break;
    case 99: PostQuitMessage(0); break;
    }
}

static void addTrayIcon(WinApp* app) {
    if (!app || !app->trayWnd) return;
    app->nid.cbSize = sizeof(app->nid);
    app->nid.hWnd = app->trayWnd;
    app->nid.uID = 1;
    app->nid.uFlags = NIF_MESSAGE | NIF_TIP | NIF_ICON;
    app->nid.uCallbackMessage = WM_TRAY;
    app->nid.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(1));
    Shell_NotifyIconW(NIM_ADD, &app->nid);
    trayAdds++;
    lastTray = -1;
    lastTip.clear();
}

static int runKeyPresent() {
    HKEY key = nullptr;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run",
                      0, KEY_READ, &key) != ERROR_SUCCESS) return 0;
    int found = 0;
    for (DWORD i = 0; ; i++) {
        wchar_t name[256];
        DWORD n = 256, type = 0, cb = 0;
        if (RegEnumValueW(key, i, name, &n, nullptr, &type, nullptr, &cb) != ERROR_SUCCESS) break;
        for (DWORD k = 0; k < n; k++) {
            if (name[k] >= L'A' && name[k] <= L'Z') name[k] = wchar_t(name[k] - L'A' + L'a');
        }
        if (wcsstr(name, L"dereqina")) found = 1;
    }
    RegCloseKey(key);
    return found;
}

static LRESULT CALLBACK panelProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (wmTaskbarCreated && msg == wmTaskbarCreated && gApp) {
        Shell_NotifyIconW(NIM_DELETE, &gApp->nid);
        addTrayIcon(gApp);
        gApp->host.syncChrome();
        return 0;
    }
    auto* app = gApp;
    switch (msg) {
    case WM_LBUTTONDOWN: {
        POINT p; GetCursorPos(&p);
        int virtH = GetSystemMetrics(SM_CYVIRTUALSCREEN), virtY = GetSystemMetrics(SM_YVIRTUALSCREEN);
        app->pet.grab({double(p.x), desktopYUp(virtY, virtH, p.y)});
        SetCapture(hwnd);
        return 0;
    }
    case WM_MOUSEMOVE:
        if (app->pet.held) {
            POINT p; GetCursorPos(&p);
            int virtH = GetSystemMetrics(SM_CYVIRTUALSCREEN), virtY = GetSystemMetrics(SM_YVIRTUALSCREEN);
            app->pet.drag({double(p.x), desktopYUp(virtY, virtH, p.y)});
        }
        return 0;
    case WM_LBUTTONUP: {
        POINT p; GetCursorPos(&p);
        int virtH = GetSystemMetrics(SM_CYVIRTUALSCREEN), virtY = GetSystemMetrics(SM_YVIRTUALSCREEN);
        ReleaseCapture();
        app->pet.release(1, {double(p.x), desktopYUp(virtY, virtH, p.y)});
        return 0;
    }
    case WM_LBUTTONDBLCLK: {
        POINT p; GetCursorPos(&p);
        int virtH = GetSystemMetrics(SM_CYVIRTUALSCREEN), virtY = GetSystemMetrics(SM_YVIRTUALSCREEN);
        // Windows sends DBLCLK in place of the second button-down.
        Pt point{double(p.x), desktopYUp(virtY, virtH, p.y)};
        app->pet.grab(point);
        app->pet.release(2, point);
        return 0;
    }
    case WM_RBUTTONUP: showMenu(hwnd); return 0;
    case WM_NCHITTEST: {
        if (app->pass) return HTTRANSPARENT;
        POINT p{GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
        ScreenToClient(hwnd, &p);
        RECT r; GetClientRect(hwnd, &r);
        double nx = r.right ? double(p.x) / r.right : 0;
        double ny = r.bottom ? 1.0 - double(p.y) / r.bottom : 0;
        if (app->pet.visibleAlpha({nx * app->pet.panelW(), ny * app->pet.panelH()}) * 255 <= app->pet.pack.manifest.alphaThreshold)
            return HTTRANSPARENT;
        return HTCLIENT;
    }
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static LRESULT CALLBACK hoverProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_LBUTTONDOWN) {
        POINT p{GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
        int i = (p.x - 4) / 34;
        Product::hoverPress(gApp->pet.hoverMachine, i);
        SetCapture(hwnd);
        return 0;
    }
    if (msg == WM_LBUTTONUP) {
        POINT p{GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
        int i = (p.x - 4) / 34;
        RECT rc; GetClientRect(hwnd, &rc);
        bool inside = p.x >= 0 && p.y >= 0 && p.x < rc.right && p.y < rc.bottom;
        int activated = Product::hoverRelease(gApp->pet.hoverMachine, i, inside);
        ReleaseCapture();
        if (activated == 0) showMenu(hwnd);
        else if (activated == 1) gApp->pet.togglePass();
        else if (activated == 2) gApp->pet.toggleHide();
        else if (activated == 3) PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static void registerHotkeys(WinApp* app);
static bool captureHotkey(WinApp* app, bool pass);
static void showRecovery(WinApp* app);

static LRESULT CALLBACK trayProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_TRAY) {
        if (lp == WM_RBUTTONUP || lp == WM_LBUTTONUP) showMenu(hwnd);
        return 0;
    }
    if (msg == WM_NOTE) {
        auto* pack = reinterpret_cast<std::tuple<std::function<void(bool, ZZZNote, std::string)>, bool, ZZZNote, std::string>*>(lp);
        std::get<0>(*pack)(std::get<1>(*pack), std::get<2>(*pack), std::get<3>(*pack));
        delete pack;
        return 0;
    }
    if (msg == WM_HOTKEY) {
        if (wp == HOT_PASS && gApp->passHotkeyLive) gApp->pet.togglePass();
        if (wp == HOT_HIDE && gApp->hideHotkeyLive) gApp->pet.toggleHide();
        return 0;
    }
    if (msg == WM_RECOVER) {
        if (wp == 43) captureHotkey(gApp, true);
        else if (wp == 44) captureHotkey(gApp, false);
        else if (wp == 45) {
            gApp->pet.passHotkey = {};
            gApp->pet.hideHotkey = {};
            gApp->pet.savePrefs();
            registerHotkeys(gApp);
        } else showRecovery(gApp);
        return 0;
    }
    if (msg == WM_TIMER) {
        static double lastTick = 0;
        static std::vector<double> tickMs;
        double now = mono();
        if (gApp->quitAfter > 0 && resGdi0 < 0) {
            DWORD handles = 0;
            GetProcessHandleCount(GetCurrentProcess(), &handles);
            resGdi0 = int(GetGuiResources(GetCurrentProcess(), GR_GDIOBJECTS));
            resUser0 = int(GetGuiResources(GetCurrentProcess(), GR_USEROBJECTS));
            resHandle0 = int(handles);
        }
        if (gApp->quitAfter > 0 && lastTick > 0) tickMs.push_back((now - lastTick) * 1000.0);
        lastTick = now;
        gApp->pet.tick();
        if (gApp->talking && IsWindowVisible(gApp->hint)) {
            auto& surface = gApp->hintSurf;
            auto box = Rules::bubble(gApp->pet.position, gApp->pet.screen.visible, surface.w, surface.h);
            if (!box || !gApp->pet.interactive() || gApp->pet.refuge) ShowWindow(gApp->hint, SW_HIDE);
            else {
                int x = int(box->x);
                int y = desktopYDown(GetSystemMetrics(SM_YVIRTUALSCREEN), GetSystemMetrics(SM_CYVIRTUALSCREEN), box->maxY());
                if (x != surface.x || y != surface.y) {
                    SetWindowPos(gApp->hint, nullptr, x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
                    surface.x = x;
                    surface.y = y;
                }
            }
        }
        if (gApp->hint && gApp->hintUntil > 0 && now >= gApp->hintUntil) {
            ShowWindow(gApp->hint, SW_HIDE);
            if (gApp->hintCheck) std::fprintf(stderr, "hint hidden\n");
            gApp->hintUntil = 0;
        }
        if (wp == 2) gApp->pet.refreshActivity();
        if (gApp->recoverEvent && WaitForSingleObject(gApp->recoverEvent, 0) == WAIT_OBJECT_0)
            showRecovery(gApp);
        if (gApp->quitAfter > 0 && now - gApp->start >= gApp->quitAfter) {
            if (!tickMs.empty()) {
                auto gaps = tickMs;
                std::sort(gaps.begin(), gaps.end());
                auto at = [&](double p) {
                    size_t i = size_t(p * double(gaps.size() - 1));
                    return gaps[i];
                };
                std::fprintf(stderr, "tick ms n=%zu p50=%.1f p95=%.1f p99=%.1f max=%.1f\n",
                             gaps.size(), at(0.50), at(0.95), at(0.99), gaps.back());
                std::fprintf(stderr, "present full=%d move=%d skip=%d tray=%d\n",
                             fullPresents, movePresents, skipPresents, trayModifies);
                std::fprintf(stderr, "frame ext=%d rect=%d trayAdd=%d monitors=%d runkey=%d hintpx=%d\n",
                             frameExtended, frameRect, trayAdds, GetSystemMetrics(SM_CMONITORS),
                             runKeyPresent(), hintTextPx);
                DWORD handles = 0;
                GetProcessHandleCount(GetCurrentProcess(), &handles);
                std::fprintf(stderr, "res gdi=%d->%lu user=%d->%lu handles=%d->%lu\n",
                             resGdi0, GetGuiResources(GetCurrentProcess(), GR_GDIOBJECTS),
                             resUser0, GetGuiResources(GetCurrentProcess(), GR_USEROBJECTS),
                             resHandle0, handles);
            }
            PostQuitMessage(0);
        }
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static HWND makeLayered(const wchar_t* cls, const wchar_t* title, WNDPROC proc) {
    WNDCLASSW wc{};
    wc.lpfnWndProc = proc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = cls;
    wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
    wc.style = CS_DBLCLKS;
    RegisterClassW(&wc);
    DWORD ex = WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
    if (wcscmp(cls, L"Dereqina3DHint") == 0) ex |= WS_EX_TRANSPARENT;
    return CreateWindowExW(ex, cls, title, WS_POPUP, 0, 0, 144, 156, nullptr, nullptr, wc.hInstance, nullptr);
}

static unsigned winMods() {
    unsigned mods = 0;
    if (GetAsyncKeyState(VK_MENU) & 0x8000) mods |= Safety::WinAlt;
    if ((GetAsyncKeyState(VK_LWIN) | GetAsyncKeyState(VK_RWIN)) & 0x8000) mods |= Safety::WinSuper;
    if (GetAsyncKeyState(VK_SHIFT) & 0x8000) mods |= Safety::WinShift;
    if (GetAsyncKeyState(VK_CONTROL) & 0x8000) mods |= Safety::WinControl;
    return mods;
}

static void unregisterHotkeys(WinApp* app) {
    if (!app->trayWnd) return;
    UnregisterHotKey(app->trayWnd, HOT_PASS);
    UnregisterHotKey(app->trayWnd, HOT_HIDE);
    app->passHotkeyLive = false;
    app->hideHotkeyLive = false;
}

static UINT winModFlags(unsigned mods) {
    UINT out = 0;
    if (mods & Safety::WinAlt) out |= MOD_ALT;
    if (mods & Safety::WinSuper) out |= MOD_WIN;
    if (mods & Safety::WinShift) out |= MOD_SHIFT;
    if (mods & Safety::WinControl) out |= MOD_CONTROL;
    return out;
}

static void registerHotkeys(WinApp* app) {
    unregisterHotkeys(app);
    std::string passErr, hideErr;
    bool passOK = false, hideOK = false;
    if (app->pet.passHotkey.assigned) {
        if (Safety::conflictsWithSystem(Safety::Platform::Windows, app->pet.passHotkey.key, app->pet.passHotkey.modifiers))
            passErr = "這個組合與系統快捷鍵衝突，未註冊。";
        else if (!RegisterHotKey(app->trayWnd, HOT_PASS, winModFlags(app->pet.passHotkey.modifiers), UINT(app->pet.passHotkey.key)))
            passErr = "快捷鍵註冊失敗，可能已被其他程式占用。";
        else passOK = true;
    }
    if (app->pet.hideHotkey.assigned) {
        if (Safety::conflictsWithSystem(Safety::Platform::Windows, app->pet.hideHotkey.key, app->pet.hideHotkey.modifiers))
            hideErr = "這個組合與系統快捷鍵衝突，未註冊。";
        else if (!RegisterHotKey(app->trayWnd, HOT_HIDE, winModFlags(app->pet.hideHotkey.modifiers), UINT(app->pet.hideHotkey.key)))
            hideErr = "快捷鍵註冊失敗，可能已被其他程式占用。";
        else hideOK = true;
    }
    app->passHotkeyLive = passOK;
    app->hideHotkeyLive = hideOK;
    app->pet.applyHotkeyRegistration(passOK, hideOK, passErr, hideErr);
    app->hotkeyError.clear();
    if (app->pet.passHotkey.assigned && !passOK) app->hotkeyError += "穿透快捷鍵：" + passErr + " ";
    if (app->pet.hideHotkey.assigned && !hideOK) app->hotkeyError += "收起快捷鍵：" + hideErr;
}

static bool captureHotkey(WinApp* app, bool pass) {
    MessageBoxW(app->trayWnd, L"請在接下來的對話框按下新的快捷鍵。先按確定，然後按下組合鍵。", L"設定快捷鍵", MB_OK);
    for (int i = 0; i < 200; i++) {
        Sleep(20);
        unsigned mods = winMods();
        if (!mods) continue;
        for (UINT key = 'A'; key <= 'Z'; key++) {
            if (GetAsyncKeyState(int(key)) & 0x8000) {
                Safety::HotkeyChord chord{true, key, mods, false, Safety::conflictsWithSystem(Safety::Platform::Windows, key, mods),
                                          Safety::windowsLabel(key, mods)};
                if (pass) app->pet.passHotkey = chord;
                else app->pet.hideHotkey = chord;
                app->pet.savePrefs();
                registerHotkeys(app);
                if (!app->hotkeyError.empty())
                    MessageBoxW(app->trayWnd, W(app->hotkeyError).c_str(), L"快捷鍵未生效", MB_OK | MB_ICONWARNING);
                return true;
            }
        }
    }
    return false;
}

static void showRecovery(WinApp* app) {
    std::wstring text = W(app->pet.recoverySummary());
    if (!app->hotkeyError.empty()) text += L"\n" + W(app->hotkeyError);
    int cmd = MessageBoxW(app->trayWnd, (text + L"\n\n是：顯示角色\n否：恢復互動\n取消：關閉此提示").c_str(),
                          L"德蕾琪娜 3D · 恢復控制", MB_YESNOCANCEL | MB_ICONINFORMATION);
    if (cmd == IDYES && !app->pet.recoverShowCharacter())
        MessageBoxW(app->trayWnd, W(app->pet.recoverySummary()).c_str(), L"仍在避讓", MB_OK | MB_ICONINFORMATION);
    else if (cmd == IDNO && !app->pet.recoverInteraction())
        MessageBoxW(app->trayWnd, W(app->pet.recoverySummary()).c_str(), L"仍在穿透", MB_OK | MB_ICONINFORMATION);
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    bool selfTest = false, hintCheck = false;
    std::wstring packW, extrasW;
    double quitAfter = 0;
    for (int i = 1; i < argc; i++) {
        std::wstring a = argv[i];
        if (a == L"--self-test" || a == L"--check-masks") selfTest = true;
        else if (a == L"--version") { std::printf("DereqinaPet %s (Windows)\n", DEREQINA_VERSION); return 0; }
        else if (a == L"--pack" && i + 1 < argc) packW = argv[++i];
        else if (a == L"--extras" && i + 1 < argc) extrasW = argv[++i];
        else if (a == L"--quit-after" && i + 1 < argc) quitAfter = _wtof(argv[++i]);
        else if (a == L"--hint-check") hintCheck = true;
    }
    LocalFree(argv);
    std::wstring dir = exeDir();
    if (packW.empty()) {
        if (dirExists(dir + L"\\pack")) packW = dir + L"\\pack";
        else if (dirExists(dir + L"\\Resources\\pack")) packW = dir + L"\\Resources\\pack";
        else packW = dir + L"\\..\\macos\\pack";
    }
    if (extrasW.empty()) {
        extrasW = packW;
        auto slash = extrasW.find_last_of(L"\\/");
        extrasW = (slash == std::wstring::npos ? L"." : extrasW.substr(0, slash)) + L"\\Extras";
        if (!dirExists(extrasW)) extrasW = dir + L"\\Extras";
    }
    if (selfTest) {
        Companion pet;
        if (!pet.loadPack(U(packW), U(extrasW))) {
            std::fprintf(stderr, "ERROR: %s\n", pet.pack.error.c_str());
            return 1;
        }
        std::string report = pet.selfTest();
        if (report.rfind("ERROR:", 0) == 0) { std::fputs(report.c_str(), stderr); return 1; }
        std::fputs(report.c_str(), stdout);
        return 0;
    }

    bool probe = quitAfter > 0 || hintCheck;
    HANDLE mutex = CreateMutexW(nullptr, TRUE, probe ? L"Local\\Dereqina3DQuitAfter" : L"Local\\Dereqina3D");
    DWORD mutexErr = GetLastError();
    HANDLE recover = CreateEventW(nullptr, FALSE, FALSE, probe ? L"Local\\Dereqina3DQuitAfterRecover" : L"Local\\Dereqina3DRecover");
    if (mutexErr == ERROR_ALREADY_EXISTS) {
        if (!probe) {
            HANDLE existing = OpenEventW(EVENT_MODIFY_STATE, FALSE, L"Local\\Dereqina3DRecover");
            if (existing) { SetEvent(existing); CloseHandle(existing); }
        }
        if (recover) CloseHandle(recover);
        if (mutex) CloseHandle(mutex);
        return 0;
    }

    WinApp app;
    gApp = &app;
    app.host.app = &app;
    app.pet.host = &app.host;
    app.mutex = mutex;
    app.recoverEvent = recover;
    app.pet.platform = Safety::Platform::Windows;
    app.quitAfter = quitAfter;
    app.hintCheck = hintCheck;
    app.start = mono();
    if (!app.pet.loadPack(U(packW), U(extrasW))) {
        MessageBoxW(nullptr, W(app.pet.pack.error).c_str(), L"無法開啟影格包", MB_ICONERROR);
        return 1;
    }
    app.pet.loadPrefs(app.host.configDir() + "\\settings.json");
    app.pet.loadDialoguePreferences();
    if (app.pet.packFallbackNotice) {
        int choice = MessageBoxW(nullptr, W(Polish::packFallbackMessage(app.pet.packError)).c_str(),
                                 L"影格包無法使用", MB_YESNO | MB_ICONWARNING);
        if (choice == IDYES) app.pet.restoreBuiltinPack();
        else app.pet.restoreBuiltinPack();
        app.pet.packFallbackNotice = false;
    }
    app.pet.start(mono());

    app.panel = makeLayered(L"Dereqina3DPanel", L"德蕾琪娜 3D", panelProc);
    app.hover = makeLayered(L"Dereqina3DHover", L"德蕾琪娜工具列", hoverProc);
    app.hint = makeLayered(L"Dereqina3DHint", L"德蕾琪娜提示", DefWindowProcW);
    app.host.place(app.pet.position);
    ShowWindow(app.panel, SW_SHOWNOACTIVATE);

    WNDCLASSW tw{};
    tw.lpfnWndProc = trayProc;
    tw.hInstance = GetModuleHandleW(nullptr);
    tw.lpszClassName = L"Dereqina3DTray";
    RegisterClassW(&tw);
    app.trayWnd = CreateWindowW(L"Dereqina3DTray", L"tray", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr, tw.hInstance, nullptr);
    wmTaskbarCreated = RegisterWindowMessageW(L"TaskbarCreated");
    addTrayIcon(&app);
    registerHotkeys(&app);
    if (app.hintCheck) {
        app.host.showHint("提示文字檢查", "info", 2, false, 1);
        if (wmTaskbarCreated) SendMessageW(app.panel, wmTaskbarCreated, 0, 0);
    }
    if (app.pet.hotkeyUpgradeNotice || !app.hotkeyError.empty()) {
        std::string msg = app.pet.hotkeyUpgradeNotice
            ? "先前的預設快捷鍵可能與系統衝突或註冊失敗，請從系統匣選單重新指定。"
            : app.hotkeyError;
        app.host.showHint(msg, "info", 6, false, 1);
        app.pet.hotkeyUpgradeNotice = false;
    }
    app.pet.refreshActivity();
    SetTimer(app.trayWnd, 1, 33, nullptr);
    SetTimer(app.trayWnd, 2, 1000, nullptr);
    MSG msg;
    while (GetMessageW(&msg, nullptr, 0, 0)) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    KillTimer(app.trayWnd, 1);
    KillTimer(app.trayWnd, 2);
    if (app.quitAfter <= 0) app.pet.savePrefs();
    Shell_NotifyIconW(NIM_DELETE, &app.nid);
    unregisterHotkeys(&app);
    if (app.panel) DestroyWindow(app.panel);
    if (app.hover) DestroyWindow(app.hover);
    if (app.hint) DestroyWindow(app.hint);
    if (app.trayWnd) DestroyWindow(app.trayWnd);
    HANDLE ev = app.recoverEvent;
    app.recoverEvent = nullptr;
    if (ev) { SetEvent(ev); CloseHandle(ev); }
    if (app.mutex) { ReleaseMutex(app.mutex); CloseHandle(app.mutex); }
    gApp = nullptr;
    return 0;
}

int main() { return wWinMain(GetModuleHandleW(nullptr), nullptr, GetCommandLineW(), SW_SHOW); }
