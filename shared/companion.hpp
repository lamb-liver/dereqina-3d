#pragma once
#include "draw.hpp"
#include "energy.hpp"
#include "geom.hpp"
#include "motion.hpp"
#include "pack.hpp"
#include "pack_catalog.hpp"
#include "physics.hpp"
#include "polish.hpp"
#include "product.hpp"
#include "safety.hpp"
#include "settings.hpp"
#include "shield.hpp"
#include <functional>
#include <future>
#include <memory>
#include <optional>
#include <string>
#include <vector>

enum class PetState { Idle, StartWalk, Walk, StopWalk, Action, SitDown, Perched, Rising, Hopping, Falling, Landing };
enum class CompanionMode { Free, Stay, Quiet };

struct Host {
    virtual ~Host() = default;
    virtual double uptime() = 0;
    virtual double unixNow() = 0;
    virtual Pt cursor() = 0;          // y-up
    virtual int buttons() = 0;
    virtual std::vector<ScreenInfo> screens() = 0;
    virtual std::vector<ActivityWindow> windows() = 0;
    virtual std::optional<int> frontPid() = 0;
    virtual bool frontIsSystem() = 0;
    virtual bool classifyGame(const ActivityWindow& w) = 0;
    virtual bool onBattery() = 0;
    virtual void place(Rect frame) = 0;
    virtual void setVisible(bool visible) = 0;
    virtual void setPassThrough(bool pass) = 0;
    virtual void hideChrome() {}
    virtual void requestRedraw() = 0;
    virtual void showHint(const std::string& text, const std::string& glyph, double seconds, bool battery, double frac) = 0;
    virtual bool showDialogue(const std::string& text, bool notice, bool battery) = 0;
    virtual double doubleClickInterval() const { return 0.35; }
    virtual void announcePass(bool passing) = 0;
    virtual void syncChrome() = 0;
    virtual std::string configDir() = 0;
    virtual std::string packsDir() { return configDir() + "/packs"; }
    virtual bool secretRead(const std::string& account, std::string& value) = 0;
    virtual bool secretWrite(const std::string& account, const std::string& value) = 0;
    virtual bool secretDelete(const std::string& account, std::string& error) = 0;
    virtual void httpGetNote(const std::string& role, const std::string& server, const std::string& uid,
                             const std::string& token, std::function<void(bool, ZZZNote, std::string)> done) = 0;
};

struct Seat {
    unsigned long long id = 0;
    double fraction = 0.5;
};

struct Support {
    unsigned long long id = 0;
    Rect box;
    double x = 0;
    Rect line;
};

