#pragma once
// Test-only, for the built-in 15 fps pack. Sample the planted forefoot
// and heel as two distinct runs one pixel above the shoe's bottom.
static double sole(const Companion& p,bool trailing=false,int row=301,int frame=-1) {
    const auto& im=p.shown->images.at(frame<0?p.shownIndex:frame);
    std::vector<int> edges;
    bool solid=false;
    for(int u=0;u<im.w;u++) {
        int x=p.facingLeft?u:im.w-1-u;
        bool ink=im.px.at(4*(row*im.w+x)+3)>127;
        if(solid!=ink) edges.push_back(u);
        solid=ink;
    }
    require(edges.size()>=4 && edges[3]-edges[0]<=36,"unrecognized contact");
    bool landing=row==300 && edges.size()==8 && p.state!=PetState::StopWalk &&
        (p.state==PetState::Walk?p.shownIndex%9==8:p.shownIndex==23);
    int k=(trailing || landing) && edges.size()==8?4:0;
    double centre=(edges[k]+edges[k+3])*.5;
    return (p.facingLeft?centre:im.w-centre)*p.panelW()/im.w;
}

// Calibration belongs to this immutable preview pack. Cache source offsets,
// never a clip pointer: the four-clip LRU may evict decoded frames.
static double anchorX(const Companion& p,int frame) {
    static std::map<std::string,std::vector<double>> table;
    auto& values=table[p.shown->spec.id];
    if(values.empty()) values.resize(p.shown->spec.frames,-1);
    auto& x=values.at(frame);
    if(x<0) x=sole(p,false,301,frame)/p.panelW();
    return x*p.panelW();
}

// Candidate: use one timeline for movement and frame selection. Commit
// pixels and position together, keeping physics on its original clock.
static void presentStep(Probe& h) {
    auto& p=h.app->pet;
    double x=p.position.x;
    const double sign=p.facingLeft?-1:1;
    if(p.state==PetState::Walk) {
        int sample=int(std::floor(p.walkElapsed*15+1e-8));
        int index=sample%p.shown->spec.frames;
        if(index!=p.shownIndex) {
            p.frameIndex=p.shownIndex=index;
            h.dirty=true;
        }
        p.clipTime=p.walkElapsed;
        x=p.walkOrigin+sign*sample*p.strideSpeed()/15;
    } else if(p.state==PetState::StartWalk || p.state==PetState::StopWalk) {
        double residual=gaitTravel(p.activeClipID,p.gaitClipTime)-gaitTravel(p.activeClipID,2*p.shownIndex);
        x-=sign*residual*p.strideSpeed()/(30*.19);
    }
    // Subpixel calibration of the active stance using the original image.
    int i=p.shownIndex;
    int first=p.state==PetState::Walk?i/9*9:(p.state==PetState::StartWalk?15:0);
    if(p.state==PetState::Walk || (p.state==PetState::StartWalk && i>=15)
        || (p.state==PetState::StopWalk && i<=10)) {
        double expected=p.state==PetState::StopWalk?
            gaitTravel("stop",2*i)*p.strideSpeed()/(30*.19):(i-first)*p.strideSpeed()/15;
        double adjust=anchorX(p,first)-anchorX(p,i)-sign*expected;
        x+=clampd(adjust,-1.5,1.5);
    }
    // The final subpixel shoe correction must respect the same padded
    // walking limits as the movement planner.
    x=clampd(x,p.screen.visible.x,p.screen.visible.maxX()-p.panelW());
    if(h.dirty) {
        p.render(h.app->canvas);
        p.lastDrawnIndex=p.shownIndex;
    }
    int y=desktopYDown(GetSystemMetrics(SM_YVIRTUALSCREEN),GetSystemMetrics(SM_CYVIRTUALSCREEN),p.position.maxY());
    if(h.dirty || bounds(h.app->panel).x!=std::lround(x))
        present(h.app,h.app->panel,h.app->canvas,int(std::lround(x)),y);
    h.dirty=false;
}

