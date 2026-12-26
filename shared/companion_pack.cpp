#include "companion.hpp"
#include "dialogue_file.hpp"
#include "motion.hpp"
#include "pack_catalog.hpp"
#include "rules.hpp"
#include "version.hpp"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <ctime>
#include <filesystem>
#include <random>
#include <sstream>
#include <utility>

#include "companion_rng.hpp"

std::string Companion::packsRoot() const {
    if (host) return host->packsDir();
    return {};
}

std::string Companion::activePackId() const {
    auto id = prefs.str("pet.activePackId", "dereqina");
    return id.empty() ? "dereqina" : id;
}

std::string Companion::dialoguePreferenceKey() const {
    auto id = currentPackId.empty() ? activePackId() : currentPackId;
    if (id.empty() || id == "dereqina") return DialogueFile::preference;
    return "pet.pack." + sanitizePackId(id) + ".dialogue.builtin";
}

std::string Companion::dialogueFilePath() const {
    if (!host) return {};
    auto id = currentPackId.empty() ? activePackId() : currentPackId;
    auto root = std::filesystem::u8path(host->configDir());
    if (id.empty() || id == "dereqina") return (root / "dialogue.txt").u8string();
    return (root / "characters" / sanitizePackId(id) / "dialogue.txt").u8string();
}

void Companion::applyPackDialogue() {
    singleTapUntil = 0;
    tapRepeat.reset();
    dialogue.useBuiltin = currentPackId == "dereqina";
    dialogue.packDefault = pack.packDialogue;
    dialogue.zoneEvents.clear();
    for (const auto& zone : pack.characterZones) {
        const auto& key = zone.dialogue.empty() ? zone.name : zone.dialogue;
        auto& events = dialogue.zoneEvents;
        if (key.find_first_of("|\r\n") == std::string::npos &&
            std::find(events.begin(), events.end(), key) == events.end()) events.push_back(key);
    }
    loadDialoguePreferences();
}

std::vector<PackListing> Companion::listCharacterPacks() const {
    auto root = packsRoot();
    if (root.empty()) return {};
    std::error_code error;
    std::filesystem::create_directories(std::filesystem::u8path(root), error);
    return scanCharacterPacks(root, extrasDir.empty() ? builtinExtrasDir : extrasDir);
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
    // Cached frames belong to the old pack, including both blend endpoints.
    shown = prevShown = nullptr;
    anticipation.reset();
    pack.adopt(next);
    packDir = packPath;
    extrasDir = extras;
    packError.clear();
    currentPackId = (packPath == builtinPackDir || pack.characterId.empty()) ? "dereqina" : sanitizePackId(pack.characterId);
    if (currentPackId.empty()) currentPackId = "dereqina";
    applyPackDialogue();
    return true;
}

bool Companion::tryExternalPack(const std::string& packPath, const std::string& extras) {
    PetPack next;
    std::string localExtras = extras;
    std::filesystem::path extraDir = std::filesystem::u8path(packPath) / "Extras";
    std::error_code error;
    if (std::filesystem::is_directory(extraDir, error)) localExtras = extraDir.u8string();
    if (!Polish::packPathSafe(packPath) || !next.load(packPath, localExtras)) {
        packError = next.error.empty() ? "路徑不合法或資料夾無法讀取" : next.error;
        packFallbackNotice = true;
        return false;
    }
    // Cached frames belong to the old pack, including both blend endpoints.
    shown = prevShown = nullptr;
    anticipation.reset();
    pack.adopt(next);
    packDir = packPath;
    extrasDir = localExtras;
    packError.clear();
    packFallbackNotice = false;
    currentPackId = sanitizePackId(pack.characterId);
    if (currentPackId.empty() || currentPackId == "dereqina") {
        currentPackId = sanitizePackId(std::filesystem::u8path(packPath).filename().u8string());
        if (currentPackId.empty() || currentPackId == "dereqina") currentPackId = "custom";
    }
    queuedAction.reset();
    position.w = panelW();
    position.h = panelH();
    applyPackDialogue();
    savePrefs();
    if (host) {
        enterState(PetState::Idle, "idle", host->uptime());
        host->place(position);
        host->requestRedraw();
    }
    return true;
}

bool Companion::restoreBuiltinPack() {
    if (builtinPackDir.empty()) return false;
    bool ok = loadPack(builtinPackDir, builtinExtrasDir);
    packFallbackNotice = false;
    packError.clear();
    currentPackId = "dereqina";
    prefs.remove("pet.packPath");
    prefs.setStr("pet.activePackId", "dereqina");
    savePrefs();
    if (ok && host) {
        position.w = panelW();
        position.h = panelH();
        enterState(PetState::Idle, "idle", host->uptime());
        host->place(position);
    }
    return ok;
}

bool Companion::switchCharacterPack(const std::string& id) {
    auto wanted = sanitizePackId(id);
    if (wanted.empty() || wanted == "dereqina") return restoreBuiltinPack();
    auto packs = listCharacterPacks();
    auto path = findPackPathById(packs, wanted);
    if (path.empty() || !tryExternalPack(path, extrasDir.empty() ? builtinExtrasDir : extrasDir)) {
        if (path.empty()) packError = "找不到角色包";
        if (host) host->showHint("未切換角色包 · " + packError, "info", 5, false, 1);
        return false;
    }
    prefs.setStr("pet.activePackId", wanted);
    prefs.setStr("pet.packPath", path);
    savePrefs();
    return true;
}

bool Companion::applySavedCharacterPack() {
    auto id = activePackId();
    if (id == "dereqina") {
        auto saved = prefs.str("pet.packPath");
        if (saved.empty() || saved == builtinPackDir) return true;
        if (tryExternalPack(saved, extrasDir.empty() ? builtinExtrasDir : extrasDir)) return true;
        packFallbackNotice = true;
        restoreBuiltinPack();
        return false;
    }
    if (switchCharacterPack(id)) return true;
    restoreBuiltinPack();
    packFallbackNotice = true;
    return false;
}

