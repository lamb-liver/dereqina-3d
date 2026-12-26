#pragma once
#include <future>

// A single preview panel and a modeless controller. Commands are applied
// between ticks, so a resize cannot invalidate a clip during rendering.
struct Preview {
    WinApp app;
    Probe host;
    Rect work;
    HWND dialog=nullptr;
    double fraction=0,pending=-1,deadline=0;
    bool paused=false,restart=true,manual=false,left=false,done=false;
    int route=0;
    std::wstring status;

    void message(std::wstring text) {
        if(status==text) return;
        status=text;
        SetDlgItemTextW(dialog,101,status.c_str());
    }
    void init() {
        gApp=&app;
        app.host.app=host.app=&app;
        auto& p=app.pet;
        p.host=&host;
        p.platform=Safety::Platform::Windows;
        // Loading may take seconds on the first read. Only the worker
        // touches Companion until get() returns. HWND work stays here.
        for(int id=102;id<=107;id++) EnableWindow(GetDlgItem(dialog,id),FALSE);
        auto loading=std::async(std::launch::async,[&p]() {
            return p.loadPack(U(exeDir()+L"\\pack"),U(exeDir()+L"\\Extras"));
        });
        while(loading.wait_for(std::chrono::milliseconds(0))!=std::future_status::ready) {
            MSG msg;
            while(PeekMessageW(&msg,nullptr,0,0,PM_REMOVE)) {
                if(!IsDialogMessageW(dialog,&msg)) {TranslateMessage(&msg); DispatchMessageW(&msg);}
            }
            if(done) {
                ShowWindow(dialog,SW_HIDE);
                loading.wait();
                return;
            }
            MsgWaitForMultipleObjects(0,nullptr,FALSE,40,QS_ALLINPUT);
        }
        require(loading.get(),"pack / Extras");
        for(int id=102;id<=107;id++) EnableWindow(GetDlgItem(dialog,id),TRUE);
        require(p.pack.specCount()==29 && p.pack.hasRightGait(),"v0.9.8 pack");
        // Measured by the packager against the exact bundled assets.
        fraction=double(C_MARGIN_PX)/p.pack.manifest.frameWidth;
        require(fraction>=0 && fraction<.5,"invalid margin");
        p.seenIntro=true;
        p.start(host.clock);
        p.mode=CompanionMode::Free;
        p.nextLifeAt=p.nextVisitAt=1e18;
        p.approachCursor=p.avoidFullscreen=p.seekSill=false;
        p.pinned=true;
        work=p.screen.visible;
        app.panel=makeLayered(L"DereqinaCPanel",L"C",DefWindowProcW);
        require(app.panel,"panel");
        setTransparent(app.panel,true);
        ShowWindow(app.panel,SW_SHOWNOACTIVATE);
    }
    // Only use our own controller as a ledge. Do not enumerate other apps.
    bool placeSeat() {
        auto& p=app.pet;
        Rect b=bounds(dialog);
        bool room=!IsIconic(dialog) && b.maxY()+p.panelH()*(1-p.pack.manifest.seatYFrac)<=work.maxY()
            && b.maxY()-p.panelH()*p.pack.manifest.seatYFrac>=work.y
            && b.midX()>=work.x+p.panelW()*p.pack.manifest.sitXFrac
            && b.midX()<=work.maxX()-p.panelW()*(1-p.pack.manifest.sitXFrac);
        if(room && !p.seat) {
            host.ledge=dialog;
            room=p.tryPerch({b.midX(),b.maxY()},{},nullptr,{});
            p.stayOnSill=true;
            host.dirty=true;
        }
        if(!room) {
            ShowWindow(app.panel,SW_HIDE);
            message(L"請把面板移到螢幕中央，留出座位");
            return false;
        }
        if(!IsWindowVisible(app.panel)) {
            ShowWindow(app.panel,SW_SHOWNOACTIVATE);
            host.dirty=true;
        }
        if(p.seat) p.land(b,b.midX());
        return true;
    }
    void follow() {
        if(route==4 && !restart && app.panel && placeSeat()) {
            host.WinHost::place(app.pet.position);
            if(host.dirty) presentStep(host);
        }
    }
    void reset() {
        auto& p=app.pet;
        route=int(SendDlgItemMessageW(dialog,102,CB_GETCURSEL,0,0));
        int widths[]={108,144,216};
        p.widthPt=widths[std::clamp(int(SendDlgItemMessageW(dialog,103,CB_GETCURSEL,0,0)),0,2)];
        host.ledge=nullptr;
        p.seat.reset();
        p.stayOnSill=p.insideShelf=false;
        p.cancelPendingTurn();
        p.rest(host.clock);
        host.batch=route==4 || IsDlgButtonChecked(dialog,104)!=BST_CHECKED;
        EnableWindow(GetDlgItem(dialog,104),route!=4);
        EnableWindow(GetDlgItem(dialog,105),route!=4);
        SetDlgItemTextW(dialog,108,route==4?L"拖動面板試坐窗沿。靠近邊界時會暫時隱藏角色。":
            L"角色在桌面下方自動來回走動。切換選項會重新播放。");
        ShowWindow(app.panel,SW_SHOWNOACTIVATE);
        pending=-1;
        paused=manual=restart=false;
        SetDlgItemTextW(dialog,106,L"暫停");
        deadline=mono();
        p.previousTime=host.clock;
        if(route==4) {
            p.screen.visible=work;
            p.position={work.midX(),p.floorOrigin(work),p.panelW(),p.panelH()};
            follow();
            return;
        }
        double extra=route && host.batch?std::max(0.,std::floor(fraction*p.panelW())-std::ceil(4*p.screen.scale)):0;
        p.screen.visible={work.x-extra,work.y,work.w+2*extra,work.h};
        auto area=p.screen.visible;
        double speed=p.strideSpeed(),maxX=area.maxX()-p.panelW();
        left=route==1;
        double start=route==3?area.x+p.panelW()*.5:route?(left?area.x+speed*3.6+.01:maxX-speed*3.6-.01):area.midX()-p.panelW()/2;
        p.position={start,p.floorOrigin(work),p.panelW(),p.panelH()};
        p.facingLeft=left;
        p.prevShown=nullptr;
        host.WinHost::place(p.position);
        require(p.planWalk(left?area.x:maxX,area,host.clock),"screen size");
        host.dirty=true;
        if(host.batch) presentStep(host);
    }
    void step() {
        auto& p=app.pet;
        if(restart) reset();
        const double dt=host.interval();

        if(paused) { message(L"已暫停"); return; }
        if(route==4) {
            if(!placeSeat()) return;
            host.clock+=dt;
            host.advance();
            presentStep(host);
            message(p.state==PetState::SitDown?L"坐下中":L"坐窗沿    ·    跟隨控制面板");
            return;
        }
        Rect area=p.screen.visible;
        if(!p.walking() && !p.deferredWalk) {
            left=!left;
            pending=-1;
            manual=false;
            require(p.planWalk(left?area.x:area.maxX()-p.panelW(),area,host.clock),"next leg");
        }
        if(p.state==PetState::Walk && !p.deferredWalk) {
            double progress=(p.position.midX()-area.midX())*(left?-1:1);
            bool home=(route==1 || route==2) && left!=(route==1);
            if(pending<0 && (manual || (!route && progress>=p.strideSpeed() && p.shownIndex%9>=6)
                    || (home && p.walkElapsed>=1.2))) pending=host.clock;
            if(pending>=0 && (!host.batch || p.shownIndex%9<6 || host.clock-pending>=.25)) {
                double destination=left?area.maxX()-p.panelW():area.x;
                if(std::abs(destination-p.position.x)>p.strideSpeed()*1.2+2) {
                    Run metrics;
                    requestTurn(host,area,destination,true,host.batch,metrics);
                    left=!left;
                    pending=-1;
                    manual=false;
                }
            }
        }
        host.clock+=dt;
        host.advance();
        if(host.batch) presentStep(host);
        std::wstring label=host.batch?L"C 線優化    ":L"原版對照    ";
        if(manual || pending>=0) label+=L"準備反向";
        else if(p.state==PetState::StopWalk) label+=L"收步";
        else if(p.state==PetState::StartWalk) label+=L"起步";
        else if(p.state==PetState::Walk) label+=p.facingLeft?L"←  向左走":L"向右走  →";
        else label+=L"折返";
        message(label);
    }
};

