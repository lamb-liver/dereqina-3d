#include "win_app.hpp"
#include <psapi.h>
#include <cstdio>


// Run from an extracted build with pack/ and Extras/. No daily preferences or accounts.
struct BenchHost : WinHost {
    std::string configDir() override { return U(exeDir() + L"\\bench-empty"); }
    Pt cursor() override { return {-9999, -9999}; }
};
static double cpu() {
    FILETIME a,b,k,u;
    GetProcessTimes(GetCurrentProcess(),&a,&b,&k,&u);
    return (double(k.dwHighDateTime+u.dwHighDateTime)*4294967296.0 + k.dwLowDateTime+u.dwLowDateTime)*1e-7;
}
int main() {
    WinApp app;
    BenchHost host;
    gApp = &app;
    app.host.app = host.app = &app;
    auto& pet = app.pet;
    pet.host = &host;
    pet.platform = Safety::Platform::Windows;
    auto begin = mono();
    if (!pet.loadPack(U(exeDir()+L"\\pack"),U(exeDir()+L"\\Extras"))) return 1;
    printf("load_ms %.2f\n",(mono()-begin)*1000);
    pet.fakeClock = Companion::LocalClock{2026,12,26,12,0};
    pet.seenIntro = true;
    pet.start(mono());
    pet.mode = CompanionMode::Stay;
    pet.nextLifeAt = 1e9;
    pet.avoidFullscreen = false;
    app.panel = makeLayered(L"BenchPanel",L"QA",panelProc);
    app.hover = makeLayered(L"BenchHover",L"QA",hoverProc);
    app.hint = makeLayered(L"BenchHint",L"QA",DefWindowProcW);
    host.place(pet.position);
    ShowWindow(app.panel,SW_SHOWNOACTIVATE);
    WNDCLASSW wc{};
    wc.lpfnWndProc = trayProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = L"BenchTray";
    RegisterClassW(&wc);
    app.trayWnd = CreateWindowW(wc.lpszClassName,L"",0,0,0,0,0,HWND_MESSAGE,nullptr,wc.hInstance,nullptr);
    if (!app.panel || !app.trayWnd || !SetTimer(app.trayWnd,2,1000,nullptr)) return 2;
#ifdef BASELINE
    SetTimer(app.trayWnd,1,33,nullptr);
#else
    app.syncAnimationTimer();
#endif
    int frames=0,activities=0;
    auto pump = [&](double sec) {
        double end=mono()+sec;
        while(mono()<end) {
            MSG msg;
            while(PeekMessageW(&msg,nullptr,0,0,PM_REMOVE)) {
                if(msg.hwnd==app.trayWnd && msg.message==WM_TIMER) {
                    frames+=msg.wParam==1;
                    activities+=msg.wParam==2;
                }
                TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
            MsgWaitForMultipleObjects(0,nullptr,FALSE,10,QS_ALLINPUT);
        }
    };
    auto sample = [&](const char* stage, double seconds) {
        frames=activities=0;
        int full=fullPresents;
        double t=mono(),c=cpu();
        pump(seconds);
        PROCESS_MEMORY_COUNTERS_EX m{};
        GetProcessMemoryInfo(GetCurrentProcess(),(PROCESS_MEMORY_COUNTERS*)&m,sizeof m);
        printf("%s sec=%.2f animation=%d activity=%d presents=%d cpu_ms=%.1f private_MiB=%.2f ws_MiB=%.2f visible=%d\n",
            stage,mono()-t,frames,activities,fullPresents-full,(cpu()-c)*1000,
            m.PrivateUsage/1048576.,m.WorkingSetSize/1048576.,IsWindowVisible(app.panel));
        fflush(stdout);
    };
    pump(3);
    sample("idle",6);
    if(!frames || !IsWindowVisible(app.panel)) return 3;
    pet.toggleHide();
    pump(.2);
    int before=fullPresents;
    sample("hidden",6);
    if(IsWindowVisible(app.panel)||activities<5||before!=fullPresents) return 4;
#ifndef BASELINE
    if(frames) return 5;
#endif
    double wake=mono();
    if(!pet.recoverShowCharacter()) return 6;
    while(fullPresents==before && mono()-wake<1) pump(.01);
    printf("wake_ms %.1f\n",1000*(mono()-wake));
    sample("restored",2);
    if(!frames || !IsWindowVisible(app.panel) || fullPresents==before) return 7;
#ifndef BASELINE
    for(int i=0;i<100;i++) {
        pet.toggleHide();
        if(app.animationTimer) return 8;
        SendMessageW(app.trayWnd,WM_TIMER,animationId,0);
        if(!pet.recoverShowCharacter() || !app.animationTimer) return 9;
    }
    pet.remind("rest",.02,true);
    pet.hideFor(.03);
    // Expiry is polled once per second, followed by the fullscreen clear grace period.
    double hiddenAt = mono();
    while (mono() - hiddenAt < 9 && (!pet.reminderDelivered || !app.animationTimer))
        pump(.05);
    printf("timed_restore_ms %.1f delivered=%d active=%d\n",
           1000*(mono()-hiddenAt),int(pet.reminderDelivered),int(app.animationTimer));
    if(!pet.reminderDelivered || !pet.reminderKind.empty()) return 11;
    if(!IsWindowVisible(app.panel)||!app.animationTimer) return 10;
#endif
    puts("PASS");
}
