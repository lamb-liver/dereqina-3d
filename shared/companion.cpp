#include "companion.hpp"
#include "motion.hpp"
#include "rules.hpp"
#include "version.hpp"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <ctime>
#include <random>
#include <sstream>
#include <utility>

static std::mt19937 rng{std::random_device{}()};
static double rnd(double a, double b) {
    if (b <= a) return a;
    return std::uniform_real_distribution<double>(a, b)(rng);
}

bool Companion::loadPack(const std::string& packPath, const std::string& extras) {
    if (builtinPackDir.empty()) {
        builtinPackDir = packPath;
        builtinExtrasDir = extras;
    }
    PetPack next;
    if (packPath.empty() || !next.load(packPath, extras)) {
        packError = next.error.empty() ? "路徑不合法或資料夾無法讀取" : next.error;
        return false;
    }
    pack.adopt(next);
    packDir = packPath;
    extrasDir = extras;
    packError.clear();
    return true;
}

bool Companion::tryExternalPack(const std::string& packPath, const std::string& extras) {
    PetPack next;
    if (!Polish::packPathSafe(packPath) || !next.load(packPath, extras)) {
        packError = next.error.empty() ? "路徑不合法或資料夾無法讀取" : next.error;
        packFallbackNotice = true;
        return false;
    }
    pack.adopt(next);
    packDir = packPath;
    extrasDir = extras;
    packError.clear();
    packFallbackNotice = false;
    queuedAction.reset();
    savePrefs();
    if (host) {
        enterState(PetState::Idle, "idle", host->uptime());
        host->requestRedraw();
    }
    return true;
}

bool Companion::restoreBuiltinPack() {
    if (builtinPackDir.empty()) return false;
    bool ok = loadPack(builtinPackDir, builtinExtrasDir);
    packFallbackNotice = false;
    packError.clear();
    prefs.remove("pet.packPath");
    savePrefs();
    if (ok && host) enterState(PetState::Idle, "idle", host->uptime());
    return ok;
}

void Companion::loadPrefs(const std::string& file) {
    bool hadFile = prefs.load(file);
    widthPt = prefs.integer("petWidthFallback.v1", 144);
    if (widthPt < 108 || widthPt > 216) widthPt = 144;
    auto m = prefs.str("companionMode");
    mode = m == "stay" ? CompanionMode::Stay : m == "quiet" ? CompanionMode::Quiet : CompanionMode::Free;
    emotesEnabled = prefs.flag("emotesEnabled", true);
    lifeEnabled = prefs.flag("lifeEnabled", true);
    strokesEnabled = prefs.flag("strokesEnabled", true);
    responsive = prefs.flag("pet.responses", true);
    exploreEnabled = prefs.flag("pet.explore", true);
    approachCursor = prefs.root.get("pet.approachCursor") ? prefs.flag("pet.approachCursor", true) : exploreEnabled;
    seekSill = prefs.root.get("pet.seekSill") ? prefs.flag("pet.seekSill", true) : exploreEnabled;
    exploreEnabled = approachCursor || seekSill;
    lockClickThrough = prefs.flag("lockClickThrough", false);
    hoverChrome = prefs.flag("pet.hoverChrome", true);
    freeRoamDesktop = prefs.flag("pet.freeRoamDesktop", false);
    avoidFullscreen = prefs.flag("pet.avoidFullscreen", true);
    batterySaver = prefs.flag("pet.batterySaver", true);
    pinned = prefs.flag("pet.pinned", true);
    followAllSpaces = prefs.flag("followAllSpaces", true);
    reduceMotion = prefs.flag("pet.reduceMotion", false);
    lastScreenKey = prefs.str("pet.lastScreenKey");
    lastFraction = prefs.num("pet.lastFraction", 0.82);
    globalHotkeys = prefs.flag("pet.globalHotkeys", false);
    auto loadChord = [&](const char* prefix, Safety::HotkeyChord& chord) {
        chord = {};
        chord.assigned = prefs.flag(std::string(prefix) + ".assigned", false);
        chord.key = unsigned(prefs.integer(std::string(prefix) + ".key", 0));
        chord.modifiers = unsigned(prefs.integer(std::string(prefix) + ".mods", 0));
        if (chord.assigned && chord.key)
            chord.label = Safety::chordLabel(platform, chord.key, chord.modifiers);
        else chord.assigned = false;
    };
    loadChord("pet.hotkey.pass", passHotkey);
    loadChord("pet.hotkey.hide", hideHotkey);
    int schema = prefs.integer("pet.hotkeys.schema", 0);
    if (schema < 2) {
        bool previouslyEnabled = prefs.flag("pet.globalHotkeys", hadFile);
        if (previouslyEnabled && !passHotkey.assigned && !hideHotkey.assigned) {
            unsigned mods = platform == Safety::Platform::Mac ? (Safety::MacOption | Safety::MacCommand)
                          : platform == Safety::Platform::Windows ? (Safety::WinAlt | Safety::WinSuper)
                          : (Safety::LinuxAlt | Safety::LinuxSuper);
            passHotkey = {true, unsigned('D'), mods, false, Safety::conflictsWithSystem(platform, 'D', mods),
                          Safety::chordLabel(platform, 'D', mods)};
            hideHotkey = {true, unsigned('H'), mods, false, Safety::conflictsWithSystem(platform, 'H', mods),
                          Safety::chordLabel(platform, 'H', mods)};
            hotkeyUpgradeNotice = passHotkey.conflict || hideHotkey.conflict;
        }
        prefs.setInt("pet.hotkeys.schema", 2);
    }
    globalHotkeys = passHotkey.assigned || hideHotkey.assigned;
    batteryPill = prefs.flag("pet.hoyolab.hoverPill", true);
    showCloseButton = prefs.flag("showCloseButton", false);
    social.contacts = std::min(8, std::max(0, prefs.integer("pet.contacts.v1", 0)));
    seenIntro = prefs.flag("pet.seenIntroHint", false);
    lastMorning = prefs.str("pet.lastMorningGreetDay");
    reminderKind = prefs.str("pet.reminder.kind");
    reminderFireAt = prefs.num("pet.reminder.fireAt", 0);
    reminderDue = prefs.flag("pet.reminder.due", false);
    reminderDelivered = prefs.flag("pet.reminder.delivered", false);
    auto savedPack = prefs.str("pet.packPath");
    if (!savedPack.empty() && savedPack != packDir) {
        if (!tryExternalPack(savedPack, extrasDir.empty() ? builtinExtrasDir : extrasDir)) {
            packFallbackNotice = true;
            prefs.remove("pet.packPath");
        }
    }
    hoyolabRole = prefs.str("pet.hoyolab.role");
    hoyolabServer = prefs.str("pet.hoyolab.server", "prod_gf_jp");
    hoyolabLinked = prefs.flag("pet.hoyolab.enabled", false) && !hoyolabRole.empty();
    if (hoyolabLinked) {
        EnergySnapshot snap;
        if (parseEnergySnapshot(prefs.str("pet.hoyolab.snapshot.v2"), snap) && snap.role == hoyolabRole && snap.server == hoyolabServer)
            energy = snap;
    }
}

void Companion::savePrefs() {
    if (!refuge && !screen.key.empty() && screen.visible.w > panelW()) {
        lastScreenKey = screen.key;
        lastFraction = clampd((position.x - screen.visible.minX()) / std::max(1.0, screen.visible.w - panelW()), 0, 1);
    }
    prefs.setInt("petWidthFallback.v1", widthPt);
    prefs.setStr("companionMode", mode == CompanionMode::Stay ? "stay" : mode == CompanionMode::Quiet ? "quiet" : "free");
    prefs.setFlag("emotesEnabled", emotesEnabled);
    prefs.setFlag("lifeEnabled", lifeEnabled);
    prefs.setFlag("strokesEnabled", strokesEnabled);
    prefs.setFlag("pet.responses", responsive);
    exploreEnabled = approachCursor || seekSill;
    prefs.setFlag("pet.explore", exploreEnabled);
    prefs.setFlag("pet.approachCursor", approachCursor);
    prefs.setFlag("pet.seekSill", seekSill);
    prefs.setFlag("lockClickThrough", lockClickThrough);
    prefs.setFlag("pet.hoverChrome", hoverChrome);
    prefs.setFlag("pet.freeRoamDesktop", freeRoamDesktop);
    prefs.setFlag("pet.avoidFullscreen", avoidFullscreen);
    prefs.setFlag("pet.batterySaver", batterySaver);
    prefs.setFlag("pet.pinned", pinned);
    prefs.setFlag("followAllSpaces", followAllSpaces);
    prefs.setFlag("pet.reduceMotion", reduceMotion);
    if (!lastScreenKey.empty()) prefs.setStr("pet.lastScreenKey", lastScreenKey);
    prefs.setNum("pet.lastFraction", lastFraction);
    prefs.setFlag("pet.globalHotkeys", passHotkey.assigned || hideHotkey.assigned);
    prefs.setInt("pet.hotkeys.schema", 2);
    auto saveChord = [&](const char* prefix, const Safety::HotkeyChord& chord) {
        prefs.setFlag(std::string(prefix) + ".assigned", chord.assigned);
        prefs.setInt(std::string(prefix) + ".key", int(chord.key));
        prefs.setInt(std::string(prefix) + ".mods", int(chord.modifiers));
    };
    saveChord("pet.hotkey.pass", passHotkey);
    saveChord("pet.hotkey.hide", hideHotkey);
    prefs.setFlag("pet.hoyolab.hoverPill", batteryPill);
    prefs.setFlag("showCloseButton", showCloseButton);
    prefs.setInt("pet.contacts.v1", social.contacts);
    prefs.setFlag("pet.seenIntroHint", seenIntro);
    if (!lastMorning.empty()) prefs.setStr("pet.lastMorningGreetDay", lastMorning);
    if (!reminderKind.empty()) {
        prefs.setStr("pet.reminder.kind", reminderKind);
        prefs.setNum("pet.reminder.fireAt", reminderFireAt);
        prefs.setFlag("pet.reminder.due", reminderDue);
        prefs.setFlag("pet.reminder.delivered", reminderDelivered);
    } else {
        prefs.remove("pet.reminder.kind");
        prefs.remove("pet.reminder.fireAt");
        prefs.remove("pet.reminder.due");
        prefs.remove("pet.reminder.delivered");
    }
    if (!packDir.empty() && packDir != builtinPackDir) prefs.setStr("pet.packPath", packDir);
    else prefs.remove("pet.packPath");
    prefs.setFlag("pet.hoyolab.enabled", hoyolabLinked);
    prefs.setStr("pet.hoyolab.role", hoyolabRole);
    prefs.setStr("pet.hoyolab.server", hoyolabServer);
    if (energy) prefs.setStr("pet.hoyolab.snapshot.v2", energySnapshotJson(*energy));
    prefs.save();
}

double Companion::floorOrigin(const Rect& area) const {
    double inset = 4 + (156 - panelH()) * pack.manifest.footYFrac;
    return area.minY() + std::max(0.0, std::round(inset));
}

Pt Companion::sitPoint() const {
    return {position.x + panelW() * pack.manifest.sitXFrac, position.y + panelH() * pack.manifest.seatYFrac};
}

