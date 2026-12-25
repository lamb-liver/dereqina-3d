#pragma once
#include "pack.hpp"
#include "polish.hpp"
#include <algorithm>
#include <filesystem>
#include <string>
#include <vector>

struct PackListing {
    std::string id;
    std::string name;
    std::string path;
    bool builtin = false;
};

inline std::string sanitizePackId(const std::string& raw) {
    std::string id;
    for (unsigned char c : raw) {
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_')
            id.push_back(char(c));
    }
    return id;
}

inline bool packFolderReady(const std::filesystem::path& dir) {
    std::error_code error;
    return std::filesystem::is_directory(dir, error) &&
           std::filesystem::is_regular_file(dir / "manifest.json", error);
}

inline bool validateCharacterPack(const std::string& packDir, const std::string& extras, std::string& error) {
    if (!Polish::packPathSafe(packDir)) {
        error = "路徑不合法或資料夾無法讀取";
        return false;
    }
    PetPack pack;
    if (!pack.load(packDir, extras)) {
        error = pack.error.empty() ? "路徑不合法或資料夾無法讀取" : pack.error;
        return false;
    }
    error.clear();
    return true;
}

inline std::vector<PackListing> scanCharacterPacks(const std::string& packsDir, const std::string& extras) {
    std::vector<PackListing> found;
    std::error_code error;
    std::filesystem::path root = std::filesystem::u8path(packsDir);
    if (!std::filesystem::is_directory(root, error)) return found;
    for (auto& entry : std::filesystem::directory_iterator(root, error)) {
        if (error) break;
        if (!entry.is_directory()) continue;
        auto dir = entry.path();
        if (!packFolderReady(dir)) continue;
        std::string path = dir.u8string();
        std::string problem;
        PetPack pack;
        std::string localExtras = (dir / "Extras").u8string();
        if (!pack.load(path, extras.empty() ? localExtras : extras)) continue;
        PackListing item;
        item.id = sanitizePackId(pack.characterId.empty() ? dir.filename().u8string() : pack.characterId);
        if (item.id.empty() || item.id == "dereqina") item.id = sanitizePackId(dir.filename().u8string());
        if (item.id.empty() || item.id == "dereqina") continue;
        item.name = pack.characterName.empty() ? item.id : pack.characterName;
        item.path = path;
        found.push_back(std::move(item));
    }
    std::sort(found.begin(), found.end(), [](const PackListing& a, const PackListing& b) {
        return a.name < b.name || (a.name == b.name && a.id < b.id);
    });
    return found;
}

inline std::string findPackPathById(const std::vector<PackListing>& packs, const std::string& id) {
    for (auto& pack : packs) if (pack.id == id) return pack.path;
    return {};
}