struct Companion {
    Host* host = nullptr;
    PetPack pack;
    Settings prefs;
    std::string packDir, extrasDir;
    int widthPt = 144;
    CompanionMode mode = CompanionMode::Free;
    PetState state = PetState::Idle;
    std::string activeClipID = "idle";
    double clipTime = 0, previousTime = 0, stateTimeLeft = 3, nextLifeAt = 0, nextVisitAt = 0;
    int frameIndex = 0, phaseOffset = 0;
    bool facingLeft = false;
    std::optional<std::string> queuedAction;
    Rect position; // origin + size, y-up
    ScreenInfo screen;
    bool dragged = false;
    std::optional<Pt> held;
    Pt grabStart, lastPointer;
    DragMotion dragMotion;
    FollowThrough motion;
    double liftTime = 0, dragTilt = 0, lastGrabUpdate = 0;
    LandingSquash squash;
    DragSway sway;
    TurnGate turnGate;
    GazeHysteresis gazeGate;
    BehaviorScheduler life;
    PettingDetector petting;
    InactivityWatch inactivity;
    GlanceWatch glance;
    double walkSpeed = 0, lastWalkX = 0, turnWait = 0;
    std::optional<double> deferredWalk;
    bool pendingWalkLeft = false, midWalkPaused = false;
    int walkCyclesDone = 0;
    double motionClock = 0;
    std::optional<Pt> lastUserCursor;
    std::optional<DropPlan> drop;
    std::optional<SillHop> hop;
    std::optional<Seat> seat;
    Rect trackedWindow;
    double standAt = 0, nextSwing = 2.2, nextSeattilt = 0, nextWindowCheck = 0, invalidSeatSince = -1, stableSince = 0;
    bool insideShelf = false;
    std::optional<Support> preview;
    std::optional<std::pair<unsigned long long, Pt>> visit;
    bool checkedLaunch = false, checkedCrest = false;
    std::optional<double> walkGoal;
    int walkCycles = 0;
    double walkElapsed = 0, walkSpan = 0, walkOrigin = 0, gaitClipTime = 0;
    std::optional<std::string> releaseBridge;
    Curiosity curiosity;
    SocialState social;
    HeadStroke strokes;
    PetTouch grabbedZone = PetTouch::Coat;
    std::string grabbedDialogue = "coat";
    std::optional<std::pair<std::string, double>> anticipation;
    Rules::Dialogue dialogue;
    Rules::TapRepeat tapRepeat;
    Rules::GrabSpeech grabSpeech;
    double singleTapUntil = 0;
    bool seatedTap = false;
    int pendingClicks = 0;
    std::string previousLife;
    bool emotesEnabled = true, lifeEnabled = true, strokesEnabled = true, responsive = true, exploreEnabled = true;
    bool approachCursor = true, seekSill = true, stayOnSill = false, reduceMotion = false, systemReduceMotion = false, followAllSpaces = true;
    bool lockClickThrough = false, hoverChrome = true, freeRoamDesktop = false, avoidFullscreen = true;
    bool batterySaver = true, globalHotkeys = false, batteryPill = true, showCloseButton = false, pinned = true;
    std::string lastScreenKey;
    double lastFraction = 0.82;
    bool originalScreenMissing = false;
    Product::HoverMachine hoverMachine;
    Safety::HotkeyChord passHotkey, hideHotkey;
    bool hotkeyUpgradeNotice = false;
    Safety::Platform platform = Safety::Platform::Linux;
    bool onBatteryPower = false, passThroughEffective = false;
    std::optional<double> temporaryUntil, snoozeUntil;
    std::optional<Rect> refuge;
    std::optional<bool> shielded;
    std::optional<double> clearSince;
    PlaySession playSession;
    std::string emoteGlyph;
    double emoteAge = 0, emoteDuration = 1.35, emoteX = 0.78, emoteY = 0.62, emoteDrift = 3;
    mutable double batteryFrac = 1;
    std::string reminderKind;
    double reminderFireAt = 0;
    std::string reminderBanner;
    double reminderBannerUntil = 0;
    bool reminderDue = false;
    bool reminderDelivered = false;
    std::string pendingReminderKind;
    double pendingReminderMinutes = 0;
    bool hoyolabLinked = false;
    std::string hoyolabRole, hoyolabServer = "prod_gf_jp", hoyolabError;
    std::optional<EnergySnapshot> energy;
    double nextPoll = 0;
    bool fetching = false;
    int hoyolabEpoch = 0;
    std::optional<bool> wasFull;
    bool energyAnnouncedFull = false;
    bool energyOffline = false;
    bool energyAuthExpired = false;
    double lastEnergyOkAt = 0;
    std::string packError, packProgress, dialogueError;
    struct PackRequest {
        PackListing target;
        std::string extras;
        bool catalog = false;
    };
    // One worker owns one candidate. Replacing the waiting request never joins a busy worker.
    std::future<std::unique_ptr<PetPack>> packWorker;
    std::optional<PackRequest> checkingPack, waitingPack;
    PackListing builtinListing() const;
    void requestPack(PackListing target, bool catalog = true);
    void requestExternalPack(const std::string& path);
    void pollPack();
    void startPackWorker();
    bool commitPack(const PackRequest& request, PetPack& candidate, bool startup = false);
    bool rejectPack(const std::string& problem);
    bool manualPackPending = false;
    bool packFallbackNotice = false;
    std::string builtinPackDir, builtinExtrasDir;
    std::string currentPackId = "dereqina";
    double lastCursorSpeed = 0;
    double pettingDwell = 0;
    double grabPanelW = 144, grabPanelH = 156;
    bool sizeAppliedThisDrag = false;
    LoadedClip* shown = nullptr;
    LoadedClip* prevShown = nullptr;
    int shownIndex = 0, prevIndex = 0;
    bool shownFlip = false, prevFlip = false;
    double crossfade = 1, crossfadeElapsed = 1, crossfadeDuration = 0.18;
    int lastDrawnIndex = -1, lastDrawnFade = -1, lastDrawnTilt = 0, lastDrawnSquash = -1;
    bool lastDrawnFlip = false;
    std::optional<Rect> sillGuide;
    std::string lastMorning;
    bool seenIntro = false;
    double introAt = 0;
    bool menuOpen = false;
    // Tests pin the local clock. Production leaves this empty and reads the host.
    struct LocalClock {
        int year = 0, month = 0, day = 0, hour = 12, minute = 0;
    };
    std::optional<LocalClock> fakeClock;