bool Companion::quiet() const { return mode == CompanionMode::Quiet; }
bool Companion::passThrough() const {
    return lockClickThrough || (temporaryUntil && host && host->unixNow() < *temporaryUntil);
}
bool Companion::interactive() const {
    if (snoozeUntil && host && host->unixNow() < *snoozeUntil) return false;
    if (shielded && *shielded) return false;
    return true;
}
bool Companion::motionReduced() const { return Polish::reduceMotionActive(reduceMotion, systemReduceMotion); }
bool Companion::canClick() const { return responsive && Polish::quietAllowsUserClick(quiet(), interactive(), passThrough()); }
bool Companion::canRespond() const { return canClick(); }
bool Companion::canAutonomous() const {
    return canClick() && Polish::quietAllowsAutonomy(quiet(), interactive(), passThrough(), motionReduced(), lowPower()) && lifeEnabled;
}
bool Companion::lowPower() const { return batterySaver && onBatteryPower; }

std::string Companion::playbackID(const std::string& id) const {
    if (pack.hasPoses && !facingLeft && (id == "start" || id == "walk" || id == "stop")) return "right" + id;
    return id;
}

double Companion::strideSpeed() const { return 50.6 * panelW() / 144.0; }

void Companion::setSample(LoadedClip& clip, int index, bool flip) {
    shown = &clip;
    shownIndex = std::max(0, std::min(clip.spec.frames - 1, index));
    shownFlip = flip;
}

void Companion::enterState(PetState next, const std::string& clip, double now, int firstFrame) {
    if (next != PetState::Falling && next != PetState::Landing) drop.reset();
    if (next != PetState::Walk && next != PetState::StartWalk && next != PetState::StopWalk) walkGoal.reset();
    if (next != PetState::Hopping) hop.reset();
    std::string asset = playbackID(clip);
    LoadedClip& c = pack.clip(asset);
    if (c.spec.id != asset) {
        if (!refuge) dropToFloor(now);
        else enterState(PetState::Idle, "idle", now);
        return;
    }
    strokes.interrupt();
    bool flip = !pack.hasPoses && !facingLeft && (clip == "start" || clip == "walk" || clip == "stop");
    int target = std::min(c.spec.frames - 1, std::max(0, firstFrame));
    bool instant = next == PetState::Landing || (state == PetState::Falling && next == PetState::Landing);
    bool nextFlip = !pack.hasPoses && !facingLeft && (clip == "start" || clip == "walk" || clip == "stop");
    std::string prevClip = shown ? shown->spec.id : "";
    auto closestFrame = [&](int lo, int hi, int step) {
        int best = target;
        double bestScore = 1e9;
        for (int i = lo; i <= hi; i += std::max(1, step)) {
            double score = 0;
            int samples = 0;
            for (int y = 0; y < c.spec.maskHeight; y += 4) {
                for (int x = 0; x < c.spec.maskWidth; x += 4) {
                    double nx = (x + 0.5) / c.spec.maskWidth;
                    double ny = 1.0 - (y + 0.5) / c.spec.maskHeight;
                    bool a = shown->alpha(shownIndex, nx, ny, shownFlip) > 0.1;
                    bool b = c.alpha(i, nx, ny, flip) > 0.1;
                    if (a != b) score += 1;
                    samples++;
                }
            }
            score = samples ? score / samples : 1;
            if (score < bestScore) { bestScore = score; best = i; }
        }
        return best;
    };
    // Returning to a loop should resume near the pose we left, not snap to frame 0.
    if ((next == PetState::Idle || next == PetState::Perched) && firstFrame == 0 && shown && c.spec.loop &&
        shown->spec.id != c.spec.id && !shown->mask.empty() && !c.mask.empty()) {
        target = closestFrame(0, c.spec.frames - 1, 1);
    }
    if (next == PetState::StopWalk && firstFrame == 0 && shown && !shown->mask.empty() && !c.mask.empty()) {
        bool early = state == PetState::StartWalk && shownIndex < 8;
        int lo = early ? 10 : 0;
        int hi = std::min(c.spec.frames - 1, early ? 17 : 9);
        if (lo <= hi) target = closestFrame(lo, hi, 1);
    }
    bool blend = shown && Polish::allowCrossfade(shownFlip, nextFlip, prevClip, asset, instant, motionReduced());
    if (blend) {
        prevShown = shown;
        prevIndex = shownIndex;
        prevFlip = shownFlip;
        crossfade = 0;
        crossfadeElapsed = 0;
        bool gait = next == PetState::Walk || next == PetState::StopWalk || next == PetState::StartWalk;
        double poseDiff = 0;
        if (shown && !shown->mask.empty() && !c.mask.empty()) {
            int samples = 0;
            for (int y = 0; y < c.spec.maskHeight; y += 4) {
                for (int x = 0; x < c.spec.maskWidth; x += 4) {
                    double nx = (x + 0.5) / c.spec.maskWidth;
                    double ny = 1.0 - (y + 0.5) / c.spec.maskHeight;
                    bool a = shown->alpha(shownIndex, nx, ny, shownFlip) > 0.1;
                    bool b = c.alpha(target, nx, ny, flip) > 0.1;
                    if (a != b) poseDiff += 1;
                    samples++;
                }
            }
            poseDiff = samples ? poseDiff / samples : 1;
        }
        bool large = Polish::largePoseChange(prevClip, asset) || Polish::dissimilarPose(poseDiff);
        crossfadeDuration = motionReduced() ? 0 : crossfadeSeconds(false, gait, large);
    } else {
        prevShown = nullptr;
        crossfade = 1;
        crossfadeElapsed = crossfadeDuration;
    }
    releaseBridge.reset();
    if (pack.hasPoses && shown && (shown->spec.id == "wriggle" || shown->spec.id == "wind")) {
        if (next == PetState::SitDown) releaseBridge = "settle";
        if (next == PetState::Falling && drop && drop->cause == DropCause::Release) {
            auto curve = Polish::landingCurve(drop->height, drop->topSpeed, panelW() / 144.0);
            if (curve.flightBlend >= 0.55) releaseBridge = "flight";
        }
    }
    if (releaseBridge) {
        prevShown = nullptr;
        crossfade = 1;
    }
    state = next;
    activeClipID = clip;
    clipTime = (next == PetState::StopWalk || next == PetState::Action) ? double(target) / c.spec.fps : 0;
    gaitClipTime = clipTime * 30;
    phaseOffset = target;
    frameIndex = phaseOffset;
    pack.setActiveClip(asset);
    if (releaseBridge) {
        LoadedClip& tr = pack.clip(*releaseBridge);
        if (tr.spec.id == *releaseBridge) setSample(tr, 0, false);
        else setSample(c, target, flip);
    } else setSample(c, target, flip);
    if (host) host->requestRedraw();
}

void Companion::start(double now) {
    previousTime = now;
    nextLifeAt = now + rnd(14, 28);
    nextVisitAt = now + rnd(12, 24);
    introAt = now + 1.2;
    auto screens = host->screens();
    if (!screens.empty()) screen = screens.front();
    originalScreenMissing = false;
    if (!lastScreenKey.empty()) {
        bool found = false;
        for (auto& s : screens) if (s.key == lastScreenKey) { screen = s; found = true; break; }
        if (!found && !screens.empty()) {
            screen = screens.front();
            originalScreenMissing = true;
        }
    }
    if (prefs.root.get("pet.lastFraction")) {
        double frac = std::min(1.0, std::max(0.0, lastFraction));
        position = {screen.visible.minX() + std::max(0.0, screen.visible.w - panelW()) * frac, floorOrigin(screen.visible), panelW(), panelH()};
    } else {
        position = {screen.visible.maxX() - panelW() - 24, floorOrigin(screen.visible), panelW(), panelH()};
    }
    lastScreenKey = screen.key;
    enterState(PetState::Idle, "idle", now);
    host->place(position);
    host->setVisible(true);
    if (originalScreenMissing) host->showHint(Product::missingScreenMessage(), "info", 5, false, 1);
    if (hoyolabLinked) refreshHoYoLAB(true);
}

void Companion::maybeShowIntro(double now) {
    Product::IntroGate gate;
    gate.seen = seenIntro;
    gate.characterVisible = interactive() && !refuge;
    gate.hiddenByAvoidance = shielded && *shielded;
    gate.hiddenByRule = !interactive() && !(snoozeUntil && host && host->unixNow() < *snoozeUntil);
    gate.asleep = false;
    if (!Product::canConsumeIntro(gate) || now < introAt) return;
    host->showHint(Product::introHintText(false), "info", 6, false, 1);
    seenIntro = true;
    savePrefs();
    introAt = 1e18;
}

void Companion::respond(const std::string& glyph) {
    if (!emotesEnabled || passThrough() || !interactive()) return;
    if (motionReduced()) {
        emoteGlyph = glyph;
        emoteAge = 0;
        emoteDuration = 1.35;
        emoteDrift = 0;
        return;
    }
    emoteGlyph = glyph;
    emoteAge = 0;
    emoteDuration = 1.35;
    emoteDrift = 3;
}

void Companion::tap(int count) {
    singleTapUntil = 0;
    anticipation.reset();
    double now = host->uptime();
    if (canClick() && count == 1 && social.contact(now)) savePrefs();
    inactivity.note(now);
    life.noteInteraction();
    if (count >= 2) {
        if (count == 2 && pack.stretchEnabled()) {
            trigger("stretch");
            respond("✦");
        }
        return;
    }
    PetTouch zone = canClick() && pack.hasPoses ? grabbedZone : PetTouch::Coat;
    switch (zone) {
    case PetTouch::Head: respond("♥"); break;
    case PetTouch::LeftShoe:
    case PetTouch::RightShoe: respond("!"); break;
    case PetTouch::Shoulder: respond("✦"); break;
    case PetTouch::Coat: respond("♪"); break;
    }
    if (seat) {
        standAt = std::max(standAt, now + 6);
        if (state == PetState::Perched && canClick() && pack.hasPoses) {
            std::string id = (zone == PetTouch::LeftShoe || zone == PetTouch::RightShoe) ? "swing" : "seatpat";
            if (activeClipID != id) enterState(PetState::Perched, id, now);
        }
        return;
    }
    if (state == PetState::Idle && canClick() && pack.hasPoses) {
        anticipation = {"look", now};
        pack.prefetch("look");
    }
    pendingClicks = 1;
    singleTapUntil = now + 0.35;
}

void Companion::trigger(const std::string& clipID) {
    singleTapUntil = 0;
    if (refuge || (shielded && *shielded) || (clipID == "stretch" && !pack.stretchEnabled())) return;
    double now = host->uptime();
    social.rest();
    if (state == PetState::Action) {
        if (activeClipID != clipID) queuedAction = clipID;
        return;
    }
    if (walking()) {
        visit.reset();
        queuedAction = clipID;
        if (state != PetState::StopWalk) enterState(PetState::StopWalk, "stop", now);
        return;
    }
    if (drop || state == PetState::Rising) {
        queuedAction = clipID;
        return;
    }
    if (seat) {
        stayOnSill = false;
        queuedAction = clipID;
        enterState(PetState::Rising, "rise", now);
        return;
    }
    visit.reset();
    facingLeft = false;
    enterState(PetState::Action, clipID, now);
}

