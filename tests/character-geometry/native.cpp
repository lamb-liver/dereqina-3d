#include "win_app.hpp"
#include <cstdio>
#include <cmath>
#include <algorithm>
#include <stdexcept>

// Fixed choices keep random rest breaks out of paired walks.
double companionRnd(double a,double b) {return a+(b-a)*.5;}
unsigned companionRng() {return 1;}

static void require(bool ok,const char* what) {
    if (!ok) throw std::runtime_error(what);
}
static Rect bounds(HWND w) {
    RECT r{};
    require(GetWindowRect(w,&r),"GetWindowRect");
    return {double(r.left),desktopYUp(GetSystemMetrics(SM_YVIRTUALSCREEN),
        GetSystemMetrics(SM_CYVIRTUALSCREEN),r.bottom),double(r.right-r.left),double(r.bottom-r.top)};
}
struct Probe : WinHost {
    double clock=100;
    bool batch=false, dirty=false;
    void place(Rect r) override { if(!batch) WinHost::place(r); }
    void requestRedraw() override {
        if(batch) dirty=true;
        else WinHost::requestRedraw();
    }
    int buttons() override {return 0;}
    void syncChrome() override {} // No tray or pointer-driven overlays.
    HWND ledge=nullptr,cover=nullptr;
    std::string configDir() override {return U(exeDir()+L"\\probe-"+std::to_wstring(GetCurrentProcessId()));}
    Pt cursor() override {return {-9999,-9999};}
    double uptime() override {return clock;}
    std::vector<ActivityWindow> windows() override {
        std::vector<ActivityWindow> result;
        for (HWND w:{cover,ledge}) if(w && IsWindowVisible(w)) {
            ActivityWindow a;
            a.bounds=bounds(w);
            a.id=reinterpret_cast<unsigned long long>(w);
            result.push_back(a);
        }
        return result;
    }
    double last=0;
    // The start clip already reaches cruise speed. Keep one clock through
    // the loop, then let the stop clip handle deceleration. The stock path
    // retains the original ease-in and edge approach for comparison.
    void advance() {
        auto& p=app->pet;
        const bool cruise=batch && p.state==PetState::Walk && p.walkGoal.has_value();
        const double duration=p.walkCycles*.6;
        const double next=p.walkElapsed+Polish::clampFrameDt(clock-p.previousTime);
        if(cruise && next>=duration-1e-8) p.walkElapsed=duration;
        p.tick();
        if(batch && p.state==PetState::Walk) {
            p.walkSpeed=p.strideSpeed();
            if(cruise) {
                p.walkElapsed=p.clipTime=std::min(duration,next);
                p.walkCyclesDone=int(p.walkElapsed/.6);
                p.position.x=p.walkOrigin+(p.facingLeft?-1:1)*p.walkElapsed*p.walkSpeed;
            }
        }
    }
    // During steady cruise each image is held for two physics ticks.
    // Keep the 30 Hz transition ticks while poses are blending.
    double interval() const {
        const auto& p=app->pet;
        if(batch && p.state==PetState::Walk && !p.prevShown &&
           std::abs(p.walkElapsed*15-std::round(p.walkElapsed*15))<1e-7)
            return 1./15;
        return 1./30;
    }
    void frame(bool live) {
        MSG msg;
        while(PeekMessageW(&msg,nullptr,0,0,PM_REMOVE)) DispatchMessageW(&msg);
        if(live) {
            Sleep(33);
            double now=mono();
            clock+=now-last;
            last=now;
        } else clock+=interval();
        advance();
    }
};

