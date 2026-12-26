#include "win_app.hpp"
#include <psapi.h>
#include <cstdio>
#include <pdh.h>

static ULONG64 cycles() {
    ULONG64 n=0;
    QueryThreadCycleTime(GetCurrentThread(),&n);
    return n;
}
// Optional Windows RAPL package counter in mW. -1 indicates an unavailable meter.
struct Meter {
    PDH_HQUERY q{};
    PDH_HCOUNTER counter{};
    Meter() {
        if (!PdhOpenQueryW(nullptr,0,&q))
            PdhAddEnglishCounterW(q,L"\\Energy Meter(rapl_package0_pkg)\\Power",0,&counter);
    }
    void start() { if(q) PdhCollectQueryData(q); }
    double watts() {
        PDH_FMT_COUNTERVALUE value{};
        if (!counter || PdhCollectQueryData(q) ||
            PdhGetFormattedCounterValue(counter,PDH_FMT_DOUBLE,nullptr,&value) || value.CStatus>1) return -1;
        return value.doubleValue/1000.;
    }
    ~Meter(){ if(q) PdhCloseQuery(q); }
};


// Run from an extracted build with pack/ and Extras/. No daily preferences or accounts.
struct BenchHost : WinHost {
    ULONG64 render=0,submit=0;
    void requestRedraw() override {
        if(!app->panel || !IsWindowVisible(app->panel)) return;
        auto a=cycles();
        app->pet.render(app->canvas);
        auto b=cycles();
        RECT r; GetWindowRect(app->panel,&r);
        present(app,app->panel,app->canvas,r.left,r.top);
        render+=b-a; submit+=cycles()-b;
    }
    std::string configDir() override { return U(exeDir() + L"\\bench-empty"); }
    Pt cursor() override { return {-9999, -9999}; }
};
static double cpu() {
    FILETIME a,b,k,u;
    GetProcessTimes(GetCurrentProcess(),&a,&b,&k,&u);
    return (double(k.dwHighDateTime+u.dwHighDateTime)*4294967296.0 + k.dwLowDateTime+u.dwLowDateTime)*1e-7;
}
int main(int argc,char** argv) {
    Meter meter;
    // Reproduce the previous 10 ms polling loop only when explicitly requested.
    bool poll=argc>1 && std::string(argv[1])=="poll";
    if(argc>1 && std::string(argv[1])=="off"){
        meter.start();
        Sleep(10000);
        printf("off W=%.3f\n",meter.watts());
        return 0;
    }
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
            MsgWaitForMultipleObjects(0,nullptr,FALSE,poll?10:DWORD(std::max(1.,(end-mono())*1000)),QS_ALLINPUT);
        }
    };
    auto sample = [&](const char* stage, double seconds) {
        frames=activities=0;
        int full=fullPresents;
        host.render=host.submit=0;
        meter.start(); double t=mono(),c=cpu();
        auto start=cycles();
        pump(seconds);
        auto total=cycles()-start;
        double used=cpu()-c, duration=mono()-t, power=meter.watts();
        printf("W=%.3f cpu_ms_s=%.2f Mcycles_s=%.2f render=%.2f submit=%.2f rest=%.2f ",
            power,used*1000/duration,
            total/1e6/duration,host.render/1e6/duration,host.submit/1e6/duration,
            (total-host.render-host.submit)/1e6/duration);
        PROCESS_MEMORY_COUNTERS_EX m{};
        GetProcessMemoryInfo(GetCurrentProcess(),(PROCESS_MEMORY_COUNTERS*)&m,sizeof m);
        printf("%s sec=%.2f animation=%d activity=%d presents=%d cpu_ms=%.1f private_MiB=%.2f ws_MiB=%.2f visible=%d\n",
            stage,duration,frames,activities,fullPresents-full,used*1000,
            m.PrivateUsage/1048576.,m.WorkingSetSize/1048576.,IsWindowVisible(app.panel));
        fflush(stdout);
    };
    if (argc>1 && (poll || std::string(argv[1])=="profile")) {
        pump(2);
        printf("size %dx%d\n",app.canvas.w,app.canvas.h);
        sample("idle",15);
        pet.toggleHide();
        pump(.3);
        sample("hidden",8);
        return 0;
    }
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
