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

namespace {
namespace fs = std::filesystem;

PackListing manualListing(const std::string& path) {
    auto dir = fs::u8path(path);
    return describePack(dir, catalogMetadata(dir / "character.json", 20000));
}

std::unique_ptr<PetPack> validateCandidate(const Companion::PackRequest& request,
                                           const std::string& builtinDir) {
    auto next = std::make_unique<PetPack>();
    const auto& path = request.target.path;
    // Only the original host-supplied pack may contain parent components.
    // A listing flag alone must never grant that exception to an external path.
    const bool allowed = request.target.builtin
        ? request.target.id == "dereqina" && path == builtinDir && !path.empty() && path.find('\0') == std::string::npos
        : Polish::packPathSafe(path);
    if (!allowed) {
        next->error = "路徑不合法或資料夾無法讀取";
        return next;
    }
    auto local = fs::u8path(path) / "Extras";
    std::error_code ec;
    auto extras = !request.target.builtin && fs::is_directory(local, ec) ? local.u8string() : request.extras;
    if (!next->load(path, extras)) {
        if (next->error.empty()) next->error = "路徑不合法或資料夾無法讀取";
    }
    return next;
}
}

PackListing Companion::builtinListing() const {
    PackListing item;
    item.id = "dereqina";
    item.name = "德蕾琪娜";
    item.path = builtinPackDir;
    item.builtin = true;
    return item;
}

bool Companion::rejectPack(const std::string& problem) {
    packProgress.clear();
    packError = problem;
    if (host) host->showHint("未切換角色包 · " + problem, "info", 5, false, 1);
    return false;
}

void Companion::requestExternalPack(const std::string& path) {
    requestPack(path == builtinPackDir ? builtinListing() : manualListing(path), false);
}

void Companion::requestPack(PackListing target, bool catalog) {
    // Invalidate before any early return, including an invalid or built-in selection.
    manualPackPending = !catalog && !target.builtin;
    waitingPack.reset();
    checkingPack.reset();
    if (!target.problem.empty() || target.id.empty()) {
        rejectPack(target.problem.empty() ? "無效的角色 ID" : target.problem);
        return;
    }
    packError.clear();
    packProgress = "正在檢查 " + target.name;
    if (host) host->showHint(packProgress, "info", 2, false, 1);
    waitingPack = PackRequest{std::move(target), builtinExtrasDir, catalog};
    startPackWorker();
}

void Companion::startPackWorker() {
    if (packWorker.valid() || !waitingPack) return;
    checkingPack = std::move(waitingPack);
    waitingPack.reset();
    try {
        // No UI objects or references to Companion escape to the worker.
        packWorker = std::async(std::launch::async, validateCandidate, *checkingPack, builtinPackDir);
    } catch (const std::exception&) {
        checkingPack.reset();
        rejectPack("無法啟動角色包檢查");
    }
}

void Companion::pollPack() {
    if (!packWorker.valid() || packWorker.wait_for(std::chrono::seconds(0)) != std::future_status::ready) return;
    auto request = std::move(checkingPack);
    checkingPack.reset();
    std::unique_ptr<PetPack> result;
    try { result = packWorker.get(); }
    catch (const std::exception&) {
        if (request) rejectPack("角色包檢查失敗");
    }
    if (request && result) commitPack(*request, *result);
    result.reset();
    startPackWorker();
}