// Conservative common transparent margin across every frame including rest.
// Both edges are checked, so a flip cannot invalidate the margin.
static double margin(Companion& p) {
    int m=p.pack.manifest.frameWidth;
    for(const auto& entry:p.pack.snapshots) {
        const auto& id=entry.first;
        auto& c=p.pack.clip(id);
        require(c.spec.id==id && int(c.images.size())==c.spec.frames,"clip decode");
        int edge=m+1000;
        for(const auto& im:c.images) {
            require(im.w==p.pack.manifest.frameWidth,"canvas");
            for(int y=0;y<im.h;y++) for(int x=0;x<im.w;x++)
                if(im.px[4*(y*im.w+x)+3]>0) edge=std::min(edge,std::min(x,im.w-1-x));
        }
        require(edge<=p.pack.manifest.frameWidth/2,"empty clip");
        printf("%s frames=%d margin=%d px\n",id.c_str(),c.spec.frames,edge);
        m=std::min(m,edge);
    }
    return double(m)/p.pack.manifest.frameWidth;
}
static double walk(Probe& h,Rect area,bool left,bool candidate,double safe,bool live) {
    auto& p=h.app->pet;
    double w=p.panelW(), speed=p.strideSpeed();
    double pad=candidate?safe:0;
    p.screen.visible={area.x-pad,area.y,area.w+2*pad,area.h};
    p.seat.reset();
    p.rest(h.clock);
    p.facingLeft=left;
    double distance=speed*(1.2+.6*.8);
    p.position={left?area.x+distance:area.maxX()-w-distance,p.floorOrigin(area),w,p.panelH()};
    h.place(p.position);
    p.previousTime=h.clock;
    require(p.planWalk(left?p.screen.visible.x:p.screen.visible.maxX()-w,p.screen.visible,h.clock),"plan");
    double goal=*p.walkGoal, error=0,brake=-1,minGap=1e6;
    int steps=p.walkCycles, ticks=0;
    int stopFrame=-1;
    double snap=0;
    h.last=mono();
    do {
        double before=bounds(h.app->panel).x;
        h.frame(live);
        if(!p.walking()) snap=std::abs(bounds(h.app->panel).x-before);
        Rect b=bounds(h.app->panel);
        error=std::max(error,std::abs(b.x-p.position.x));
        if(p.state==PetState::StopWalk && stopFrame<0) {
            brake=left?b.x-area.x:area.maxX()-b.maxX();
            stopFrame=p.frameIndex;
        }
        const auto& c=h.app->canvas;
        require(c.w==b.w && c.h==b.h,"canvas size");
        for(int y=0;y<c.h;y++) for(int x=0;x<c.w;x++)
            if(c.px[4*(y*c.w+x)+3]>0)
                minGap=std::min(minGap,std::min(b.x+x-area.x,area.maxX()-b.x-x-1));
        require(++ticks<400,"walk timeout");
    } while(p.walking());
    Rect b=bounds(h.app->panel);
    double gap=left?b.x-area.x:area.maxX()-b.maxX();
    printf("%d %c %s ticks=%d steps=%d speed=%.2f pad=%.0f brake=%.0f panelGap=%.0f pixelGap=%.0f error=%.3f\n",
        p.widthPt,left?'L':'R',candidate?"trial":"stock",ticks,steps,speed,pad,brake,gap,minGap,error);
    require(error<=1 && std::abs(goal-b.x)<=1 && minGap>=0 && stopFrame>=0,"edge regression");
    constexpr int barW=Product::kHoverBarWidth,barH=Product::kHoverBarHeight;
    int raw=int(b.midX())-barW/2;
    int adjusted=std::clamp(raw,int(area.x),int(area.maxX())-barW);
    Canvas bar;
    bar.resize(barW,barH);
    drawHoverBar(bar,-1,false);
    int y=desktopYDown(GetSystemMetrics(SM_YVIRTUALSCREEN),GetSystemMetrics(SM_CYVIRTUALSCREEN),b.maxY())-barH-6;
    present(h.app,h.app->hover,bar,adjusted,y);
    ShowWindow(h.app->hover,SW_SHOWNOACTIVATE);
    Rect toolbar=bounds(h.app->hover);
    require(toolbar.y>=area.y && toolbar.maxY()<=area.maxY() && toolbar.x>=area.x && toolbar.maxX()<=area.maxX() && toolbar.w==barW,"toolbar");
    if(live) Sleep(200);
    ShowWindow(h.app->hover,SW_HIDE);
    int hits=0,lost=0;
    for(int y=1;y<b.h;y+=3) for(int x=1;x<b.w;x+=3) {
        if(!p.hitTest({p.position.x+x,p.position.y+y})) continue;
        hits++;
        if(b.x+x<area.x || b.x+x>=area.maxX()) lost++;
    }
    printf(" stopFrame=%d lastJump=%.0f toolbarShift=%d hits=%d lost=%d\n",stopFrame,snap,adjusted-raw,hits,lost);
    require(hits && !lost,"mask");
    require(snap<=1,"last frame snap");
    p.screen.visible=area;
    return minGap;
}

