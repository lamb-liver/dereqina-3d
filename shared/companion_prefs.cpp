#include "companion.hpp"
#include "energy.hpp"
#include "pack_catalog.hpp"
#include "safety.hpp"
#include <algorithm>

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
    auto savedId = prefs.str("pet.activePackId", "dereqina");
    if (savedId.empty()) savedId = "dereqina";
    if (savedId != "dereqina") {
        if (!applySavedCharacterPack()) packFallbackNotice = true;
    } else if (!savedPack.empty() && savedPack != packDir) {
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
    if (packDir == builtinPackDir || currentPackId.empty() || currentPackId == "dereqina")
        prefs.setStr("pet.activePackId", "dereqina");
    else prefs.setStr("pet.activePackId", sanitizePackId(currentPackId));
    prefs.setFlag("pet.hoyolab.enabled", hoyolabLinked);
    prefs.setStr("pet.hoyolab.role", hoyolabRole);
    prefs.setStr("pet.hoyolab.server", hoyolabServer);
    if (energy) prefs.setStr("pet.hoyolab.snapshot.v2", energySnapshotJson(*energy));
    prefs.save();
}
