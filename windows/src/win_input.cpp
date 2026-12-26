#include "win_app.hpp"

LRESULT CALLBACK panelProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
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

LRESULT CALLBACK hoverProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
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

void registerHotkeys(WinApp* app);
bool captureHotkey(WinApp* app, bool pass);
void showRecovery(WinApp* app);

LRESULT CALLBACK trayProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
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
        // KillTimer does not remove WM_TIMER messages already in the queue.
        if (wp != activityId && (wp != animationId || !gApp->animationTimer)) return 0;
        auto& selecting = gApp->pet;
        selecting.pollPack();
        if (selecting.manualPackPending && selecting.packProgress.empty()) {
            selecting.manualPackPending = false;
            if (!selecting.packError.empty() &&
                MessageBoxW(hwnd, W(Polish::packFallbackMessage(selecting.packError)).c_str(),
                            L"未更換影格包", MB_YESNO | MB_ICONWARNING) == IDYES)
                selecting.requestPack(selecting.builtinListing());
        }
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
        if (wp == activityId) {
            // Reminders, timed hiding and fullscreen detection must survive suspension.
            gApp->pet.refreshActivity();
            gApp->syncAnimationTimer();
            if (!gApp->animationTimer) lastTick = 0;
        } else {
            if (gApp->quitAfter > 0 && lastTick > 0) tickMs.push_back((now - lastTick) * 1000.0);
            lastTick = now;
            gApp->pet.tick();
        }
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

HWND makeLayered(const wchar_t* cls, const wchar_t* title, WNDPROC proc) {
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

unsigned winMods() {
    unsigned mods = 0;
    if (GetAsyncKeyState(VK_MENU) & 0x8000) mods |= Safety::WinAlt;
    if ((GetAsyncKeyState(VK_LWIN) | GetAsyncKeyState(VK_RWIN)) & 0x8000) mods |= Safety::WinSuper;
    if (GetAsyncKeyState(VK_SHIFT) & 0x8000) mods |= Safety::WinShift;
    if (GetAsyncKeyState(VK_CONTROL) & 0x8000) mods |= Safety::WinControl;
    return mods;
}

void unregisterHotkeys(WinApp* app) {
    if (!app->trayWnd) return;
    UnregisterHotKey(app->trayWnd, HOT_PASS);
    UnregisterHotKey(app->trayWnd, HOT_HIDE);
    app->passHotkeyLive = false;
    app->hideHotkeyLive = false;
}

UINT winModFlags(unsigned mods) {
    UINT out = 0;
    if (mods & Safety::WinAlt) out |= MOD_ALT;
    if (mods & Safety::WinSuper) out |= MOD_WIN;
    if (mods & Safety::WinShift) out |= MOD_SHIFT;
    if (mods & Safety::WinControl) out |= MOD_CONTROL;
    return out;
}

void registerHotkeys(WinApp* app) {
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

bool captureHotkey(WinApp* app, bool pass) {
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

void showRecovery(WinApp* app) {
    std::wstring text = W(app->pet.recoverySummary());
    if (!app->hotkeyError.empty()) text += L"\n" + W(app->hotkeyError);
    int cmd = MessageBoxW(app->trayWnd, (text + L"\n\n是：顯示角色\n否：恢復互動\n取消：關閉此提示").c_str(),
                          L"德蕾琪娜 3D · 恢復控制", MB_YESNOCANCEL | MB_ICONINFORMATION);
    if (cmd == IDYES && !app->pet.recoverShowCharacter())
        MessageBoxW(app->trayWnd, W(app->pet.recoverySummary()).c_str(), L"仍在避讓", MB_OK | MB_ICONINFORMATION);
    else if (cmd == IDNO && !app->pet.recoverInteraction())
        MessageBoxW(app->trayWnd, W(app->pet.recoverySummary()).c_str(), L"仍在穿透", MB_OK | MB_ICONINFORMATION);
}
