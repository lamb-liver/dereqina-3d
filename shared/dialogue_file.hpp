#pragma once
#include "rules.hpp"
#include <filesystem>
#include <fstream>
#include <cstdio>
#include <set>
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

namespace DialogueFile {
namespace fs = std::filesystem;
inline constexpr auto preference = "pet.dialogue.builtin";
inline constexpr size_t maxFileBytes = 65536;

inline bool regular(const fs::path& path) {
    std::error_code error;
    return fs::is_regular_file(fs::symlink_status(path, error)) && !error;
}

// Only create a template on explicit request. Never truncate an existing file.
inline bool prepare(const fs::path& path, const Rules::Dialogue& dialogue = {}) {
    if (regular(path)) return true;
    std::string text = "# UTF-8　事件|時段|台詞　每行一句，行首加 # 可停用。\n"
        "# 時段：*、morning、day、evening、night。general 是備用句。儲存後選「重新載入台詞」。\n";
    auto rows = dialogue.defaults();
    if (rows.empty()) {
        text += "#general|*|請填寫台詞\n";
        for (const auto& key : dialogue.zoneEvents)
            if (key != "general") text += "#" + key + "|*|請填寫台詞\n";
    } else text += rows;
#ifdef _WIN32
    HANDLE h = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    DWORD written = 0;
    bool ok = WriteFile(h, text.data(), DWORD(text.size()), &written, nullptr) && written == text.size();
    return CloseHandle(h) && ok;
#else
    FILE* file = std::fopen(path.c_str(), "wx");
    if (!file) return false;
    bool ok = std::fwrite(text.data(), 1, text.size(), file) == text.size();
    return std::fclose(file) == 0 && ok;
#endif
}

inline bool validUtf8(const std::string& s) {
    for (size_t i = 0; i < s.size();) {
        unsigned char lead = s[i++];
        if (lead < 128) continue;
        if (lead < 0xc2 || lead > 0xf4) return false;
        int count = lead < 0xe0 ? 1 : lead < 0xf0 ? 2 : 3;
        if (s.size() - i < size_t(count)) return false;
        unsigned char second = s[i];
        if ((lead == 0xe0 && second < 0xa0) || (lead == 0xed && second >= 0xa0) ||
            (lead == 0xf0 && second < 0x90) || (lead == 0xf4 && second >= 0x90)) return false;
        while (count--) if ((s[i++] & 0xc0) != 0x80) return false;
    }
    return true;
}

inline bool loadPackDialogue(Rules::Dialogue& dialogue, const std::string& rows) {
    dialogue.packDefault = rows;
    return !rows.empty();
}

inline bool load(Rules::Dialogue& dialogue, const fs::path& path, std::string* issue = nullptr) {
    if (issue) {
        std::error_code ec;
        *issue = fs::exists(path, ec) ? "dialogue.txt 無法讀取、超過 64 KiB 或非 UTF-8" : "";
    }
    dialogue.custom.clear();
    if (!regular(path)) return false;
    std::ifstream file(path, std::ios::binary);
    if (!file) return false;
    std::string data(maxFileBytes + 1, '\0');
    file.read(data.data(), data.size());
    if (file.bad() || !file.eof() || size_t(file.gcount()) > maxFileBytes) return false;
    data.resize(size_t(file.gcount()));
    if (!validUtf8(data)) return false;
    if (data.compare(0, 3, "\xef\xbb\xbf") == 0) data.erase(0, 3);
    std::set<std::string> groups(dialogue.zoneEvents.begin(), dialogue.zoneEvents.end());
    std::istringstream defaults(std::string(Rules::Dialogue::builtIn) + dialogue.packDefault);
    for (std::string row; std::getline(defaults, row); )
        if (row.find('|') != std::string::npos) groups.insert(row.substr(0, row.find('|')));
    std::istringstream input(data);
    std::string result;
    int number = 0;
    auto invalid = [&](const char* reason) {
        if (issue) *issue = "dialogue.txt 第 " + std::to_string(number) + " 行 · " + reason;
        return false;
    };
    for (std::string row; std::getline(input, row); ) {
        ++number;
        auto start = row.find_first_not_of(" \t\r");
        if (start == std::string::npos || row[start] == '#') continue;
        row = row.substr(start, row.find_last_not_of(" \t\r") - start + 1);
        auto a = row.find('|');
        if (a == std::string::npos) return invalid("需要三欄");
        auto b = row.find('|', a + 1);
        if (b == std::string::npos || row.find('|', b + 1) != std::string::npos) return invalid("需要三欄");
        if (!groups.count(row.substr(0, a))) return invalid("未知事件");
        auto part = row.substr(a + 1, b - a - 1);
        if (part != "*" && part != "morning" && part != "day" && part != "evening" && part != "night") return invalid("無效時段");
        auto line = row.substr(b + 1);
        if (line.empty() || line.size() > 96) return invalid("台詞空白或超過 96 位元組");
        for (unsigned char c : line) if (c < 32 || c == 127) return invalid("台詞含控制字元");
        result += row + "\n";
    }
    if (issue) issue->clear();
    if (result.empty()) {
        if (dialogue.defaults().empty() && data.find('#') != std::string::npos) return true;
        if (issue) *issue = "dialogue.txt 沒有有效台詞";
        return false;
    }
    dialogue.custom = std::move(result);
    return true;
}
}
