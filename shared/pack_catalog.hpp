#pragma once
#include "pack.hpp"
#include "json.hpp"
#include <fstream>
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

inline Json catalogMetadata(const std::filesystem::path& file, size_t limit) {
    std::error_code error;
    if (!std::filesystem::is_regular_file(std::filesystem::symlink_status(file, error))) return {};
    auto n = std::filesystem::file_size(file, error);
    if (error || !n || n > limit) return {};
    std::ifstream input(file, std::ios::binary);
    std::string data(size_t(n), char(0));
    if (!input.read(data.data(), n)) return {};
    try { return parseJson(data); } catch (...) { return {}; }
}

inline std::vector<PackListing> scanCharacterPacks(const std::string& packsDir, const std::string&) {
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
        if (catalogMetadata(dir / "manifest.json", 2000000).str("schema") != "dereqina-3d-pack-v1") continue;
        auto meta = catalogMetadata(dir / "character.json", 20000);
        PackListing item;
        item.id = sanitizePackId(meta.str("id"));
        if (item.id.empty() || item.id == "dereqina") item.id = sanitizePackId(dir.filename().u8string());
        if (item.id.empty() || item.id == "dereqina") continue;
        item.name = meta.str("name");
        if (item.name.empty()) item.name = meta.str("label");
        if (item.name.empty()) item.name = item.id;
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
