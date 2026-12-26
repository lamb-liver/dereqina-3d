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
    std::string version, problem;
    std::string title() const {
        if (!problem.empty()) return problem;
        return name + (version.empty() ? "" : " (" + version + ")") + " [" + id + "]";
    }
};

inline std::string sanitizePackId(const std::string& raw) {
    if (raw.empty() || raw.size() > 64) return {};
    for (unsigned char c : raw)
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
              (c >= '0' && c <= '9') || c == '-' || c == '_')) return {};
    return raw;
}

inline std::string packIdKey(std::string id) {
    for (char& c : id) if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
    return id;
}

// Missing IDs inherit the whole folder name. Never merge by stripping characters.
inline PackListing describePack(const std::filesystem::path& dir, const Json& meta) {
    PackListing item;
    item.path = dir.u8string();
    auto folder = dir.filename().u8string();
    const auto* hitZones = meta.get("hitZones");
    bool legacy = meta.str("id") == "dereqina" && hitZones && hitZones->type == Json::OBJ && !meta.get("zones");
    item.id = sanitizePackId(meta.get("id") && !legacy ? meta.str("id") : folder);
    if (item.id.empty() || packIdKey(item.id) == "dereqina") {
        item.problem = folder + " · ID 無效或保留，請檢查 character.json";
        item.id.clear();
    }
    item.name = meta.str("name");
    if (item.name.empty()) item.name = meta.str("label");
    if (item.name.empty()) item.name = folder;
    item.version = meta.str("version");
    return item;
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
    std::map<std::string, size_t> first;
    std::filesystem::directory_iterator end;
    for (std::filesystem::directory_iterator it(root, error); !error && it != end; it.increment(error)) {
        auto dir = it->path();
        if (dir.filename().u8string().front() == '.' || !packFolderReady(dir)) continue;
        if (catalogMetadata(dir / "manifest.json", 2000000).str("schema") != "dereqina-3d-pack-v1") continue;
        auto item = describePack(dir, catalogMetadata(dir / "character.json", 20000));
        if (!item.id.empty()) {
            auto inserted = first.emplace(packIdKey(item.id), found.size());
            if (!inserted.second) {
                auto& prior = found[inserted.first->second];
                auto other = std::filesystem::u8path(prior.path).filename().u8string();
                item.problem = other + " / " + dir.filename().u8string() + " · ID 重複 " + item.id;
                if (prior.problem.empty()) prior.problem = item.problem;
            }
        }
        found.push_back(std::move(item));
    }
    std::sort(found.begin(), found.end(), [](const PackListing& a, const PackListing& b) {
        return a.name < b.name || (a.name == b.name && a.id < b.id);
    });
    return found;
}

inline std::string findPackPathById(const std::vector<PackListing>& packs, const std::string& id) {
    for (auto& pack : packs) if (!id.empty() && pack.id == id && pack.problem.empty()) return pack.path;
    return {};
}