void Companion::grab(Pt p) {
    grabbedZone = touchZone((p.x - position.x) / panelW(), (p.y - position.y) / panelH(), seat.has_value(), pack.hitZones);
    curiosity.reset(5);
    motion = FollowThrough();
    social.rest();
    if (canClick() && pack.hasPoses) pack.prefetch("look");
    emoteGlyph.clear();
    strokes.interrupt();
    singleTapUntil = 0;
    anticipation.reset();
    queuedAction.reset();
    preview.reset();
    sillGuide.reset();
    if (hop) dropToFloor(host->uptime());
    held = Pt{p.x - position.x, p.y - position.y};
    grabPanelW = panelW();
    grabPanelH = panelH();
    sizeAppliedThisDrag = false;
    hop.reset();
    dragMotion.begin(p, host->uptime());
    grabStart = p;
    lastPointer = p;
    dragged = false;
}

void Companion::drag(Pt p) {
    if (!held) return;
    if (!dragged && !Polish::dragExceeded(p.x - grabStart.x, p.y - grabStart.y)) return;
    double now = host->uptime();
    if (!dragged) {
        pack.prefetch("rise");
        if (pack.hasPoses && canClick() && !lowPower() && !motionReduced()) pack.prefetch("wind");
        bool fromSeat = seat.has_value() || (shown && (shown->spec.id == "perch" || shown->spec.id == "swing" ||
                                                       shown->spec.id == "seatpat" || shown->spec.id == "sit"));
        // A seated pose cannot stay in the air. Start the held pose at once.
        liftTime = fromSeat ? now - 0.12 : now;
        singleTapUntil = 0;
        anticipation.reset();
        queuedAction.reset();
    }
    lastPointer = p;
    dragMotion.sample(p, now);
    dragged = true;
    inactivity.note(now);
    life.noteInteraction();
    visit.reset();
    seat.reset();
    queuedAction.reset();
    invalidSeatSince = -1;
    insideShelf = false;
    auto screens = host->screens();
    ScreenInfo* next = nullptr;
    for (auto& s : screens) {
        if (s.visible.w < 32 || s.visible.h < 32) continue;
        if (s.frame.contains(p.x, p.y)) { next = &s; break; }
    }
    if (next && next->key != screen.key) {
        screen = *next;
        if (!sizeAppliedThisDrag && (std::abs(screen.scale - 1) > 0.01 || std::abs(panelW() - grabPanelW) > 0.5)) {
            Polish::GrabAnchor grab{held->x, held->y, grabPanelW, grabPanelH};
            grab = Polish::rescaleGrab(grab, panelW(), panelH());
            held = Pt{grab.x, grab.y};
            sizeAppliedThisDrag = true;
        }
    }
    Rect rect = screen.visible;
    position.x = clampd(p.x - held->x, rect.minX(), rect.maxX() - panelW());
    position.y = clampd(p.y - held->y, rect.minY(), rect.maxY() - panelH());
    position.w = panelW();
    position.h = panelH();
    host->place(position);
    updateHeldPose(now);
}

void Companion::updatePreview(double now) {
    if (!dragged || !held || !interactive() || passThrough()) {
        preview.reset();
        sillGuide.reset();
        return;
    }
    auto hit = sill(sitPoint(), lastPointer);
    if (!hit) { preview.reset(); sillGuide.reset(); return; }
    preview = hit;
    sillGuide = hit->line.offsetBy(-position.x, -position.y);
    (void)now;
}

void Companion::updateHeldPose(double now) {
    updatePreview(now);
    double t = now - liftTime - 0.12;
    Vec v = dragMotion.velocity(now);
    auto level = lowPower() ? std::optional<int>{} : motion.sample(v, now, panelW() / 144.0);
    if (t >= 0 && canRespond() && pack.hasPoses) {
        std::string name = level ? "wind" : "wriggle";
        LoadedClip& c = pack.clip(name);
        if (c.spec.id == name) {
            double f = std::min(t, 2.4) + std::max(0.0, t - 2.4) * 0.36;
            int index = (level.value_or(0)) * 24 + int(f * c.spec.fps) % 24;
            if (!shown || (shown->spec.id != "wriggle" && shown->spec.id != "wind")) {
                bool fromSeat = shown && (shown->spec.id == "perch" || shown->spec.id == "swing" ||
                                          shown->spec.id == "seatpat" || shown->spec.id == "sit");
                if (fromSeat) {
                    prevShown = nullptr;
                    crossfade = 1;
                    crossfadeElapsed = crossfadeDuration;
                } else {
                    prevShown = shown;
                    prevIndex = shownIndex;
                    prevFlip = shownFlip;
                    crossfade = 0;
                    crossfadeElapsed = 0;
                    crossfadeDuration = motionReduced() ? 0 : 0.12;
                }
            }
            setSample(c, index, false);
        }
    }
    if (prevShown) {
        crossfadeElapsed += 1.0 / 30.0;
        if (crossfadeDuration <= 0 || crossfadeElapsed >= crossfadeDuration) { prevShown = nullptr; crossfade = 1; }
        else {
            double u = crossfadeElapsed / crossfadeDuration;
            crossfade = u * u * (3 - 2 * u);
        }
    }
    double clearance = position.y - floorOrigin(screen.visible);
    double freedom = clampd(clearance / 32, 0, 1);
    double dt = 1.0 / 30.0;
    sway.advance(v.dx, dt, true, preview ? 0 : freedom);
    dragTilt = sway.angle;
}

void Companion::release(int clicks, Pt p) {
    if (!held) return;
    auto shownPreview = preview;
    if (p.x != lastPointer.x || p.y != lastPointer.y) drag(p);
    held.reset();
    double now = host->uptime();
    previousTime = now;
    if (dragged && tryPerch(sitPoint(), std::nullopt, shownPreview ? &*shownPreview : nullptr, p)) {
        respond("♪");
        dragged = false;
        return;
    }
    if (dragged) {
        dragged = false;
        Vec impulse = dragMotion.release(now);
        dropToFloor(now, DropCause::Release, impulse.dy, impulse.dx);
        return;
    }
    if (!drop) tap(clicks);
}

void Companion::dropToFloor(double now, DropCause cause, double downward, double horizontal) {
    curiosity.reset();
    strokes.interrupt();
    singleTapUntil = 0;
    walkGoal.reset();
    drop.reset();
    seat.reset();
    visit.reset();
    hop.reset();
    insideShelf = false;
    nextVisitAt = now + rnd(35, 70);
    Rect area = screen.visible;
    position.x = clampd(position.x, area.minX(), area.maxX() - panelW());
    if (freeRoamDesktop) {
        position.y = clampd(position.y, floorOrigin(area), area.maxY() - panelH());
        finishLanding(area, now, true);
        return;
    }
    double height = position.y - floorOrigin(area);
    if (height <= Polish::kLowDropHeight) { finishLanding(area, now); return; }
    double start = 31;
    if (shown) {
        double progress = double(shownIndex) / std::max(1, shown->spec.frames - 1);
        if (shown->spec.id == "perch" || shown->spec.id == "swing" || shown->spec.id == "seatpat") start = 0;
        else if (shown->spec.id == "rise") start = progress * 35;
        else if (shown->spec.id == "sit") start = (1 - progress) * 35;
    }
    DropPlan plan(cause, height, panelW() / 144.0, downward, start, position.x, horizontal, area.minX(),
                  std::max(area.minX(), area.maxX() - panelW()));
    drop = plan;
    facingLeft = false;
    LoadedClip& rise = pack.clip("rise");
    bool valid = rise.spec.id == "rise" && rise.spec.frames >= 12;
    enterState(PetState::Falling, valid ? "rise" : "idle", now, valid ? plan.index(0, rise.spec.frames) : 0);
}

void Companion::advanceDrop(const Rect& area, double now) {
    if (!drop) { finishLanding(area, now); return; }
    if (state == PetState::Falling) {
        position.x = drop->horizontal(clipTime);
        position.y = floorOrigin(area) + drop->remaining(clipTime);
        host->place(position);
        if (clipTime >= drop->contactTime()) {
            state = PetState::Landing;
            auto curve = Polish::landingCurve(drop->height, drop->topSpeed, panelW() / 144.0);
            squash.impact(drop->topSpeed * std::max(0.15, curve.impact), panelW() / 144.0);
            prevShown = nullptr;
            crossfade = 1;
        }
    }
    if (clipTime >= drop->duration()) finishLanding(area, now);
}

void Companion::finishLanding(const Rect& area, double now, bool keepY) {
    if (!keepY) position.y = floorOrigin(area);
    host->place(position);
    drop.reset();
    auto pending = queuedAction;
    queuedAction.reset();
    facingLeft = false;
    stateTimeLeft = rnd(1.5, 3.5);
    if (pending) enterState(PetState::Action, *pending, now);
    else enterState(PetState::Idle, "idle", now);
}

double Companion::seatLevel(const Rect& box, const Rect& area) const {
    return std::min(box.maxY(), area.maxY() - panelH() * (1 - pack.manifest.seatYFrac));
}

std::vector<std::pair<unsigned long long, Rect>> Companion::windowRects() {
    std::vector<std::pair<unsigned long long, Rect>> out;
    for (auto& w : host->windows()) {
        if (!w.onScreen || w.layer != 0 || w.bounds.w < 90 || w.bounds.h < 48) continue;
        out.push_back({w.id, w.bounds});
    }
    return out;
}

bool Companion::land(const Rect& box, double x) {
    Rect area = screen.visible;
    double y = seatLevel(box, area);
    if (y < box.minY() + 8 || box.maxY() > area.maxY() + 32) return false;
    double anchorX = x - panelW() * pack.manifest.sitXFrac;
    Pt origin{clampd(anchorX, area.minX(), area.maxX() - panelW()), y - panelH() * pack.manifest.seatYFrac};
    if (origin.y + panelH() * 0.88 > area.maxY() || origin.y < area.minY() - 6) return false;
    insideShelf = y < box.maxY() - 0.5;
    position = {origin.x, origin.y, panelW(), panelH()};
    host->place(position);
    return true;
}

std::optional<Support> Companion::sill(Pt point, std::optional<Pt> pointer) {
    Rect area = screen.visible;
    double anchor = panelW() * pack.manifest.sitXFrac;
    double base = panelH() * pack.manifest.seatYFrac;
    auto windows = windowRects();
    std::vector<Rect> front;
    for (auto& item : windows) {
        Rect box = item.second;
        double y = seatLevel(box, area);
        bool nearPointer = pointer && std::abs(pointer->y - box.maxY()) <= 20 && pointer->x >= box.minX() && pointer->x <= box.maxX();
        bool nearHip = std::abs(point.y - box.maxY()) <= 28.000001;
        double sole = point.y - base + panelH() * pack.manifest.footYFrac;
        bool nearSole = pointer && std::abs(sole - box.maxY()) <= 14;
        bool topEdge = pointer && y < box.maxY() && std::abs(point.y - y) <= 3 && box.maxY() <= area.maxY() + 32;
        bool xok = (box.minX() <= point.x + 1e-6 && point.x <= box.maxX() + 1e-6) || nearPointer;
        if ((nearPointer || nearHip || nearSole || topEdge) && (pointer || y >= box.maxY() - 1e-6) &&
            box.maxY() <= area.maxY() + 32 && y >= box.minY() + 8 && y - base >= area.minY() - 1e-6 && xok) {
            auto insets = Safety::titlebarInsets(platform);
            double left = std::max(box.minX() + insets.left, area.minX() + anchor);
            double right = std::min(box.maxX() - insets.right, area.maxX() - panelW() + anchor);
            if (left <= right) {
                double x = clampd(point.x, left, right);
                if ((nearPointer || std::abs(x - point.x) <= 24.01) && Safety::seatClearsTitlebar(x, box.minX(), box.maxX(), insets)) {
                    double lip = std::min(box.maxY() - 5, y - 1);
                    bool covered = false;
                    if (y < box.maxY() - 0.5)
                        for (auto& f : front) if (f.contains(x, box.maxY() - 5)) covered = true;
                    if (!covered) {
                        double half = std::min(58.0, panelW() * 0.34);
                        double lo = std::max(box.minX() + 2, x - half);
                        double hi = std::min(box.maxX() - 2, x + half);
                        for (auto& cover : front) if (cover.minY() <= lip && cover.maxY() > lip) {
                            if (cover.maxX() <= x) lo = std::max(lo, cover.maxX() + 1);
                            else hi = std::min(hi, cover.minX() - 1);
                        }
                        if (x - lo >= 12 && hi - x >= 12)
                            return Support{item.first, box, x, Rect{lo, y - 1.5, hi - lo, 3}};
                    }
                }
            }
        }
        front.push_back(box);
    }
    return std::nullopt;
}