static HWND box(int x,int y,int w,int height) {
    HWND hwnd=CreateWindowExW(WS_EX_NOACTIVATE|WS_EX_TOOLWINDOW,L"STATIC",L"C geometry",
        WS_POPUP|SS_GRAYRECT,x,y,w,height,nullptr,nullptr,GetModuleHandleW(nullptr),nullptr);
    require(hwnd,"test window");
    ShowWindow(hwnd,SW_SHOWNOACTIVATE);
    return hwnd;
}
static void perch(Probe& h,Rect area,bool live) {
    auto& p=h.app->pet;
    int x=int(area.midX())-240;
    int y=desktopYDown(GetSystemMetrics(SM_YVIRTUALSCREEN),GetSystemMetrics(SM_CYVIRTUALSCREEN),area.midY());
    h.ledge=box(x,y,480,140);
    Rect b=bounds(h.ledge);
    Pt target{b.midX(),b.maxY()};
    bool left=p.sill({b.x+14,b.maxY()},{}).has_value();
    bool right=p.sill({b.maxX()-140,b.maxY()},{}).has_value();
    bool controls=p.sill({b.maxX()-10,b.maxY()},{}).has_value();
    h.cover=box(x+180,y-32,120,100);
    bool covered=p.sill(target,{}).has_value();
    DestroyWindow(h.cover);
    h.cover=nullptr;
    printf("ledge left=%d right=%d controls=%d covered=%d\n",left,right,controls,covered);
    require(left && right && !controls && !covered,"sill");
    require(p.tryPerch(target,{},nullptr,{}),"perch");
    double ex=0,ey=0;
    h.last=mono();
    for(int i=0;i<100;i++) {
        if(i==80) require(SetWindowPos(h.ledge,nullptr,x+37,y+21,0,0,SWP_NOZORDER|SWP_NOACTIVATE|SWP_NOSIZE),"move");
        h.frame(live);
        Rect actual=bounds(h.app->panel), line=bounds(h.ledge);
        ex=std::max(ex,std::abs(actual.x+actual.w*p.pack.manifest.sitXFrac-line.midX()));
        ey=std::max(ey,std::abs(actual.y+actual.h*p.pack.manifest.seatYFrac-line.maxY()));
    }
    printf("%d seat max dx=%.3f dy=%.3f perched=%d\n",p.widthPt,ex,ey,p.state==PetState::Perched);
    require(p.state==PetState::Perched && ex<=1 && ey<=1,"seat drift");
    DestroyWindow(h.ledge);
    h.ledge=nullptr;
    p.seat.reset();
}

#include "gait.hpp"

#ifdef C_PREVIEW
#include "preview.hpp"
#else
int main(int argc,char** argv) try {
    setbuf(stdout,nullptr);
    require(SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2),"DPI");
    WinApp app;
    Probe h;
    gApp=&app;
    app.host.app=h.app=&app;
    auto& p=app.pet;
    p.host=&h;
    p.platform=Safety::Platform::Windows;
    require(p.loadPack("macos/pack","macos/Extras"),"pack (run from repo root)");
    require(p.pack.specCount()==29 && p.pack.hasRightGait(),"expected built-in v0.9.8 pack");
    double started=mono();
    double fraction=margin(p);
    if(argc==2 && std::string(argv[1])=="--measure-margin") {
        printf("scan_ms=%.1f margin_px=%d\n",(mono()-started)*1000,
               int(std::lround(fraction*p.pack.manifest.frameWidth)));
        return 0;
    }
    printf("clips=%d shared margin=%.3f\n",p.pack.specCount(),fraction);
    p.seenIntro=true;
    p.start(h.clock);
    p.mode=CompanionMode::Free;
    p.nextLifeAt=p.nextVisitAt=1e9;
    p.approachCursor=false;
    p.avoidFullscreen=false;
    p.pinned=true;
    app.panel=makeLayered(L"GeometryProbe",L"C",DefWindowProcW);
    app.hover=makeLayered(L"GeometryHover",L"C",DefWindowProcW);
    require(app.panel && app.hover,"panel");
    if(argc==3 && std::string(argv[2])=="--no-paint") {
        // Keep real window geometry for timing regressions without drawing
        // a second pet over an active user preview.
        for(HWND w:{app.panel,app.hover})
            require(SetWindowRgn(w,CreateRectRgn(0,0,0,0),FALSE)!=0,"window region");
        --argc;
    }
    setTransparent(app.hover,true);
    setTransparent(app.panel,true);
    ShowWindow(app.panel,SW_SHOWNOACTIVATE);
    Rect area=p.screen.visible;
    printf("screens=%zu scale=%.3f work=%.0fx%.0f right=%d\n",h.screens().size(),p.screen.scale,area.w,area.h,p.pack.hasRightGait());
    if(argc==2 && std::string(argv[1]).find("gait")==0) {
        if(std::string(argv[1])=="gait-dpi") {
            for(double scale:{1.,1.25,1.5,1.75,2.}) {
                p.screen.scale=scale;
                printf("simulated DPI %.2f\n",scale);
                testGait(h,area,"gait-dpi",fraction);
            }
        } else testGait(h,area,argv[1],fraction);
    } else for(int width:{108,144,216}) {
        p.widthPt=width;
        bool live=argc==2 && std::string(argv[1])=="live";
        double safe=std::max(0.,std::floor(fraction*p.panelW())-std::ceil(4*p.screen.scale));
        for(bool left:{true,false}) {
            double base=walk(h,area,left,false,safe,live);
            double improved=walk(h,area,left,true,safe,live);
            require(improved<base && improved>=std::ceil(4*p.screen.scale),"clearance comparison");
        }
        perch(h,area,live);
    }
    DestroyWindow(app.hover);
    DestroyWindow(app.panel);
    puts("PASS");
    return 0;
} catch(const std::exception& e) {
    fprintf(stderr,"FAIL %s\n",e.what());
    return 1;
}
#endif