bool Companion::commitPack(const PackRequest& request, PetPack& next, bool startup) {
    const auto& item = request.target;
    packProgress.clear();
    if (!item.problem.empty()) return rejectPack(item.problem);
    if (!next.error.empty()) return rejectPack(item.name + " · " + next.error);
    if (!packFolderReady(fs::u8path(item.path))) return rejectPack(item.name + " · 角色包已移除");
    if (!item.builtin) {
        auto now = manualListing(item.path);
        if (!now.problem.empty()) return rejectPack(now.problem);
        if (now.id != item.id || (next.characterId != "dereqina" && next.characterId != item.id))
            return rejectPack(item.name + " · ID 已變更，請重新選擇");
        bool found = false;
        for (const auto& other : listCharacterPacks()) {
            if (packIdKey(other.id) != packIdKey(item.id)) continue;
            if (!other.problem.empty()) return rejectPack(other.problem);
            std::error_code error;
            if (!fs::equivalent(fs::u8path(other.path), fs::u8path(item.path), error))
                return rejectPack(fs::u8path(other.path).filename().u8string() + " / " +
                                  fs::u8path(item.path).filename().u8string() + " · ID 重複 " + item.id);
            found = true;
        }
        if (request.catalog && !found) return rejectPack(item.name + " · 清單已變更");
    }

    shown = prevShown = nullptr;
    anticipation.reset();
    queuedAction.reset();
    visit.reset(); seat.reset(); walkGoal.reset(); deferredWalk.reset();
    drop.reset(); hop.reset(); stayOnSill = false;
    preview.reset(); grabSpeech.end(); midWalkPaused = false;
    held.reset(); dragged = false; pendingClicks = 0; emoteGlyph.clear();
    pack.adopt(next);
    packDir = item.path;
    extrasDir = pack.extrasURL;
    currentPackId = item.id;
    packError.clear();
    packFallbackNotice = false;
    position.w = panelW();
    position.h = panelH();
    applyPackDialogue();
    if (!startup && host) {
        if (!screen.visible.empty() && !refuge) {
            position.x = clampd(position.x, screen.visible.minX(), std::max(screen.visible.minX(),screen.visible.maxX()-position.w));
            position.y = floorOrigin(screen.visible);
        }
        host->hideChrome();
        enterState(PetState::Idle, "idle", host->uptime());
        host->place(position);
        host->requestRedraw();
        savePrefs();
        if (!dialogueError.empty()) host->showHint(dialogueError, "info", 5, false, 1);
    }
    return true;
}

// Synchronous entry points are reserved for startup and isolated controller tests.
bool Companion::tryExternalPack(const std::string& path, const std::string& extras) {
    PackRequest request{manualListing(path), extras, false};
    auto candidate = validateCandidate(request, builtinPackDir);
    return commitPack(request, *candidate, true);
}

bool Companion::restoreBuiltinPack() {
    checkingPack.reset();
    waitingPack.reset();
    PackRequest request{builtinListing(), builtinExtrasDir, false};
    auto candidate = validateCandidate(request, builtinPackDir);
    return commitPack(request, *candidate);
}

bool Companion::switchCharacterPack(const std::string& id) {
    if (id == "dereqina") return restoreBuiltinPack();
    for (auto& item : listCharacterPacks()) {
        if (id.empty() || item.id != id) continue;
        if (!item.problem.empty()) return rejectPack(item.problem);
        PackRequest request{item, builtinExtrasDir, true};
        auto candidate = validateCandidate(request, builtinPackDir);
        return commitPack(request, *candidate);
    }
    return rejectPack("找不到角色包");
}

bool Companion::applySavedCharacterPack() {
    const auto saved = prefs.str("pet.packPath");
    const auto id = activePackId();
    if (saved.empty() && id == "dereqina") return true;
    if (saved == builtinPackDir && id == "dereqina") return true;
    if (!saved.empty()) {
        auto item = manualListing(saved);
        if (id == "dereqina" || item.id == id) {
            if (tryExternalPack(saved, builtinExtrasDir)) return true;
        } else packError = "角色 ID 已變更";
    } else {
        for (const auto& item : listCharacterPacks())
            if (item.id == id && item.problem.empty() && tryExternalPack(item.path, builtinExtrasDir)) return true;
        packError = "找不到唯一的角色包";
    }
    auto problem = packError;
    if (packDir != builtinPackDir) restoreBuiltinPack();
    packError = problem;
    packFallbackNotice = true;
    return false;
}