bool Companion::tryPerch(Pt point, std::optional<unsigned long long> expected, const Support* shownSupport, std::optional<Pt> pointer) {
    auto target = sill(point, pointer);
    if (!target) return false;
    if (expected && *expected != target->id) return false;
    if (shownSupport && (shownSupport->id != target->id || std::abs(shownSupport->box.maxY() - target->box.maxY()) > 6)) return false;
    if (!land(target->box, target->x)) return false;
    double now = host->uptime();
    seat = Seat{target->id, (target->x - target->box.minX()) / target->box.w};
    nextSwing = rnd(1.2, 2.8);
    trackedWindow = target->box;
    visit.reset();
    hop.reset();
    invalidSeatSince = -1;
    stableSince = now;
    standAt = now + rnd(24, 45);
    facingLeft = false;
    enterState(PetState::SitDown, "sit", now);
    return true;
}

bool Companion::trackSeat(double now) {
    if (!seat) { dropToFloor(now, DropCause::LostSupport); return false; }
    auto windows = windowRects();
    double grace = 0.08;
    for (size_t i = 0; i < windows.size(); i++) {
        if (windows[i].first != seat->id) continue;
        Rect box = windows[i].second;
        double x = box.minX() + box.w * seat->fraction;
        grace = 0.20;
        double level = seatLevel(box, screen.visible);
        double lip = std::min(box.maxY() - 5, level - 1);
        bool blocked = false;
        for (size_t j = 0; j < i; j++)
            if (windows[j].second.contains(x, lip) || windows[j].second.contains(x, box.maxY() - 5)) blocked = true;
        if (!blocked && land(box, x)) {
            trackedWindow = box;
            invalidSeatSince = -1;
            return true;
        }
    }
    if (invalidSeatSince < 0) invalidSeatSince = now;
    if (now - invalidSeatSince < grace) return true;
    stayOnSill = false;
    dropToFloor(now, DropCause::LostSupport);
    return false;
}

std::optional<std::pair<unsigned long long, Pt>> Companion::nearbySill(const Rect& area) {
    auto windows = windowRects();
    double base = panelH() * pack.manifest.seatYFrac;
    double ax = panelW() * pack.manifest.sitXFrac;
    std::optional<std::pair<unsigned long long, Pt>> best;
    double bestScore = 1e300;
    double floor = floorOrigin(area);
    for (size_t index = 0; index < windows.size(); index++) {
        auto [id, box] = windows[index];
        double y = box.maxY(), rise = y - base - floor;
        auto insets = Safety::titlebarInsets(platform);
        double left = std::max(box.minX() + insets.left, area.minX() + ax);
        double right = std::min(box.maxX() - insets.right, area.maxX() - panelW() + ax);
        if (rise < 16 || rise > 2 * panelH() || y - base + panelH() > area.maxY() || left > right) continue;
        double xs[] = {clampd(sitPoint().x, left, right), left, right, (left + right) / 2};
        for (double x : xs) {
            double dx = std::abs(x - sitPoint().x);
            if (dx >= 3.6 * panelW()) continue;
            Rect clearance{x - 14, y - 7, 28, 8};
            bool covered = false;
            for (size_t j = 0; j < index; j++) if (windows[j].second.intersects(clearance)) covered = true;
            if (covered) continue;
            double score = dx + 0.55 * rise;
            if (score < bestScore) { bestScore = score; best = {id, Pt{x, y}}; }
        }
    }
    return best;
}

std::optional<Pt> Companion::visitTarget(const Rect& area) {
    if (!visit) return std::nullopt;
    auto hit = sill(visit->second, std::nullopt);
    if (!hit || hit->id != visit->first || std::abs(hit->box.maxY() - visit->second.y) >= 3) return std::nullopt;
    Pt origin{hit->x - panelW() * pack.manifest.sitXFrac, hit->box.maxY() - panelH() * pack.manifest.seatYFrac};
    double rise = origin.y - floorOrigin(area);
    if (origin.x < area.minX() || origin.x + panelW() > area.maxX() || origin.y + panelH() > area.maxY() || rise < 0 || rise > 2 * panelH())
        return std::nullopt;
    return origin;
}

void Companion::startVisit(std::pair<unsigned long long, Pt> planned, const Rect& area, double now) {
    visit = planned;
    auto goal = visitTarget(area);
    if (!goal) { visit.reset(); return; }
    if (!planWalk(goal->x, area, now)) launch(area, now);
}

void Companion::launch(const Rect& area, double now) {
    auto goal = visitTarget(area);
    if (!goal || !visit || std::abs(goal->x - position.x) > strideSpeed() * 36 / 30 + 5) { rest(now); return; }
    if (goal->y - position.y <= 4 && std::abs(goal->x - position.x) < 4) {
        if (!tryPerch(visit->second, visit->first, nullptr, std::nullopt)) rest(now);
        return;
    }
    LoadedClip& rise = pack.clip("rise");
    if (rise.spec.id != "rise") { rest(now); return; }
    facingLeft = false;
    checkedLaunch = checkedCrest = false;
    hop = SillHop({position.x, position.y}, *goal, panelW() / 144.0, area.maxY() - panelH());
    enterState(PetState::Hopping, "rise", now, hop->index(0, rise.spec.frames));
}

void Companion::advanceHop(const Rect& area, double now) {
    if (!hop || !visit) { dropToFloor(now); return; }
    bool leaving = !checkedLaunch && clipTime >= hop->prepare;
    bool crest = !checkedCrest && clipTime >= hop->prepare + hop->flight * 0.65;
    if (leaving || crest) {
        auto end = visitTarget(area);
        if (!end || hypot2(end->x - hop->to.x, end->y - hop->to.y) >= 3) {
            if (leaving) rest(now);
            else dropToFloor(now, DropCause::LostSupport);
            return;
        }
        if (leaving) checkedLaunch = true;
        if (crest) checkedCrest = true;
    }
    Pt p = hop->point(clipTime);
    position.x = p.x; position.y = p.y;
    host->place(position);
    if (clipTime >= hop->duration()) {
        if (!visitTarget(area) || !tryPerch(visit->second, visit->first, nullptr, std::nullopt))
            dropToFloor(now, DropCause::LostSupport);
    }
}

bool Companion::planWalk(double x, const Rect& area, double now) {
    double right = std::max(area.minX(), area.maxX() - panelW());
    double goal = clampd(x, area.minX(), right);
    double delta = goal - position.x;
    double minimumWalk = strideSpeed() * (26 + 10) / 30 + 2;
    if (std::abs(delta) < minimumWalk) return false;
    bool wantLeft = delta < 0;
    if (walking() && wantLeft != facingLeft) {
        pendingWalkLeft = wantLeft;
        deferredWalk = goal;
        turnWait = 0.22;
        if (state != PetState::StopWalk) enterState(PetState::StopWalk, "stop", host ? host->uptime() : 0);
        return true;
    }
    if (wantLeft != facingLeft && turnWait <= 0 && !deferredWalk) {
        pendingWalkLeft = wantLeft;
        deferredWalk = goal;
        turnWait = 0.22;
        return true;
    }
    facingLeft = wantLeft;
    turnGate.snap(facingLeft);
    deferredWalk.reset();
    turnWait = 0;
    double stride = strideSpeed() * 0.6;
    double edges = facingLeft ? position.x - area.minX() : right - position.x;
    double fixed = strideSpeed() * 36 / 30;
    int count = int(std::max(0.0, std::round((std::abs(delta) - fixed) / stride)));
    walkCycles = std::min(count, int(std::max(0.0, std::floor((edges - fixed) / stride))));
    double sign = facingLeft ? -1 : 1;
    walkGoal = position.x + sign * (fixed + stride * walkCycles);
    walkElapsed = 0;
    walkSpan = stride * walkCycles;
    walkOrigin = position.x + sign * strideSpeed() * 26 / 30;
    walkSpeed = 0;
    lastWalkX = position.x;
    walkCyclesDone = 0;
    midWalkPaused = false;
    enterState(PetState::StartWalk, "start", now);
    return true;
}

void Companion::chooseTarget(const Rect& area) {
    double reach = std::min(area.w * 0.6, strideSpeed() * rnd(3, 7));
    double left = position.x - area.minX();
    double right = area.maxX() - panelW() - position.x;
    double minimumWalk = strideSpeed() * 36 / 30 + 2;
    std::vector<std::pair<double, double>> dirs;
    if (left >= minimumWalk) dirs.push_back({-1, left});
    if (right >= minimumWalk) dirs.push_back({1, right});
    if (dirs.empty()) { stateTimeLeft = 5; return; }
    auto direction = dirs[rng() % dirs.size()];
    double length = rnd(minimumWalk, std::max(minimumWalk, std::min(reach, direction.second)));
    if (!planWalk(position.x + direction.first * length, area, host->uptime())) stateTimeLeft = 3;
}

void Companion::rest(double now) {
    visit.reset();
    facingLeft = false;
    enterState(PetState::Idle, "idle", now);
    stateTimeLeft = rnd(2.5, 5);
}

void Companion::advanceGait(const std::string& clip, const Rect& area) {
    LoadedClip& specClip = shown ? *shown : pack.clip(clip);
    double f = std::min(clipTime, double(specClip.spec.frames) / specClip.spec.fps) * 30.0;
    double d = gaitTravel(clip, f) - gaitTravel(clip, gaitClipTime);
    gaitClipTime = f;
    if (d <= 0) return;
    double ptPerUnit = strideSpeed() / (0.19 * 30.0);
    double dx = d * ptPerUnit * (facingLeft ? -1 : 1);
    if (walkGoal) {
        double remaining = *walkGoal - position.x;
        dx = dx < 0 ? std::max(dx, std::min(0.0, remaining)) : std::min(dx, std::max(0.0, remaining));
    }
    position.x = clampd(position.x + dx, area.minX(), area.maxX() - panelW());
    host->place(position);
}

int Companion::localHour() const {
    std::time_t t = std::time(nullptr);
    std::tm tm{};
#ifdef _WIN32
    localtime_s(&tm, &t);
#else
    localtime_r(&t, &tm);
#endif
    return tm.tm_hour;
}