static INT_PTR CALLBACK controller(HWND w,UINT msg,WPARAM wp,LPARAM lp) {
    auto d=reinterpret_cast<Preview*>(GetWindowLongPtrW(w,DWLP_USER));
    if(msg==WM_INITDIALOG) {
        SetWindowLongPtrW(w,DWLP_USER,lp);
        for(auto item:{L"途中折返",L"靠左邊折返",L"靠右邊折返",L"長距離直走",L"坐窗沿"})
            SendDlgItemMessageW(w,102,CB_ADDSTRING,0,LPARAM(item));
        for(auto item:{L"小",L"中",L"大"}) SendDlgItemMessageW(w,103,CB_ADDSTRING,0,LPARAM(item));
        SendDlgItemMessageW(w,102,CB_SETCURSEL,3,0);
        SendDlgItemMessageW(w,103,CB_SETCURSEL,1,0);
        return TRUE;
    }
    if(!d) return FALSE;
    if(msg==WM_WINDOWPOSCHANGED && d->route==4) d->follow();
    if(msg==WM_DISPLAYCHANGE || (msg==WM_SETTINGCHANGE && wp==SPI_SETWORKAREA)) {
        if(d->app.panel) {
            auto screens=d->host.screens();
            d->app.pet.screen=screens.front();
            d->work=screens.front().visible;
            d->restart=true;
        }
    }
    if(msg==WM_CLOSE) {d->done=true; return TRUE;}
    if(msg!=WM_COMMAND) return FALSE;
    switch(LOWORD(wp)) {
        case IDCANCEL:d->done=true;break;
        case 102:case 103:if(HIWORD(wp)==CBN_SELCHANGE) d->restart=true;break;
        case 104:case 107:d->restart=true;break;
        case 105:d->manual=true;d->paused=false;SetDlgItemTextW(w,106,L"暫停");break;
        case 106:d->paused=!d->paused;d->deadline=mono();SetDlgItemTextW(w,106,d->paused?L"繼續":L"暫停");break;
        default:return FALSE;
    }
    return TRUE;
}
int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,PWSTR,int) try {
    HANDLE mutex=CreateMutexW(nullptr,TRUE,L"Local\\Dereqina3D");
    if(!mutex || GetLastError()==ERROR_ALREADY_EXISTS) {
        MessageBoxW(nullptr,L"請先結束正在執行的桌寵或測試版，再開啟預覽。",L"C 線步態預覽",MB_OK);
        return 2;
    }
    Preview d;
    d.dialog=CreateDialogParamW(instance,MAKEINTRESOURCEW(100),nullptr,controller,LPARAM(&d));
    require(d.dialog,"controller");
    ShowWindow(d.dialog,SW_SHOWNOACTIVATE);
    UpdateWindow(d.dialog);
    d.init();
    // Per-process deadline timer. Do not raise system-wide timer resolution.
    HANDLE timer=CreateWaitableTimerExW(nullptr,nullptr,0x2,TIMER_MODIFY_STATE|SYNCHRONIZE);
    while(!d.done) {
        MSG msg;
        while(PeekMessageW(&msg,nullptr,0,0,PM_REMOVE)) {
            if(!IsDialogMessageW(d.dialog,&msg)) {TranslateMessage(&msg); DispatchMessageW(&msg);}
        }
        if(d.done) break;
        if(d.restart || mono()>=d.deadline) {
            d.step();
            double next=d.host.interval();
            d.deadline+=next;
            if(d.deadline<mono()-next) d.deadline=mono()+next;
        }
        double wait=std::clamp(d.deadline-mono(),0.,.067);
        LARGE_INTEGER due;
        due.QuadPart=-std::max<LONGLONG>(1,LONGLONG(wait*1e7));
        if(d.paused) MsgWaitForMultipleObjects(0,nullptr,FALSE,INFINITE,QS_ALLINPUT);
        else if(timer && SetWaitableTimer(timer,&due,0,nullptr,nullptr,FALSE))
            MsgWaitForMultipleObjects(1,&timer,FALSE,INFINITE,QS_ALLINPUT);
        else MsgWaitForMultipleObjects(0,nullptr,FALSE,DWORD(std::ceil(wait*1000)),QS_ALLINPUT);
    }
    if(timer) CloseHandle(timer);
    if(d.app.panel) DestroyWindow(d.app.panel);
    DestroyWindow(d.dialog);
    ReleaseMutex(mutex);
    CloseHandle(mutex);
    return 0;
} catch(const std::exception& e) {
    MessageBoxW(nullptr,W(e.what()).c_str(),L"無法啟動步態預覽",MB_ICONERROR);
    return 1;
}
