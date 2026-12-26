#include "win_app.hpp"
#include <filesystem>

void showMenu(HWND hwnd) {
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
    HMENU packs = CreatePopupMenu();
    auto currentId = gApp->pet.currentPackId.empty() ? std::string("dereqina") : gApp->pet.currentPackId;
    AppendMenuW(packs, MF_STRING | (currentId == "dereqina" ? MF_CHECKED : 0), 100, L"德蕾琪娜");
    gApp->menuPacks = {gApp->pet.builtinListing()};
    for (const auto& note : {gApp->pet.packProgress, gApp->pet.packError, gApp->pet.dialogueError})
        if (!note.empty()) AppendMenuW(packs, MF_STRING | MF_GRAYED, 0, W(note).c_str());
    int packCmd = 101;
    for (auto& pack : gApp->pet.listCharacterPacks()) {
        if (!pack.problem.empty()) {
            AppendMenuW(packs, MF_STRING | MF_GRAYED, 0, W(pack.problem).c_str());
            continue;
        }
        if (packCmd > 180) break;
        gApp->menuPacks.push_back(pack);
        AppendMenuW(packs, MF_STRING | (currentId == pack.id ? MF_CHECKED : 0), packCmd++, W(pack.title()).c_str());
    }
    AppendMenuW(packs, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(packs, MF_STRING, 181, L"打開角色包資料夾");
    AppendMenuW(m, MF_POPUP, reinterpret_cast<UINT_PTR>(packs), L"角色包");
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
    case 39: pet.requestPack(pet.builtinListing()); break;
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
        auto path = W(pet.dialogueFilePath());
        if (!pet.prepareDialogueFile() ||
            reinterpret_cast<INT_PTR>(ShellExecuteW(hwnd, L"open", path.c_str(), nullptr, nullptr, SW_SHOWNORMAL)) <= 32)
            MessageBoxW(hwnd, L"無法開啟台詞檔，請檢查檔案與權限", L"對話台詞", MB_OK | MB_ICONWARNING);
        break;
    }
    case 74: pet.selectDialogue(false); break;
    case 75: pet.selectDialogue(true); break;
    case 100: pet.requestPack(pet.builtinListing()); break;
    case 181: {
        auto dir = pet.packsRoot();
        std::filesystem::create_directories(std::filesystem::u8path(dir));
        ShellExecuteW(hwnd, L"open", W(dir).c_str(), nullptr, nullptr, SW_SHOWNORMAL);
        break;
    }
    case 70: showSettings(hwnd); break;
    case 71: pet.seenIntro = false; pet.introAt = 0; pet.maybeShowIntro(pet.host->uptime()); break;
    case 72:
        if (MessageBoxW(hwnd, W(Product::resetConfirmationText()).c_str(), L"重設為預設值？", MB_OKCANCEL | MB_ICONQUESTION) == IDOK)
            pet.resetToDefaults();
        break;
    case 99: PostQuitMessage(0); break;
    default:
        if (cmd >= 101 && cmd <= 180) {
            int index = cmd - 100;
            if (index >= 0 && index < int(gApp->menuPacks.size()))
                pet.requestPack(gApp->menuPacks[size_t(index)]);
        }
        break;
    }
}

void addTrayIcon(WinApp* app) {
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

int runKeyPresent() {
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