std::string Companion::nextLifeAction() {
    int hour = localHour();
    if (Rules::morningHour(hour)) {
        std::time_t t = std::time(nullptr);
        std::tm tm{};
#ifdef _WIN32
        localtime_s(&tm, &t);
#else
        localtime_r(&t, &tm);
#endif
        char day[32];
        std::snprintf(day, sizeof day, "%04d-%02d-%02d", tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday);
        if (lastMorning != day) {
            lastMorning = day;
            savePrefs();
            previousLife = "greeting";
            life.remember("greeting");
            return "greeting";
        }
    }
    std::string pick = life.pick(rnd(0, 1), hour, social.contacts, pack.stretchEnabled(), pack.hasPoses, social.away);
    previousLife = pick;
    return pick;
}

void Companion::checkReminders(double now) {
    if (!reminderBanner.empty() && now >= reminderBannerUntil) reminderBanner.clear();
    if (reminderKind.empty() || !host) return;
    double overdue = host->unixNow() - reminderFireAt;
    if (overdue < 0) return;
    bool blocked = !interactive() || refuge.has_value() || (shielded && *shielded);
    auto policy = Polish::missedReminderPolicy(reminderKind, overdue, blocked, reminderDelivered);
    if (policy == Polish::MissedReminder::Hold) {
        reminderDue = true;
        reminderBanner = reminderKind == "rest" ? "休息提醒已到" : reminderKind == "water" ? "喝水提醒已到" : "電量提醒已到";
        return;
    }
    if (policy == Polish::MissedReminder::SkipStale) {
        reminderKind.clear();
        reminderFireAt = 0;
        reminderDue = false;
        reminderDelivered = false;
        savePrefs();
        return;
    }
    if (policy == Polish::MissedReminder::RefreshEnergyFirst) {
        if (hoyolabLinked) refreshHoYoLAB(true);
        auto freshness = energyFreshness();
        if (!energy || !Polish::mayAnnounceFull(*energy, host->unixNow(), freshness, energyAnnouncedFull)) {
            reminderDue = true;
            reminderBanner = "電量提醒待確認 · " + energyFreshnessLine();
            return;
        }
    }
    std::string kind = reminderKind;
    reminderDelivered = true;
    reminderDue = true;
    reminderKind.clear();
    reminderFireAt = 0;
    savePrefs();
    reminderBanner = kind == "rest" ? "該起來休息一下囉" : kind == "water" ? "記得補充水分" : "絕區零電量已回滿（240/240）";
    reminderBannerUntil = now + 60;
    if (emotesEnabled) {
        respond(kind == "rest" ? "coffee" : kind == "water" ? "drop" : "battery");
        emoteDuration = 3.2;
    }
    if (state == PetState::Idle && !seat && canClick())
        enterState(PetState::Action, kind == "zzzBattery" ? "greeting" : "look", now);
    host->showHint(reminderBanner, kind == "zzzBattery" ? "battery" : "info", 6, kind == "zzzBattery", 1);
    reminderDue = false;
}

bool Companion::remind(const std::string& kind, double minutes, bool confirmedReplace) {
    if (!reminderKind.empty() && !confirmedReplace) {
        pendingReminderKind = kind;
        pendingReminderMinutes = minutes;
        return false;
    }
    reminderKind = kind;
    reminderFireAt = host->unixNow() + std::max(1.0, minutes * 60);
    reminderDue = false;
    reminderDelivered = false;
    pendingReminderKind.clear();
    savePrefs();
    respond(kind == "rest" ? "coffee" : kind == "water" ? "drop" : "battery");
    return true;
}

void Companion::cancelReminder() {
    reminderKind.clear();
    reminderFireAt = 0;
    reminderBanner.clear();
    reminderDue = false;
    reminderDelivered = false;
    pendingReminderKind.clear();
    savePrefs();
}

std::string Companion::reminderStatus() const {
    if (reminderDue && !reminderBanner.empty()) return reminderBanner;
    if (reminderKind.empty() || !host) return "";
    int left = std::max(0, int(std::ceil((reminderFireAt - host->unixNow()) / 60.0)));
    return Polish::reminderTitle(reminderKind) + " · 約 " + std::to_string(std::max(1, left)) + " 分後";
}

Polish::ManualEnergyCheck Companion::previewManualEnergy(const std::string& text, bool cancelled) const {
    return Polish::validateManualEnergy(text, cancelled);
}

bool Companion::applyManualEnergy(const std::string& text) {
    auto check = Polish::validateManualEnergy(text, false);
    if (!check.ok) return false;
    return remind("zzzBattery", check.minutesToFull, true);
}

void Companion::togglePass() {
    if (temporaryUntil) temporaryUntil.reset();
    else lockClickThrough = !lockClickThrough;
    savePrefs();
    host->announcePass(passThrough());
}

void Companion::toggleHide() {
    if (snoozeUntil) cancelHide();
    else { snoozeUntil = 1e18; refreshActivity(); }
}

void Companion::hideFor(double minutes) {
    snoozeUntil = host->unixNow() + minutes * 60;
    refreshActivity();
}

void Companion::cancelHide() {
    snoozeUntil.reset();
    refreshActivity();
}

void Companion::setMode(CompanionMode m) {
    mode = m;
    savePrefs();
}

void Companion::setWidth(int pt) {
    widthPt = std::min(216, std::max(108, pt));
    position.w = panelW();
    position.h = panelH();
    if (!seat && !freeRoamDesktop) position.y = floorOrigin(screen.visible);
    host->place(position);
    savePrefs();
}

void Companion::toggleFreeRoam() {
    freeRoamDesktop = !freeRoamDesktop;
    savePrefs();
    if (!freeRoamDesktop && !seat && !refuge && position.y > floorOrigin(screen.visible) + 3)
        dropToFloor(host->uptime(), DropCause::Interrupted);
}

void Companion::toggleApproachCursor() {
    approachCursor = !approachCursor;
    exploreEnabled = approachCursor || seekSill;
    if (!approachCursor) {
        curiosity.reset();
        if (walking() && !visit) enterState(PetState::StopWalk, "stop", host ? host->uptime() : 0);
    }
    savePrefs();
}

void Companion::toggleSeekSill() {
    seekSill = !seekSill;
    exploreEnabled = approachCursor || seekSill;
    if (!seekSill) visit.reset();
    savePrefs();
}

void Companion::togglePinned() {
    pinned = !pinned;
    savePrefs();
    if (host) host->syncChrome();
}

void Companion::stayHereOnSill() {
    if (!seat) return;
    stayOnSill = true;
    mode = CompanionMode::Stay;
    savePrefs();
}

void Companion::resetToDefaults() {
    mode = CompanionMode::Free;
    pinned = true;
    lockClickThrough = false;
    followAllSpaces = true;
    approachCursor = true;
    seekSill = true;
    exploreEnabled = true;
    lifeEnabled = true;
    strokesEnabled = true;
    responsive = true;
    hoverChrome = true;
    reduceMotion = false;
    widthPt = 144;
    lastFraction = 0.82;
    stayOnSill = false;
    passHotkey = {};
    hideHotkey = {};
    reminderKind.clear();
    reminderFireAt = 0;
    savePrefs();
}

void Companion::returnToFloor() {
    if (seat || refuge) return;
    position.y = floorOrigin(screen.visible);
    host->place(position);
}

void Companion::applyProtection(bool hide, double now, bool immediate) {
    if (hide || immediate) clearSince.reset();
    else if ((shielded && *shielded) || refuge) {
        if (!clearSince) clearSince = now;
        if (now - *clearSince < 2.0) return;
    }
    if (shielded && *shielded == hide && !refuge) return;
    bool wasResting = refuge.has_value();
    refuge.reset();
    shielded = hide;
    if (hide) {
        host->setVisible(false);
        host->hideChrome();
        pack.trimCache();
        held.reset();
        dragged = false;
        queuedAction.reset();
        singleTapUntil = 0;
        anticipation.reset();
    } else {
        if (wasResting || (!freeRoamDesktop && !seat && position.y > floorOrigin(screen.visible) + 0.5 && state != PetState::Falling))
            dropToFloor(now);
        host->setVisible(true);
        host->place(position);
    }
}

void Companion::restOnDisplay(const ScreenInfo& display, double now) {
    refuge = display.visible;
    screen = display;
    shielded = false;
    position = {display.visible.maxX() - panelW() - 14, floorOrigin(display.visible), panelW(), panelH()};
    host->place(position);
    enterState(PetState::Idle, "idle", now);
    host->setVisible(true);
}

void Companion::refreshActivity(bool immediate) {
    if (!host) return;
    double now = host->uptime();
    onBatteryPower = host->onBattery();
    checkReminders(now);
    if (snoozeUntil && host->unixNow() < *snoozeUntil) { applyProtection(true, now); return; }
    if (snoozeUntil) snoozeUntil.reset();
    auto screens = host->screens();
    if (screens.empty()) { applyProtection(true, now); return; }
    screen = screens.front();
    for (auto& s : screens) if (s.visible.contains(position.midX(), position.minY() + 4) || s.frame.contains(position.midX(), position.midY())) screen = s;
    auto wins = host->windows();
    auto front = host->frontPid();
    bool frontIsSystem = host->frontIsSystem();
    std::vector<ActivityWindow> classified;
    for (auto& w : wins) {
        w.game = host->classifyGame(w);
        if (playSession.includeWindow(w, front, frontIsSystem, [&] {
                std::vector<Rect> d; for (auto& s : screens) d.push_back(s.frame); return d;
            }()))
            classified.push_back(w);
    }
    bool activeGame = front && [&] {
        for (auto& w : classified) if (w.pid == *front && w.game) return true;
        return false;
    }();
    std::vector<Rect> displays;
    std::vector<bool> fits;
    for (auto& s : screens) {
        displays.push_back(s.frame);
        fits.push_back(s.visible.w >= panelW() + 24 && s.visible.h >= panelH() + 24);
    }
    auto route = playSession.destination(front, activeGame, classified, displays, fits, 0, now, avoidFullscreen);
    if (route.kind == GameShield::Destination::Normal) applyProtection(false, now, immediate);
    else if (route.kind == GameShield::Destination::Hidden) applyProtection(true, now);
    else restOnDisplay(screens[std::min(route.index, int(screens.size()) - 1)], now);
}

double Companion::visibleAlpha(Pt local) const {
    if (!shown || position.w <= 0 || position.h <= 0) return 0;
    double x = local.x / position.w, y = local.y / position.h;
    if (x < 0 || y < 0 || x >= 1 || y >= 1) return 0;
    SpriteXform xf = spriteXform();
    if (!xf.identity()) {
        double ox = x, oy = y;
        inverseSprite(x, y, xf, ox, oy);
        x = ox;
        y = oy;
        if (x < 0 || y < 0 || x >= 1 || y >= 1) return 0;
    }
    double current = shown->alpha(shownIndex, x, y, shownFlip) * (prevShown && crossfade < 0.99 ? crossfade : 1);
    if (prevShown && crossfade < 0.99) current += prevShown->alpha(prevIndex, x, y, prevFlip) * (1 - crossfade);
    return current;
}