    bool loadPack(const std::string& pack, const std::string& extras);
    bool tryExternalPack(const std::string& pack, const std::string& extras);
    bool restoreBuiltinPack();
    std::string packsRoot() const;
    std::vector<PackListing> listCharacterPacks() const;
    bool switchCharacterPack(const std::string& id);
    bool applySavedCharacterPack();
    void applyPackDialogue();
    std::string activePackId() const;
    std::string dialogueFilePath() const;
    std::string dialoguePreferenceKey() const;
    void loadPrefs(const std::string& file);
    bool prepareDialogueFile();
    void loadDialoguePreferences();
    void selectDialogue(bool builtin);
    void savePrefs();
    void start(double now);
    void tick();
    void grab(Pt p);
    void drag(Pt p);
    void release(int clicks, Pt p);
    void togglePass();
    void toggleHide();
    void hideFor(double minutes);
    void cancelHide();
    void setMode(CompanionMode m);
    void setWidth(int pt);
    void trigger(const std::string& clip);
    bool remind(const std::string& kind, double minutes, bool confirmedReplace = false);
    void cancelReminder();
    std::string reminderStatus() const;
    Polish::ManualEnergyCheck previewManualEnergy(const std::string& text, bool cancelled) const;
    bool applyManualEnergy(const std::string& text);
    void toggleFreeRoam();
    void toggleApproachCursor();
    void toggleSeekSill();
    void togglePinned();
    void stayHereOnSill();
    void resetToDefaults();
    void maybeShowIntro(double now);
    void returnToFloor();
    void refreshActivity(bool immediate = false);
    bool hitTest(Pt cursor) const;
    double visibleAlpha(Pt local) const;
    void render(Canvas& canvas);
    std::string activityName() const;
    std::string statusTitle() const;
    bool interactive() const;
    bool passThrough() const;
    bool quiet() const;
    bool canRespond() const;
    bool canClick() const;
    bool canAutonomous() const;
    bool motionReduced() const;
    bool lowPower() const;
    double panelW() const {
#ifdef _WIN32
        double s = screen.scale > 0.01 ? screen.scale : 1;
        return widthPt * s;
#else
        return widthPt;
#endif
    }
    double panelH() const {
#ifdef _WIN32
        return panelHeight(int(std::lround(panelW())), pack.manifest.frameWidth, pack.manifest.frameHeight);
#else
        return panelHeight(widthPt, pack.manifest.frameWidth, pack.manifest.frameHeight);
#endif
    }
    double floorOrigin(const Rect& area) const;
    Pt sitPoint() const;
    std::string selfTest();
    void linkHoYoLAB(const std::string& role, const std::string& server, const std::string& id, const std::string& token);
    bool unlinkHoYoLAB();
    void refreshHoYoLAB(bool force);
    std::string hoyolabStatus(bool compact) const;
    std::string energyFreshnessLine() const;
    Polish::EnergyFreshness energyFreshness() const;
    std::string maskedRole() const;
    int trayIndicator() const;
    std::string advertisedPassShortcut() const;
    std::string advertisedHideShortcut() const;
    std::string recoverySummary() const;
    std::string hideReason() const;
    std::string passReason() const;
    bool recoverShowCharacter();
    bool recoverInteraction();
    void applyHotkeyRegistration(bool passOK, bool hideOK, const std::string& passError, const std::string& hideError);

private:
    std::string playbackID(const std::string& id) const;
    void enterState(PetState next, const std::string& clip, double now, int firstFrame = 0);
    void dropToFloor(double now, DropCause cause = DropCause::Interrupted, double downward = 0, double horizontal = 0);
    void finishLanding(const Rect& area, double now, bool keepY = false);
    void advanceDrop(const Rect& area, double now);
    void advanceHop(const Rect& area, double now);
    void cancelPendingTurn() {
        if (deferredWalk && state == PetState::StopWalk) walkGoal.reset();
        deferredWalk.reset();
        turnWait = 0;
    }
    bool planWalk(double x, const Rect& area, double now);
    void chooseTarget(const Rect& area);
    void rest(double now);
    void advanceGait(const std::string& clip, const Rect& area);
    std::optional<Support> sill(Pt point, std::optional<Pt> pointer);
    bool land(const Rect& box, double x);
    bool tryPerch(Pt point, std::optional<unsigned long long> expected, const Support* shown, std::optional<Pt> pointer);
    bool trackSeat(double now);
    std::optional<std::pair<unsigned long long, Pt>> nearbySill(const Rect& area);
    void startVisit(std::pair<unsigned long long, Pt> planned, const Rect& area, double now);
    void launch(const Rect& area, double now);
    std::optional<Pt> visitTarget(const Rect& area);
    void tap(int count);
    void respond(const std::string& glyph);
    std::string nextLifeAction();
    void checkReminders(double now);
    void updateHeldPose(double now);
    void updatePreview(double now);
    void applyProtection(bool hide, double now, bool immediate = false);
    void restOnDisplay(const ScreenInfo& display, double now);
    std::vector<std::pair<unsigned long long, Rect>> windowRects();
    double seatLevel(const Rect& box, const Rect& area) const;
    void setSample(LoadedClip& clip, int index, bool flip);
    double strideSpeed() const;
    bool walking() const { return state == PetState::StartWalk || state == PetState::Walk || state == PetState::StopWalk; }
    ScreenInfo* screenFor(Pt p, std::vector<ScreenInfo>& screens);
    SpriteXform spriteXform() const;
    LocalClock localClock() const;
    int localHour() const;
    int localMinute() const;
    std::string localDayKey() const;
    bool reminderHoldsSpeech() const;
    bool maybeMorningGreet(double now);
    bool speak(const std::string& event, const std::string& notice = {}, bool full = false);
    void speakHeld(double now);
    void confirmTap();
    bool handlePetting(Pt cursor, double now);
    bool handleWelcome(Pt cursor, double now, double dt);
    bool titlebarBlocksHit(Pt cursor) const;
};
