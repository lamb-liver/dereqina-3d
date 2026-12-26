#include "win_app.hpp"

double WinHost::uptime() { return mono(); }
double WinHost::unixNow() { return double(time(nullptr)); }
Pt WinHost::cursor() {
    POINT p; GetCursorPos(&p);
    int sh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    int sy = GetSystemMetrics(SM_YVIRTUALSCREEN);
    return {double(p.x), desktopYUp(sy, sh, p.y)};
}
int WinHost::buttons() { return (GetAsyncKeyState(VK_LBUTTON) & 0x8000) ? 1 : 0; }

BOOL CALLBACK monitorEnum(HMONITOR mon, HDC, LPRECT, LPARAM lp) {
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

bool looksLikeGame(const std::string& path, const std::string& title) {
    std::string p = path, t = title;
    for (auto& c : p) if (c >= 'A' && c <= 'Z') c = char(c - 'A' + 'a');
    for (auto& c : t) if (c >= 'A' && c <= 'Z') c = char(c - 'A' + 'a');
    return p.find("steamapps\\common") != std::string::npos || p.find("steamapps/common") != std::string::npos ||
           p.find("zenlesszonezero") != std::string::npos || p.find("league of legends") != std::string::npos ||
           t.find("絕區零") != std::string::npos || t.find("zenless") != std::string::npos;
}


bool windowFrame(HWND hwnd, RECT& r) {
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

BOOL CALLBACK enumWins(HWND hwnd, LPARAM lp) {
    auto* pack = reinterpret_cast<std::pair<std::vector<ActivityWindow>*, std::map<DWORD, std::string>>*>(lp);
    auto* out = pack->first;
    if (!IsWindowVisible(hwnd) || hwnd == gApp->panel || hwnd == gApp->hover || hwnd == gApp->hint) return TRUE;
    // A desktop host can span all monitors and share Explorer's PID.
    // Exclude only its HWND class, not other foreground Explorer windows.
    wchar_t cls[128]{};
    if (GetClassNameW(hwnd, cls, 128) && desktopBackgroundClass(cls)) return TRUE;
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
    wchar_t cls[128]{}; GetClassNameW(f, cls, 128);
    std::wstring c(cls);
    return c == L"Shell_TrayWnd" || desktopBackgroundClass(c) || c == L"DV2ControlHost";
}
bool WinHost::classifyGame(const ActivityWindow& w) { return w.game; }
bool WinHost::onBattery() {
    SYSTEM_POWER_STATUS st{};
    if (!GetSystemPowerStatus(&st)) return false;
    return st.ACLineStatus == 0;
}


Surface* surfaceFor(WinApp* app, HWND hwnd) {
    if (hwnd == app->hover) return &app->hoverSurf;
    if (hwnd == app->hint) return &app->hintSurf;
    return &app->panelSurf;
}

void ensureSurface(Surface& s, int w, int h) {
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

void present(WinApp* app, HWND hwnd, const Canvas& c, int x, int y) {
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
void WinApp::syncAnimationTimer() {
    if (!trayWnd) return;
    const bool visible = !pet.shielded.value_or(false);
    if (visible == animationTimer) return;
    if (!visible) {
        KillTimer(trayWnd, animationId);
        animationTimer = false;
        return;
    }
    // Never advance a motion by the time spent hidden. The activity timer retries on failure.
    pet.previousTime = host.uptime();
    pet.lastDrawnIndex = -1;
    animationTimer = SetTimer(trayWnd, animationId, 33, nullptr) != 0;
}

void WinHost::setVisible(bool visible) {
    app->syncAnimationTimer();
    if (app->panel) ShowWindow(app->panel, visible ? SW_SHOWNOACTIVATE : SW_HIDE);
    if (!visible) hideChrome();
}
void setTransparent(HWND hwnd, bool pass) {
    if (!hwnd) return;
    LONG ex = GetWindowLongW(hwnd, GWL_EXSTYLE);
    LONG next = pass ? (ex | WS_EX_TRANSPARENT) : (ex & ~WS_EX_TRANSPARENT);
    if (next != ex) SetWindowLongW(hwnd, GWL_EXSTYLE, next);
}
void WinHost::setPassThrough(bool pass) {
    app->pass = pass;
    setTransparent(app->panel, pass);
    setTransparent(app->hint, true);
    // A miss on the character mask is local to the panel. syncChrome owns
    // toolbar hit testing, including explicit and timed pass-through.
}
void WinHost::requestRedraw() {
    if (!app->panel || !IsWindowVisible(app->panel)) return;
    app->pet.render(app->canvas);
    Canvas& c = app->canvas;
    RECT r; GetWindowRect(app->panel, &r);
    present(app, app->panel, c, r.left, r.top);
}
void paintHintText(Canvas& c, HFONT font, const std::wstring& text, int left) {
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
    showHint(text, notice ? "dialogueNotice" : "dialogue", notice ? 6 : 3.2, false, 1);
    (void)battery;
    return app->talking;
}

static const wchar_t* hintFontFamily(bool dialogue) {
    if (dialogue) {
        // FR_PRIVATE limits registration to this process, including on portable installs.
        static const bool loaded = AddFontResourceExW(
            (exeDir() + L"\\fonts\\NaikaiFont-Regular.ttf").c_str(), FR_PRIVATE, nullptr) > 0;
        if (loaded) return L"NaikaiFont";
    }
    return L"Microsoft JhengHei UI";
}

void WinHost::showHint(const std::string& text, const std::string& glyph, double seconds, bool battery, double frac) {
    if (!app->hint) return;
    std::wstring ws = W(text);
    int left = battery ? 30 : 12;
    HFONT font = CreateFontW(-16, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                              OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY,
                              DEFAULT_PITCH | FF_DONTCARE, hintFontFamily(glyph == "dialogue"));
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
    app->talking = glyph == "dialogue" || glyph == "dialogueNotice";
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
    const bool visible = app->hover && IsWindowVisible(app->hover) && GetWindowRect(app->hover, &hr);
    const bool onBar = visible && PtInRect(&hr, p);
    if (keepHoverPosition(visible, onBar, GetCapture() == app->hover)) {
        hx = hr.left;
        hy = hr.top;
    }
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
    if (show && app->hover) {
        setTransparent(app->hover, overlay.hoverIgnoresMouse);
        if (!visible || hr.left != hx || hr.top != hy) {
            Canvas c; c.resize(Product::kHoverBarWidth, Product::kHoverBarHeight);
            drawHoverBar(c, -1, app->pet.passThrough());
            present(app, app->hover, c, hx, hy);
            ShowWindow(app->hover, SW_SHOWNOACTIVATE);
        }
    } else if (visible) {
        ShowWindow(app->hover, SW_HIDE);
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
    CreateDirectoryW((dir + L"\\packs").c_str(), nullptr);
    return U(dir);
}

std::wstring credTarget(const std::string& account) {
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
