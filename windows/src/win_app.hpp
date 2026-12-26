#pragma once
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

inline std::wstring W(const std::string& s) {
    if (s.empty()) return L"";
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), nullptr, 0);
    std::wstring w(n, 0);
    MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), &w[0], n);
    return w;
}
inline std::string U(const std::wstring& w) {
    if (w.empty()) return "";
    int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), int(w.size()), nullptr, 0, nullptr, nullptr);
    std::string s(n, 0);
    WideCharToMultiByte(CP_UTF8, 0, w.data(), int(w.size()), &s[0], n, nullptr, nullptr);
    return s;
}

inline double mono() {
    using clock = std::chrono::steady_clock;
    static auto t0 = clock::now();
    return std::chrono::duration<double>(clock::now() - t0).count();
}

inline std::wstring exeDir() {
    wchar_t buf[MAX_PATH];
    GetModuleFileNameW(nullptr, buf, MAX_PATH);
    std::wstring p(buf);
    auto i = p.find_last_of(L"\\/");
    return i == std::wstring::npos ? L"." : p.substr(0, i);
}

inline bool dirExists(const std::wstring& p) {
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
    std::string packsDir() override { return configDir() + "\\packs"; }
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
    bool animationTimer = false;
    void syncAnimationTimer();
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
    std::vector<std::string> menuPackIds;
};

inline constexpr UINT_PTR animationId = 1, activityId = 2;
extern WinApp* gApp;
inline constexpr UINT WM_TRAY = WM_APP + 1;
inline constexpr UINT WM_NOTE = WM_APP + 2;
inline constexpr UINT WM_RECOVER = WM_APP + 3;
inline constexpr int HOT_PASS = 1;
inline constexpr int HOT_HIDE = 2;

extern int fullPresents, movePresents, skipPresents, trayModifies;
extern int resGdi0, resUser0, resHandle0;
extern int trayAdds, hintTextPx, lastTray;
extern int frameExtended, frameRect;
extern std::wstring lastTip;
extern UINT wmTaskbarCreated;
BOOL CALLBACK monitorEnum(HMONITOR mon, HDC, LPRECT, LPARAM lp);
bool looksLikeGame(const std::string& path, const std::string& title);
bool windowFrame(HWND hwnd, RECT& r);
BOOL CALLBACK enumWins(HWND hwnd, LPARAM lp);
Surface* surfaceFor(WinApp* app, HWND hwnd);
void ensureSurface(Surface& s, int w, int h);
void present(WinApp* app, HWND hwnd, const Canvas& c, int x, int y);
void setTransparent(HWND hwnd, bool pass);
void paintHintText(Canvas& c, HFONT font, const std::wstring& text, int left);
Product::StatusInput winStatus();
bool promptText(HWND owner, const wchar_t* title, const wchar_t* hint);
void promptHoYoLAB(HWND hwnd);
void unlinkHoYoLABFromUI(HWND hwnd);
void promptManualEnergy(HWND hwnd);
void chooseExternalPack(HWND hwnd);
void showSettings(HWND hwnd);
void showMenu(HWND hwnd);
void addTrayIcon(WinApp* app);
int runKeyPresent();
LRESULT CALLBACK panelProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp);
LRESULT CALLBACK hoverProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp);
LRESULT CALLBACK trayProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp);
HWND makeLayered(const wchar_t* cls, const wchar_t* title, WNDPROC proc);
void registerHotkeys(WinApp* app);
bool captureHotkey(WinApp* app, bool pass);
void unregisterHotkeys(WinApp* app);
void showRecovery(WinApp* app);
