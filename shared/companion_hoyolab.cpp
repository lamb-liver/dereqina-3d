#include "companion.hpp"
#include "energy.hpp"
#include "polish.hpp"
#include "safety.hpp"
#include <sstream>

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
