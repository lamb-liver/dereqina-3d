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

#include "companion_rng.hpp"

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