SpriteXform Companion::spriteXform() const {
    SpriteXform xf;
    xf.scaleX = squash.scaleX;
    xf.scaleY = squash.scaleY;
    xf.tiltDeg = dragTilt;
    xf.pivotX = 0.5;
    xf.pivotY = seat ? pack.manifest.seatYFrac : pack.manifest.footYFrac;
    return xf;
}

bool Companion::titlebarBlocksHit(Pt cursor) const {
    if (!seat) return false;
    auto insets = Safety::titlebarInsets(platform);
    return Safety::titlebarStripHit(cursor.x, cursor.y, trackedWindow, insets, true);
}

bool Companion::hitTest(Pt cursor) const {
    if (!interactive() || passThrough()) return false;
    if (titlebarBlocksHit(cursor)) return false;
    if (!position.contains(cursor.x, cursor.y)) return false;
    return visibleAlpha({cursor.x - position.x, cursor.y - position.y}) * 255 > pack.manifest.alphaThreshold;
}

void Companion::render(Canvas& canvas) {
#ifdef _WIN32
    canvas.resize(int(std::lround(panelW())), int(std::lround(panelH())));
#else
    canvas.resize(int(std::lround(panelW() * screen.scale)), int(std::lround(panelH() * screen.scale)));
#endif
    canvas.clear();
    double clearance = std::max(0.0, position.y - floorOrigin(screen.visible));
    ShadowPose shadow = contactShadowPose(clearance, panelH(), std::abs(walkSpeed), squash.scaleY, seat.has_value());
    if (dragged) shadow.alpha *= std::max(0.0, 1 - clearance / 36.0) / std::max(0.05, 1 - clampd(clearance / std::max(40.0, panelH() * 0.65), 0, 1));
    double yFrac = seat ? pack.manifest.seatYFrac : pack.manifest.footYFrac;
    if (sillGuide || insideShelf) drawSillGuide(canvas, yFrac, sillGuide.has_value());
    drawContactShadow(canvas, yFrac, shadow.alpha, shadow.width, shadow.height);
    SpriteXform xf = spriteXform();
    if (prevShown && crossfade < 0.99 && prevIndex < int(prevShown->images.size()))
        canvas.blitSprite(prevShown->images[prevIndex], prevFlip, 1 - crossfade, false, xf);
    if (shown && shownIndex < int(shown->images.size()))
        canvas.blitSprite(shown->images[shownIndex], shownFlip, prevShown && crossfade < 0.99 ? crossfade : 1,
                          prevShown && crossfade < 0.99, xf);
    if (!emoteGlyph.empty())
        drawEmoteBadge(canvas, emoteGlyph, emoteAge, emoteDuration, emoteX, emoteY, emoteDrift, batteryFrac);
}

std::string Companion::activityName() const {
    if (!interactive()) return statusTitle();
    if (dragged) return "拖曳中";
    switch (state) {
    case PetState::Rising: return "正在起身";
    case PetState::Hopping: return "跳上窗沿";
    case PetState::Falling: return "下落中";
    case PetState::Landing: return "落地緩衝";
    case PetState::SitDown: return "正在坐下";
    case PetState::Perched:
        if (activeClipID == "swing") return "晃腿看風景";
        if (activeClipID == "seatpat") return "坐著回應";
        return insideShelf ? "靠窗內側坐著" : "坐在窗沿";
    case PetState::StartWalk:
    case PetState::Walk: return visit ? "去窗邊坐坐" : "散步中";
    case PetState::StopWalk: return "正在收步";
    case PetState::Action: return "互動";
    case PetState::Idle:
        if (shown && (shown->spec.id == "gaze" || shown->spec.id == "breath")) return "看著游標";
        if (social.stage == 2) return "午休中";
        return statusTitle();
    }
    return statusTitle();
}

std::string Companion::statusTitle() const {
    if (snoozeUntil) return "已收起";
    if (refuge) return "副螢幕休息";
    if (shielded && *shielded) return "遊戲避讓中";
    if (seat) return "坐在窗沿";
    if (mode == CompanionMode::Stay) return "原地陪伴";
    if (mode == CompanionMode::Quiet) return "安靜陪伴";
    return "自由活動";
}

int Companion::trayIndicator() const {
    if (interactive() && passThrough()) return 1;
    if (!reminderKind.empty()) return 2;
    if (hoyolabLinked && energy) {
        auto live = energy->live(host ? host->unixNow() : 0);
        if (live.current >= live.max) return 3;
    }
    return 0;
}

void Companion::linkHoYoLAB(const std::string& role, const std::string& server, const std::string& id, const std::string& token) {
    std::string uid, secret;
    if (role.empty() || !hoyolabCredentials(id, token, uid, secret)) return;
    if (!host->secretWrite("ltuid_v2", uid) || !host->secretWrite("ltoken_v2", secret)) return;
    hoyolabEpoch += 1;
    fetching = false;
    hoyolabRole = role;
    hoyolabServer = zzzSavedServer(server);
    hoyolabLinked = true;
    energy.reset();
    wasFull.reset();
    savePrefs();
    refreshHoYoLAB(true);
}

std::string Companion::maskedRole() const { return Safety::maskUID(hoyolabRole); }

bool Companion::unlinkHoYoLAB() {
    hoyolabEpoch += 1;
    fetching = false;
    nextPoll = 0;
    hoyolabLinked = false;
    hoyolabRole.clear();
    energy.reset();
    wasFull.reset();
    hoyolabError.clear();
    std::string errA, errB;
    bool okA = host && host->secretDelete("ltuid_v2", errA);
    bool okB = host && host->secretDelete("ltoken_v2", errB);
    std::string leftover;
    bool stillA = host && host->secretRead("ltuid_v2", leftover);
    leftover.clear();
    bool stillB = host && host->secretRead("ltoken_v2", leftover);
    prefs.remove("pet.hoyolab.snapshot.v2");
    savePrefs();
    if (!okA || !okB || stillA || stillB) {
        hoyolabError = !errA.empty() ? errA : (!errB.empty() ? errB : "無法刪除登入憑證，請稍後再試。");
        return false;
    }
    return true;
}

void Companion::refreshHoYoLAB(bool force) {
    if (!hoyolabLinked || fetching) return;
    double now = host->unixNow();
    if (!force && now < nextPoll) return;
    nextPoll = now + 600;
    std::string uid, token;
    if (!host->secretRead("ltuid_v2", uid) || !host->secretRead("ltoken_v2", token)) {
        hoyolabError = "找不到有效的登入憑證，請重新連動 HoYoLAB。";
        return;
    }
    fetching = true;
    int ticket = hoyolabEpoch;
    host->httpGetNote(hoyolabRole, hoyolabServer, uid, token, [this, ticket](bool ok, ZZZNote note, std::string err) {
        if (Safety::staleHoYoLABResponse(ticket, hoyolabEpoch, hoyolabLinked)) return;
        fetching = false;
        if (!ok) {
            hoyolabError = err;
            energyOffline = err.find("登入") == std::string::npos;
            energyAuthExpired = err.find("登入") != std::string::npos || err.find("憑證") != std::string::npos;
            return;
        }
        hoyolabError.clear();
        energyOffline = false;
        energyAuthExpired = false;
        lastEnergyOkAt = host->unixNow();
        EnergySnapshot snap;
        snap.role = hoyolabRole;
        snap.server = hoyolabServer;
        snap.current = note.current;
        snap.max = note.max;
        snap.restore = note.restore;
        snap.fetchedAt = host->unixNow();
        energy = snap;
        savePrefs();
    });
}

Polish::EnergyFreshness Companion::energyFreshness() const {
    double now = host ? host->unixNow() : 0;
    return Polish::classifyFreshness(hoyolabLinked, fetching, energy.has_value(), energyAuthExpired,
                                     energyOffline, energy ? energy->fetchedAt : 0, now);
}

std::string Companion::energyFreshnessLine() const {
    return Polish::freshnessText(energyFreshness(), energy ? energy->fetchedAt : 0);
}

std::string Companion::hoyolabStatus(bool compact) const {
    if (!hoyolabLinked) return "尚未連動 HoYoLAB";
    if (!energy) return hoyolabError.empty() ? "正在讀取 HoYoLAB…" : hoyolabError;
    auto live = energy->live(host ? host->unixNow() : energy->fetchedAt);
    batteryFrac = double(live.current) / std::max(1, live.max);
    std::ostringstream o;
    o << "電量 " << live.current << "/" << live.max;
    auto freshness = energyFreshness();
    bool confirmedFull = live.current >= live.max &&
        (Polish::snapshotConfirmedFull(*energy) || freshness == Polish::EnergyFreshness::Synced);
    if (confirmedFull && freshness != Polish::EnergyFreshness::Offline && freshness != Polish::EnergyFreshness::Stale)
        o << " · 已回滿";
    else if (live.current >= live.max) o << " · 推算已滿，待同步確認";
    else if (!live.secondsToFull) o << " · 回滿時間未知";
    else {
        int m = (*live.secondsToFull + 59) / 60;
        o << " · 約 " << m << " 分後滿";
    }
    o << " · " << energyFreshnessLine();
    if (!compact) o << " · " << zzzServerTitle(hoyolabServer);
    return o.str();
}

