#pragma once
#include <ctime>
#include <optional>
#include <string>
#include <utility>

struct EnergyLive {
    int current = 0, max = 240;
    std::optional<int> secondsToFull;
};

struct EnergySnapshot {
    std::string role, server;
    int current = 0, max = 240;
    std::optional<int> restore;
    double fetchedAt = 0;
    EnergyLive live(double now) const;
};

struct ZZZNote {
    int current = 0, max = 240;
    std::optional<int> restore;
    std::optional<std::pair<int, int>> vitality;
    std::optional<bool> cardSignDone;
    std::string videoStore;
};

struct ZZZServer {
    const char* code;
    const char* title;
};

inline const ZZZServer kZZZServers[] = {
    {"prod_gf_jp", "亞服 Asia"},
    {"prod_gf_sg", "台港澳 TW/HK/MO"},
    {"prod_gf_us", "美服 America"},
    {"prod_gf_eu", "歐服 Europe"},
};

std::string zzzServerTitle(const std::string& code);
bool zzzServerKnown(const std::string& code);
std::string zzzServerGuess(const std::string& uid);
std::string zzzServerMenuTitle(const std::string& code);
// UID 前綴只在使用者尚未手動改過下拉選單時作為建議；儲存一律採用最終下拉選擇。
std::string zzzSuggestedServer(const std::string& uid, const std::string& current, bool userPicked);
std::string zzzSavedServer(const std::string& dropdownChoice);
std::string hoyolabDS(double now = 0);
bool hoyolabCredentials(const std::string& id, const std::string& token, std::string& uid, std::string& secret);
bool parseZZZNote(const std::string& json, ZZZNote& note, std::string& error);
std::string energySnapshotJson(const EnergySnapshot& s);
bool parseEnergySnapshot(const std::string& json, EnergySnapshot& s);