struct Drift {
    double ref=0,peak=0,hold=0,lockX=0,check=0,independent=0;
    int last=-1,frame=-1,groups=0,observations=0;
    void sample(const Companion& p,double x) {
        int i=p.shownIndex;
        double shoe=x+sole(p);
        if(last<0 || i<last || (p.state==PetState::Walk && i/9!=last/9)) {
            ref=shoe;
            check=x+sole(p,false,300);
            groups++;
        }
        independent=std::max(independent,std::abs(x+sole(p,false,300)-check));
        if(i!=last) lockX=x;
        hold=std::max(hold,std::abs(x-lockX));
        if(std::abs(shoe-ref)>peak) {peak=std::abs(shoe-ref); frame=i;}
        last=i;
        observations++;
    }
};

struct Run {
    Drift begin,cruise,stop;
    double maxJump=0,transition=0,goalError=0,delay=0;
    int stopIndex=-1;
};

static void requestTurn(Probe& h,Rect area,double destination,bool moving,bool trial,Run& r) {
    auto& p=h.app->pet;
    double before=bounds(h.app->panel).x;
    const double sign=p.facingLeft?-1:1,speed=p.strideSpeed();
    int phase=p.shownIndex%9;
    double lastFoot=before+(moving?sole(p):0);
    if(trial && moving) p.position.x=before;
    require(p.planWalk(destination,area,h.clock),"reverse request");
    if(moving) {
        // At the last central stance the mask-only match can put
        // the shoe behind its contact point. Prefer a nearby pose
        // with the same foot at the same world position.
        if(trial && phase>0 && phase<=5) {
            int best=p.shownIndex;
            for(int i=std::max(1,p.shownIndex-2);i<=std::min(9,p.shownIndex+2);i++) {
                if(std::abs(before+sole(p,false,301,i)-lastFoot) <
                   std::abs(before+sole(p,false,301,best)-lastFoot)) best=i;
            }
            if(best!=p.shownIndex) {
                p.frameIndex=p.shownIndex=p.phaseOffset=best;
                p.clipTime=best/15.;
                p.gaitClipTime=best*2;
            }
        }
        r.stopIndex=p.shownIndex;
        auto distance=[&](bool trailing) {
            return std::abs(bounds(h.app->panel).x+sole(p,trailing)-lastFoot);
        };
        if(trial) {
            // Bound any pose correction by one normal tick. Do not
            // pull the character toward the abandoned destination.
            double local=sole(p,distance(true)<distance(false));
            double limit=speed/30;
            double expected=gaitTravel("stop",2*p.shownIndex)*speed/(30*.19);
            double adjust=sole(p,false,301,0)-sole(p)-sign*expected;
            p.position.x=clampd(before+clampd(lastFoot-before-local-clampd(adjust,-1.5,1.5),-limit,limit),
                area.x,area.maxX()-p.panelW());
            presentStep(h);
        }
        r.transition=std::min(distance(false),distance(true));
    }
}