void Companion::tick() {
    if (!host) return;
    if (shielded && *shielded) {
        host->hideChrome();
        return;
    }
    double now = host->uptime();
    double elapsed = std::max(0.0, now - previousTime);
    double playback = Polish::clampFrameDt(elapsed);
    double dt = playback;
    previousTime = now;
    if (menuOpen) return;
    maybeShowIntro(now);
    motionClock = now;
    life.tick(dt);
    squash.advance(dt);
    if (!held) sway.advance(0, dt, false, motionReduced() ? 0 : 1);
    if (motionReduced()) {
        walkSpeed = 0;
        if (walking() && mode == CompanionMode::Free) enterState(PetState::StopWalk, "stop", now);
    }
    dragTilt = sway.angle;
    if (deferredWalk && turnWait > 0) {
        turnWait -= dt;
        if (turnWait <= 0) {
            double goal = *deferredWalk;
            deferredWalk.reset();
            facingLeft = pendingWalkLeft;
            turnGate.snap(facingLeft);
            planWalk(goal, screen.visible, now);
        }
    }
    if (held) {
        if (dragged) updateHeldPose(now);
        else if (canClick() && pack.hasPoses && !seat) {
            LoadedClip& look = pack.clip("look");
            if (look.spec.id == "look") setSample(look, std::min(look.spec.frames - 1, 2), false);
        }
        host->setPassThrough(false);
        host->requestRedraw();
        return;
    }
    std::string asset = playbackID(activeClipID);
    LoadedClip& clip = pack.clip(asset);
    if (drop || hop) clipTime += std::min(playback, 0.05);
    else if (state == PetState::StartWalk || state == PetState::StopWalk) clipTime += dt;
    else if (state == PetState::Walk) clipTime += dt * stridePlaybackRate(walkSpeed, strideSpeed());
    else clipTime += playback;
    double dur = double(clip.spec.frames) / std::max(1.0, clip.spec.fps);
    bool finished = false;
    if (hop && state == PetState::Hopping) frameIndex = hop->index(clipTime, clip.spec.frames);
    else if (drop && (state == PetState::Falling || state == PetState::Landing) && activeClipID == "rise")
        frameIndex = drop->index(clipTime, clip.spec.frames);
    else if (activeClipID == "stretch" && pack.stretchLimit() >= 0) {
        double end = pack.stretchLimit();
        double t = clipTime * clip.spec.fps;
        double hold = 0.32 * clip.spec.fps;
        double last = 2 * end + hold;
        finished = t >= last;
        frameIndex = int(std::lround(std::max(0.0, std::min(end, std::min(t, last - t)))));
    } else if (clip.spec.loop) {
        frameIndex = (phaseOffset + int(std::fmod(clipTime, dur) * clip.spec.fps)) % std::max(1, clip.spec.frames);
    } else {
        finished = clipTime >= dur;
        frameIndex = std::min(clip.spec.frames - 1, int(clipTime * clip.spec.fps));
    }
    if (prevShown) {
        crossfadeElapsed += playback;
        if (crossfadeElapsed >= crossfadeDuration) { prevShown = nullptr; crossfade = 1; }
        else {
            double u = crossfadeElapsed / crossfadeDuration;
            crossfade = u * u * (3 - 2 * u);
        }
    }
    bool flip = !pack.hasPoses && !facingLeft && (activeClipID == "start" || activeClipID == "walk" || activeClipID == "stop");
    setSample(clip, frameIndex, flip);
    if (releaseBridge) {
        double progress = *releaseBridge == "settle" ? clipTime * 15 / 9 : clipTime / std::max(0.01, drop ? drop->contactTime() : 0.01);
        if (progress < 1) {
            LoadedClip& b = pack.clip(*releaseBridge);
            if (b.spec.id == *releaseBridge) setSample(b, std::min(b.spec.frames - 1, int(progress * b.spec.frames)), false);
        } else releaseBridge.reset();
    }
    Pt cursor = host->cursor();
    if (lastUserCursor) lastCursorSpeed = hypot2(cursor.x - lastUserCursor->x, cursor.y - lastUserCursor->y) / std::max(0.008, dt);
    if (state == PetState::Idle && canClick() && pack.hasPoses && !prevShown && !lowPower() && !motionReduced()) {
        double dx = cursor.x - position.midX();
        double dy = cursor.y - (position.y + panelH() * 0.87);
        double range = panelW() * (social.contacts >= 3 ? 2.2 : 1.65);
        bool nearby = hypot2(dx, dy) <= range;
        bool moved = social.lastCursor && hypot2(cursor.x - social.lastCursor->x, cursor.y - social.lastCursor->y) > 2;
        int side = gazeGate.observe(dx / std::max(1.0, panelW()));
        bool follow = glance.allowFollow(nearby, moved, dt) && side != 0;
        if (nearby || std::abs(social.gazeX) + std::abs(social.gazeY) > 0.08) {
            social.watching += dt;
            int index = social.lookIndex(follow ? dx / (panelW() * 0.85) : 0, follow ? dy / panelW() : 0, dt, clipTime);
            double breath = 1 - std::cos(clipTime * 2 * 3.141592653589793 / 3.35);
            bool inhale = index < 45 && breath >= 0.5;
            std::string name = inhale ? "breath" : "gaze";
            int pose = inhale && breath > 1.5 ? index + 45 : index;
            LoadedClip& gaze = pack.clip(name);
            if (gaze.spec.id == name) setSample(gaze, pose, false);
        } else social.watching = 0;
        // Leaving gaze keeps clipTime so idle breathing does not restart.
    }
    if (anticipation && state == PetState::Idle && canClick()) {
        LoadedClip& c = pack.clip("look");
        if (c.spec.id == "look") setSample(c, std::min(c.spec.frames - 1, 3), false);
    }
    if (!emoteGlyph.empty()) {
        emoteAge += playback;
        if (emoteAge >= emoteDuration) emoteGlyph.clear();
    }
    if (singleTapUntil > 0 && now >= singleTapUntil) {
        singleTapUntil = 0;
        anticipation.reset();
        if (interactive() && !seat && !held && !passThrough() && !menuOpen && !dragged)
            trigger(canClick() && pack.hasPoses ? touchReply(grabbedZone) : "greeting");
    }
    if (hoyolabLinked) {
        refreshHoYoLAB(false);
        if (energy) {
            auto live = energy->live(host->unixNow());
            batteryFrac = double(live.current) / std::max(1, live.max);
            bool full = live.current >= live.max;
            if (!full) energyAnnouncedFull = false;
            else if (Polish::mayAnnounceFull(*energy, host->unixNow(), energyFreshness(), energyAnnouncedFull) && interactive() && !refuge) {
                energyAnnouncedFull = true;
                host->showHint("絕區零電量已回滿（240/240） · " + energyFreshnessLine(), "battery", 6, true, 1);
            }
        }
    }
    checkReminders(now);
    host->setPassThrough(!interactive() || passThrough() || (held == std::nullopt && !menuOpen && !hitTest(cursor)));
    host->syncChrome();
    // Idle frames are 15 fps. Redrawing every 33 ms tick wastes CPU when the pose did not change.
    int fadeKey = int(crossfade * 40);
    int tiltKey = int(dragTilt * 10);
    int squashKey = int(squash.scaleY * 100);
    bool poseChanged = shownIndex != lastDrawnIndex || fadeKey != lastDrawnFade || tiltKey != lastDrawnTilt ||
                       squashKey != lastDrawnSquash || shownFlip != lastDrawnFlip || !emoteGlyph.empty();
    if (poseChanged) {
        lastDrawnIndex = shownIndex;
        lastDrawnFade = fadeKey;
        lastDrawnTilt = tiltKey;
        lastDrawnSquash = squashKey;
        lastDrawnFlip = shownFlip;
        host->requestRedraw();
    }

    if (refuge) return;
    Rect area = screen.visible;
    bool exploring = canAutonomous() && mode == CompanionMode::Free;
    bool dragExternal = host->buttons() != 0;
    if (auto x = curiosity.observe(cursor, position, area, dt,
                                   exploring && Polish::approachAllowed(approachCursor, dragExternal, dragExternal, lastCursorSpeed) &&
                                       state == PetState::Idle && !seat &&
                                       singleTapUntil <= 0 && social.stage < 2 && !strokes.awaitingReturn(now))) {
        double stop = Polish::approachStopX(cursor.x, position.midX(), panelW(), area.minX(), area.maxX());
        if (planWalk(stop, area, now)) { social.rest(); nextVisitAt = std::max(nextVisitAt, now + 12); return; }
    }
    if (handleWelcome(cursor, now, dt)) return;
    if (handlePetting(cursor, now)) return;
    if (strokesEnabled && canClick() && state == PetState::Idle && !seat && singleTapUntil <= 0 && position.contains(cursor.x, cursor.y) &&
        Polish::pettingAllowed(true, host->buttons() != 0, host->buttons() != 0, lastCursorSpeed, pettingDwell)) {
        double ly = (cursor.y - position.y) / panelH();
        if (ly >= 0.79 && ly <= 0.99 && visibleAlpha({cursor.x - position.x, cursor.y - position.y}) * 255 > pack.manifest.alphaThreshold) {
            if (auto response = strokes.sample((cursor.x - position.x) / panelW(), now)) {
                if (canClick()) { social.contact(now); savePrefs(); }
                std::string reply = *response;
                if (canClick() && pack.hasPoses && social.contacts >= 3 && (*response == "look" || (social.contacts == 8 && *response == "drowsy")))
                    reply = "nuzzle";
                previousLife = reply;
                trigger(reply);
                respond(reply == "drowsy" ? "zZ" : reply == "tuck" ? "✦" : "♥");
                return;
            }
        } else strokes.interrupt();
    }

    switch (state) {
    case PetState::Hopping: advanceHop(area, now); break;
    case PetState::Falling:
    case PetState::Landing: advanceDrop(area, now); break;
    case PetState::SitDown:
        if (!trackSeat(now)) return;
        if (finished) enterState(PetState::Perched, "perch", now);
        break;
    case PetState::Perched:
        if (!trackSeat(now)) return;
        if (invalidSeatSince >= 0) return;
        if (activeClipID == "swing" || activeClipID == "seatpat") {
            if (finished || clipTime >= dur || !canClick()) {
                bool complete = canClick() && (finished || clipTime >= dur);
                if (complete) nextSwing = rnd(5.5, 11);
                int phase = 0;
                LoadedClip& perch = pack.clip("perch");
                if (complete && activeClipID == "seatpat" && pack.hasPoses && perch.spec.frames > 24) phase = 24;
                enterState(PetState::Perched, "perch", now, phase);
            }
            return;
        }
        if (mode == CompanionMode::Free && !stayOnSill && canAutonomous() && now >= standAt) enterState(PetState::Rising, "rise", now);
        else if (canAutonomous() && pack.hasPoses && clipTime >= nextSwing)
            enterState(PetState::Perched, "swing", now);
        break;
    case PetState::Rising:
        if (!trackSeat(now)) return;
        if (invalidSeatSince < 0 && (finished || frameIndex >= (clip.spec.frames - 1) * 31 / 35))
            dropToFloor(now, DropCause::Departure);
        break;
    case PetState::Action:
        if (finished || (clip.spec.loop && clipTime >= dur)) {
            if (queuedAction) {
                auto req = *queuedAction;
                queuedAction.reset();
                enterState(PetState::Action, req, now);
            } else {
                previousLife = activeClipID;
                enterState(PetState::Idle, "idle", now);
                stateTimeLeft = rnd(2, 4.5);
                nextLifeAt = std::max(nextLifeAt, now + 8);
            }
        }
        break;
    case PetState::StartWalk:
        advanceGait("start", area);
        if (finished) {
            if (deferredWalk) {
                enterState(PetState::StopWalk, "stop", now);
            } else if (walkCycles == 0) enterState(PetState::StopWalk, "stop", now);
            else enterState(PetState::Walk, "walk", now);
        }
        break;
    case PetState::StopWalk:
        advanceGait("stop", area);
        if (finished) {
            if (queuedAction) {
                auto req = *queuedAction;
                queuedAction.reset();
                facingLeft = false;
                visit.reset();
                enterState(PetState::Action, req, now);
            } else if (visit) launch(area, now);
            else if (midWalkPaused) {
                midWalkPaused = false;
                rest(now);
                if (canAutonomous()) {
                    enterState(PetState::Action, rnd(0, 1) < 0.55 ? "look" : "tuck", now);
                    respond("?");
                }
            }
            else {
                if (walkGoal) position.x = clampd(*walkGoal, area.minX(), area.maxX() - panelW());
                host->place(position);
                rest(now);
            }
        }
        break;
    case PetState::Walk: {
        if (mode != CompanionMode::Free || !walkGoal) {
            visit.reset();
            enterState(PetState::StopWalk, "stop", now);
            return;
        }
        double sign = facingLeft ? -1 : 1;
        double travelTime = std::max(0.20, walkCycles * 0.6);
        double remainingTime = std::max(0.0, travelTime - walkElapsed);
        double ease = walkEaseFactor(walkElapsed, remainingTime);
        double edgeRemain = facingLeft ? position.x - area.minX() : area.maxX() - panelW() - position.x;
        if (walkGoal) edgeRemain = std::min(edgeRemain, std::abs(*walkGoal - position.x));
        double factor = std::max(0.16, ease * edgeApproachFactor(edgeRemain, panelW()));
        walkSpeed = strideSpeed() * factor;
        walkElapsed = std::min(travelTime, walkElapsed + dt * factor);
        position.x = clampd(walkOrigin + sign * walkSpan * (walkElapsed / std::max(0.001, travelTime)), area.minX(), area.maxX() - panelW());
        host->place(position);
        walkCyclesDone = int(walkElapsed / 0.6);
        int cyclesLeft = std::max(0, walkCycles - walkCyclesDone);
        if (!midWalkPaused && !visit && walkCyclesDone >= 1 && cyclesLeft >= 1 &&
            rnd(0, 1) < midWalkPauseChance(life.mood, walkCyclesDone, cyclesLeft) * dt * 1.8) {
            midWalkPaused = true;
            enterState(PetState::StopWalk, "stop", now);
            break;
        }
        if (walkElapsed >= travelTime) enterState(PetState::StopWalk, "stop", now);
        break;
    }
    case PetState::Idle:
        if (deferredWalk || turnWait > 0) return;
        if (!canAutonomous() || singleTapUntil > 0 || strokes.awaitingReturn(now)) return;
        if (canAutonomous()) {
            social.away += dt;
            bool moving = social.lastCursor && hypot2(cursor.x - social.lastCursor->x, cursor.y - social.lastCursor->y) > 2;
            social.lastCursor = cursor;
            bool nearby = position.insetBy(-24, -24).contains(cursor.x, cursor.y);
            if (moving && nearby) {
                bool returning = social.stage >= 2;
                social.rest();
                if (returning && !queuedAction && singleTapUntil <= 0) {
                    std::string reply = social.contacts >= 8 && pack.hasPoses ? "nuzzle" : social.contacts >= 3 ? "greeting" : "look";
                    enterState(PetState::Action, reply, now);
                    respond(social.contacts >= 3 ? "♥" : "♪");
                    return;
                }
            }
            if (social.away >= 120 && social.stage < 2) {
                social.stage = 2;
                enterState(PetState::Action, "drowsy", now);
                respond("zZ");
                return;
            }
            if (social.away >= 45 && social.stage == 0) {
                social.stage = 1;
                enterState(PetState::Action, "look", now);
                respond("?");
                return;
            }
            if (social.stage >= 2) {
                if (social.away < 150) return;
                social.rest();
                stateTimeLeft = 3;
                nextLifeAt = now + 18;
            }
        } else { social.rest(); social.lastCursor.reset(); }
        stateTimeLeft -= dt;
        if (exploring && seekSill && !visit && now >= nextVisitAt) {
            nextVisitAt = now + rnd(18, 36);
            if (auto sillHit = nearbySill(area)) { startVisit(*sillHit, area, now); return; }
        }
        if (canAutonomous() && now >= nextLifeAt) {
            nextLifeAt = now + rnd(18, 38);
            facingLeft = false;
            enterState(PetState::Action, nextLifeAction(), now);
            return;
        }
        if (mode == CompanionMode::Free && canAutonomous() && stateTimeLeft <= 0) chooseTarget(area);
        break;
    }
}

