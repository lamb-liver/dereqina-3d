#pragma once
#include <algorithm>
#include <set>
#include <string>
#include <vector>

struct GameIdentity {
    std::string wmClass, wmInstance, title, comm, exe, cmdline, category;
};

namespace GameShield {
inline std::string lower(std::string s) {
    for (auto& c : s) if (c >= 'A' && c <= 'Z') c = char(c - 'A' + 'a');
    return s;
}
inline std::string baseName(const std::string& p) {
    auto i = p.find_last_of("/\\");
    return i == std::string::npos ? p : p.substr(i + 1);
}
inline const std::set<std::string>& knownIDs() {
    static const std::set<std::string> s = {
        "league of legends.exe", "leagueclient.exe", "leagueclientux.exe", "leagueoflegends",
        "tftclient-mac-shipping", "tftclient.exe", "zenlesszonezero.exe", "zenlesszonezero"};
    return s;
}
inline const std::set<std::string>& knownNames() {
    static const std::set<std::string> s = {"league of legends", "league of legends (tm) client",
                                            "teamfight tactics", "tftclient-mac-shipping",
                                            "zenless zone zero", "zenlesszonezero", "絕區零", "绝区零"};
    return s;
}
inline const std::vector<std::string>& gamePaths() {
    static const std::vector<std::string> v = {"/steamapps/common/", "/riot games/league of legends/", "zenlesszonezero"};
    return v;
}
inline const std::set<std::string>& systemOwners() {
    static const std::set<std::string> s = {
        "xfdesktop", "xfce4-panel", "xfce4-notifyd", "plasmashell", "gnome-shell", "nautilus-desktop",
        "desktop_window", "pcmanfm-desktop", "lxpanel", "lxqt-panel", "tint2", "polybar", "plank",
        "cairo-dock", "docky", "dunst", "krunner", "rofi", "dmenu", "ulauncher", "albert", "xscreensaver",
        "i3bar", "waybar", "budgie-panel", "mate-panel", "caja", "nemo-desktop", "conky",
        "desktop-pet", "dereqina-pet", "德蕾琪娜 3d"};
    return s;
}
inline std::vector<std::string> gameIDs(const GameIdentity& g) {
    std::vector<std::string> out = {lower(g.wmClass), lower(g.wmInstance), lower(g.comm), lower(baseName(g.exe))};
    std::string cmd = lower(g.cmdline);
    std::replace(cmd.begin(), cmd.end(), '\\', '/');
    size_t start = 0;
    while (start <= cmd.size()) {
        size_t end = cmd.find('\0', start);
        if (end == std::string::npos) end = cmd.size();
        std::string arg = cmd.substr(start, end - start);
        if (arg.size() > 4 && arg.compare(arg.size() - 4, 4, ".exe") == 0) out.push_back(baseName(arg));
        start = end + 1;
    }
    out.erase(std::remove(out.begin(), out.end(), std::string()), out.end());
    return out;
}
inline bool isGame(const GameIdentity& g, const std::set<std::string>& extra) {
    auto idList = gameIDs(g);
    std::string path = lower(g.exe + "\n" + g.cmdline);
    std::replace(path.begin(), path.end(), '\\', '/');
    std::string category = lower(g.category);
    for (auto& e : extra) {
        if (std::find(idList.begin(), idList.end(), e) != idList.end()) return true;
        if (e.find('/') != std::string::npos && path.find(e) != std::string::npos) return true;
    }
    if (category.find("game") != std::string::npos) return true;
    std::string cls = lower(g.wmClass), inst = lower(g.wmInstance);
    if ((cls.rfind("steam_app_", 0) == 0 && cls != "steam_app_0") ||
        (inst.rfind("steam_app_", 0) == 0 && inst != "steam_app_0")) return true;
    for (auto& p : gamePaths()) if (path.find(p) != std::string::npos) return true;
    for (auto& i : idList) if (knownIDs().count(i)) return true;
    return knownNames().count(lower(g.title)) || knownNames().count(lower(g.comm));
}
}  // namespace GameShield