static Run reverseRun(Probe& h,Rect area,bool left,int at,bool trial,bool live,double overhang=0) {
    auto& p=h.app->pet;
    h.batch=false;
    p.rest(h.clock);
    p.facingLeft=left;
    double sign=left?-1:1,centre=area.midX()-p.panelW()/2;
    double speed=p.strideSpeed();
    const bool edge=at==-2;
    const Rect work=p.screen.visible;
    if(edge) {
        area={work.x-overhang,work.y,work.w+2*overhang,work.h};
        p.screen.visible=area;
        centre=left?area.x+3.6*speed+.01:area.maxX()-p.panelW()-3.6*speed-.01;
    }
    p.position={centre,p.floorOrigin(area),p.panelW(),p.panelH()};
    h.place(p.position);
    p.previousTime=h.clock;
    require(p.canAutonomous() && p.planWalk(centre+sign*speed*3.6,area,h.clock),"initial walk");
    h.batch=trial;
    h.dirty=true;
    h.last=mono();
    Run r;
    bool requested=false,returning=false;
    double goal=0,pending=-1,clearance=work.w;
    bool reached=false;
    for(int t=0;t<1200;t++) {
        double before=bounds(h.app->panel).x;
        if(!requested && pending<0 && ((at<0 && !p.walking()) ||
            (at>=0 && p.state==PetState::Walk && p.shownIndex==at))) pending=h.clock;
        // Near the end of stance, the outgoing foot is behind every
        // available braking pose. Wait for double support, at most 0.25 s.
        if(!requested && pending>=0 && (!trial || at<0 || p.shownIndex%9<6 ||
                h.clock-pending>=.25 || p.state!=PetState::Walk)) {
            r.delay=h.clock-pending;
            if(edge) {
                double expected=left?area.x:area.maxX()-p.panelW();
                require(std::abs(expected-before)<=1,"missed edge");
                reached=true;
            }
            requestTurn(h,area,centre-sign*speed*1.8,at>=0,trial,r);
            requested=true;
        }
        h.frame(live);
        if(trial) presentStep(h);
        double x=bounds(h.app->panel).x;
        require(x>=area.x-.5 && x+p.panelW()<=area.maxX()+.5,"outside");
        if(edge) {
            const auto& c=h.app->canvas;
            for(int y=0;y<c.h;y++) for(int u=0;u<c.w;u++) {
                if(c.px[4*(y*c.w+u)+3]==0) continue;
                clearance=std::min(clearance,std::min(x+u-work.x,work.maxX()-x-u-1));
            }
        }
        r.maxJump=std::max(r.maxJump,std::abs(x-before));
        if(p.state==PetState::StartWalk && p.shownIndex>=15) r.begin.sample(p,x);
        else r.begin.last=-1;
        if(p.state==PetState::Walk) r.cruise.sample(p,x);
        else r.cruise.last=-1;
        if(p.state==PetState::StopWalk && p.shownIndex<=10) r.stop.sample(p,x);
        else r.stop.last=-1;
        if(requested && !returning && p.state==PetState::StartWalk) {
            require(p.facingLeft!=left && p.walkGoal.has_value(),"wrong direction");
            returning=true;
            goal=*p.walkGoal;
        }
        if(returning && !p.walking()) {
            r.goalError=std::abs(x-goal);
            require(r.goalError<=1 && (x-centre)*sign<0,"return goal");
            if(edge) {
                printf("edge width=%d dir=%c trial=%d clearance=%.0f\n",p.widthPt,left?'L':'R',trial,clearance);
                require(reached && clearance>=0,"edge clipping");
                p.screen.visible=work;
            }
            h.batch=false;
            printf("%d %c at=%d %s entry=%d switch=%.2f start=%.2f walk=%.2f@%d hold=%.0f stop=%.2f jump=%.0f goal=%.2f groups=%d delay=%.3f check=%.2f\n",
                p.widthPt,left?'L':'R',at,trial?"trial":"stock",r.stopIndex,r.transition,
                r.begin.peak,r.cruise.peak,r.cruise.frame,r.cruise.hold,r.stop.peak,r.maxJump,r.goalError,r.cruise.groups,r.delay,r.cruise.independent);
            return r;
        }
    }
    throw std::runtime_error("turn timeout");
}

static void testGait(Probe& h,Rect area,std::string mode,double fraction) {
    bool edge=mode=="gait-edge" || mode=="gait-edge-live";
    bool live=mode=="gait-live" || mode=="gait-edge-live";
    for(int width:{108,144,216}) {
        if(live && width!=144) continue;
        h.app->pet.widthPt=width;
        for(bool left:{true,false}) for(int at=edge?-2:-1;at<(edge?-1:18);at++) {
            if(live && !edge && at!=6) continue;
            if(mode=="gait-dpi" && at!=6 && at!=14 && at!=-1) continue;
            Run a=reverseRun(h,area,left,at,false,live);
            double safe=std::max(0.,std::floor(fraction*h.app->pet.panelW())-std::ceil(4*h.app->pet.screen.scale));
            Run b=reverseRun(h,area,left,at,true,live,edge?safe:0);
            require(b.cruise.groups>=2 && b.begin.observations && b.stop.observations,"missing contacts");
            require(b.cruise.hold==0 && b.cruise.peak<=1.01 && b.cruise.independent<=2 &&
                    b.begin.peak<=1.01 && b.stop.peak<=1.01,"stance slip");
            require(b.cruise.independent<a.cruise.independent && b.transition<=1.25,"handoff");
        }
    }
}
