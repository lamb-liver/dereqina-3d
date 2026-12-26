#include "win_app.hpp"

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
            std::fprintf(stderr, "ERROR: %s\n", pet.packError.c_str());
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
    app.syncAnimationTimer();
    if (!app.trayWnd || !SetTimer(app.trayWnd, activityId, 1000, nullptr)) {
        MessageBoxW(app.panel, L"無法啟動背景計時器，請重新開啟桌寵。", L"德蕾琪娜", MB_ICONERROR);
        PostQuitMessage(1);
    }
    MSG msg{};
    while (GetMessageW(&msg, nullptr, 0, 0)) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    KillTimer(app.trayWnd, animationId);
    KillTimer(app.trayWnd, activityId);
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
    return int(msg.wParam);
}

int main() { return wWinMain(GetModuleHandleW(nullptr), nullptr, GetCommandLineW(), SW_SHOW); }