bool Companion::handlePetting(Pt cursor, double now) {
    if (position.contains(cursor.x, cursor.y)) pettingDwell += 0.03;
    else pettingDwell = 0;
    if (!strokesEnabled || !canClick() || lowPower() || motionReduced() || state != PetState::Idle || seat || held ||
        singleTapUntil > 0 || host->buttons() != 0 || !position.contains(cursor.x, cursor.y) ||
        !Polish::pettingAllowed(true, false, false, lastCursorSpeed, pettingDwell)) {
        petting.interrupt();
        return false;
    }
    double nx = (cursor.x - position.x) / panelW();
    double ny = (cursor.y - position.y) / panelH();
    bool over = visibleAlpha({cursor.x - position.x, cursor.y - position.y}) * 255 > pack.manifest.alphaThreshold;
    auto reply = petting.sample(nx, ny, now, over, false);
    if (!reply) return false;
    social.contact(now);
    savePrefs();
    inactivity.note(now);
    life.noteInteraction();
    previousLife = *reply;
    life.remember(*reply);
    trigger(*reply);
    respond(*reply == "nuzzle" ? "♥" : "♪");
    return true;
}

bool Companion::handleWelcome(Pt cursor, double now, double dt) {
    bool moved = lastUserCursor && hypot2(cursor.x - lastUserCursor->x, cursor.y - lastUserCursor->y) > 2.5;
    lastUserCursor = cursor;
    bool welcome = inactivity.observe(now, moved || host->buttons() != 0);
    if (!welcome || !canAutonomous()) return false;
    if (state != PetState::Idle || seat || refuge) return false;
    std::string reply = social.contacts >= 3 && pack.hasPoses ? "greeting" : "look";
    previousLife = reply;
    life.remember(reply);
    life.noteInteraction();
    enterState(PetState::Action, reply, now);
    respond(social.contacts >= 3 ? "♥" : "♪");
    (void)dt;
    return true;
}

std::string Companion::selfTest() {
    std::ostringstream o;
    o << (pack.stretchLimit() < 0 ? "stretch: 完整播放" : pack.stretchNote()) << "\n";
    if (pack.specCount() < 12) return "ERROR: Expected >= 12 clip specs\n";
    if (pack.cachedClipCount() != 1) return "ERROR: Expected lazy init with only idle cached\n";
    LoadedClip& idle = pack.clip("idle");
    if (idle.images.empty()) return "ERROR: idle frames empty\n";
    if (idle.opaque(0, 0.01, 0.99, false, pack.manifest.alphaThreshold)) return "ERROR: Top-left corner should be transparent\n";
    if (!idle.opaque(0, 0.50, 0.50, false, pack.manifest.alphaThreshold)) return "ERROR: Center should be opaque\n";
    Rect d0{0, 0, 1920, 1080}, d1{1920, 0, 1920, 1080};
    ActivityWindow game;
    game.pid = 99; game.bounds = d0; game.opaque = true; game.game = true; game.id = 1; game.onScreen = true;
    auto hidden = GameShield::destination(99, true, {game}, {d0}, {true}, 0);
    auto rest = GameShield::destination(99, true, {game}, {d0, d1}, {true, true}, 0);
    auto normal = GameShield::destination(10, false, {}, {d0}, {true}, 0);
    if (hidden.kind != GameShield::Destination::Hidden) return "ERROR: single display game should hide\n";
    if (rest.kind != GameShield::Destination::Rest || rest.index != 1) return "ERROR: dual display should rest\n";
    if (normal.kind != GameShield::Destination::Normal) return "ERROR: idle desktop should be normal\n";
    for (int w : {108, 144, 180, 216}) {
        double h = panelHeight(w);
        Rect box{100, 200, 800, 500};
        double originY = box.maxY() - h * pack.manifest.seatYFrac;
        double seatY = originY + h * pack.manifest.seatYFrac;
        if (std::abs(seatY - box.maxY()) > 1e-4) return "ERROR: seatYFrac alignment error\n";
    }
    EnergySnapshot snap{"1", "prod_gf_jp", 80, 240, 160 * 360, 0};
    auto live = snap.live(0);
    if (live.current != 80) return "ERROR: energy interpolation\n";
    const char* clips[] = {"idle", "start", "walk", "stop", "greeting", "stretch", "tuck", "look", "sit", "perch", "rise"};
    for (auto* id : clips) {
        pack.clip(id);
        if (pack.cachedClipCount() > pack.maxCachedClips) return "ERROR: LRU cache exceeded cap\n";
    }
    if (walkEaseFactor(0.04, 2) >= 0.25) return "ERROR: walk ease-in\n";
    if (stridePlaybackRate(25.3, 50.6) < 0.48 || stridePlaybackRate(25.3, 50.6) > 0.52) return "ERROR: stride rate\n";
    TurnGate gate;
    if (gate.request(true, 0.05) || !gate.request(true, 0.20) || !gate.facingLeft) return "ERROR: turn gate\n";
    GazeHysteresis gaze;
    if (gaze.observe(0.02) != 0 || gaze.observe(-0.2) != -1 || gaze.observe(-0.02) != -1) return "ERROR: gaze hysteresis\n";
    LandingSquash sq;
    sq.impact(640, 1);
    if (sq.scaleY >= 0.97) return "ERROR: landing squash\n";
    DragSway sw;
    for (int i = 0; i < 20; i++) sw.advance(900, 1.0 / 60.0, true, 1);
    if (std::abs(sw.angle) <= 2 || std::abs(sw.angle) > 11.01) return "ERROR: drag sway\n";
    o << "PASS Dereqina3D standalone self-test (specs=" << pack.specCount()
      << ", cached=" << pack.cachedClipCount() << "/" << pack.maxCachedClips
      << ", seatYFrac=" << pack.manifest.seatYFrac << ", footYFrac=" << pack.manifest.footYFrac
      << ", version=" << DEREQINA_VERSION << ")\n";
    return o.str();
}

std::string Companion::advertisedPassShortcut() const { return Safety::advertisedLabel(passHotkey); }
std::string Companion::advertisedHideShortcut() const { return Safety::advertisedLabel(hideHotkey); }

std::string Companion::hideReason() const {
    if (snoozeUntil) return "手動收起中";
    if (shielded && *shielded) return "遊戲或全螢幕避讓中，結束後會自動恢復";
    if (refuge) return "目前在其他螢幕休息，原螢幕仍在避讓";
    return "";
}

std::string Companion::passReason() const {
    if (lockClickThrough) return "手動持續穿透";
    if (temporaryUntil && host && host->unixNow() < *temporaryUntil) return "暫時穿透尚未結束";
    return "";
}

std::string Companion::recoverySummary() const {
    Safety::RecoveryState state;
    state.hidden = !interactive();
    state.clickThrough = interactive() && passThrough();
    state.hoverOff = !hoverChrome;
    state.autoAvoidance = (shielded && *shielded) && !snoozeUntil;
    state.hideReason = hideReason();
    state.passReason = passReason();
    return Safety::recoverySummary(state);
}

bool Companion::recoverShowCharacter() {
    if (!host) return false;
    if (snoozeUntil) snoozeUntil.reset();
    refreshActivity(true);
    if (shielded && *shielded) return false;
    host->setVisible(true);
    host->place(position);
    return interactive();
}

bool Companion::recoverInteraction() {
    if (passThrough()) {
        Safety::RecoveryState state;
        state.clickThrough = true;
        state.passReason = passReason();
        if (!Safety::canRestoreInteraction(state)) return false;
    }
    if (temporaryUntil) temporaryUntil.reset();
    if (lockClickThrough) {
        lockClickThrough = false;
        savePrefs();
    }
    if (host) host->announcePass(passThrough());
    return !passThrough();
}

void Companion::applyHotkeyRegistration(bool passOK, bool hideOK, const std::string& passError, const std::string& hideError) {
    if (passHotkey.assigned) {
        passHotkey.registered = passOK && !passHotkey.conflict;
        if (!passOK) {
            passHotkey.registered = false;
            if (!passError.empty()) passHotkey.conflict = true;
        }
    } else passHotkey.registered = false;
    if (hideHotkey.assigned) {
        hideHotkey.registered = hideOK && !hideHotkey.conflict;
        if (!hideOK) {
            hideHotkey.registered = false;
            if (!hideError.empty()) hideHotkey.conflict = true;
        }
    } else hideHotkey.registered = false;
    globalHotkeys = (passHotkey.assigned && passHotkey.registered) || (hideHotkey.assigned && hideHotkey.registered);
}
