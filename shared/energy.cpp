#include "energy.hpp"
#include "crypto.hpp"
#include "json.hpp"
#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <sstream>

EnergyLive EnergySnapshot::live(double now) const {
    EnergyLive out;
    out.max = max;
    if (current >= max) { out.current = max; out.secondsToFull = 0; return out; }
    int total = (max - current) * 360;
    if (!restore || *restore <= total - 360 || *restore > total) {
        out.current = current;
        return out;
    }
    int elapsed = int(std::min(double(*restore), std::max(0.0, now - fetchedAt)));
    int left = *restore - elapsed;
    out.current = max - (left + 359) / 360;
    out.secondsToFull = left;
    return out;
}

std::string zzzServerTitle(const std::string& code) {
    for (auto& s : kZZZServers) if (code == s.code) return s.title;
    return code;
}

bool zzzServerKnown(const std::string& code) {
    for (auto& s : kZZZServers) if (code == s.code) return true;
    return false;
}

std::string zzzServerGuess(const std::string& uid) {
    if (uid.size() != 10) return "";
    for (char c : uid) if (c < '0' || c > '9') return "";
    auto prefix = uid.substr(0, 2);
    if (prefix == "10") return "prod_gf_us";
    if (prefix == "13") return "prod_gf_jp";
    if (prefix == "15") return "prod_gf_eu";
    if (prefix == "17") return "prod_gf_sg";
    return "";
}

std::string zzzServerMenuTitle(const std::string& code) {
    std::string title = zzzServerTitle(code);
    if (title == code) return code;
    return title + " (" + code + ")";
}

std::string zzzSuggestedServer(const std::string& uid, const std::string& current, bool userPicked) {
    if (userPicked) return zzzServerKnown(current) ? current : "prod_gf_jp";
    auto guess = zzzServerGuess(uid);
    if (!guess.empty()) return guess;
    return zzzServerKnown(current) ? current : "prod_gf_jp";
}

std::string zzzSavedServer(const std::string& dropdownChoice) {
    return zzzServerKnown(dropdownChoice) ? dropdownChoice : "prod_gf_jp";
}

std::string hoyolabDS(double now) {
    if (now <= 0) now = double(std::time(nullptr));
    int t = int(now);
    static const char* letters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
    std::string r;
    for (int i = 0; i < 6; i++) r.push_back(letters[std::rand() % 52]);
    std::string raw = "salt=6s25p5ox5y14umn1p61aqyyvbvvl3lrt&t=" + std::to_string(t) + "&r=" + r;
    return std::to_string(t) + "," + r + "," + md5Hex(raw);
}

static std::string trim(const std::string& s) {
    size_t a = 0, b = s.size();
    while (a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\n' || s[a] == '\r')) a++;
    while (b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\n' || s[b - 1] == '\r')) b--;
    return s.substr(a, b - a);
}

static bool hasControl(const std::string& s) {
    for (unsigned char c : s) if (c < 32) return true;
    return false;
}

static std::optional<std::string> cookieField(const std::string& text, const std::string& name) {
    std::string value = trim(text);
    if (value.empty() || hasControl(value)) return std::nullopt;
    bool cookieish = value.find(';') != std::string::npos || value.rfind("ltuid_v2=", 0) == 0 ||
                     value.rfind("ltoken_v2=", 0) == 0 || value.find('=') != std::string::npos;
    if (cookieish) {
        std::string found;
        int count = 0;
        size_t start = 0;
        while (start <= value.size()) {
            size_t end = value.find(';', start);
            if (end == std::string::npos) end = value.size();
            std::string part = trim(value.substr(start, end - start));
            if (part.rfind(name + "=", 0) == 0) { found = part.substr(name.size() + 1); count++; }
            if (end == value.size()) break;
            start = end + 1;
        }
        if (count != 1) return std::nullopt;
        return found;
    }
    return value;
}

bool hoyolabCredentials(const std::string& id, const std::string& token, std::string& uid, std::string& secret) {
    auto fromCookie = token.find(';') != std::string::npos ? cookieField(token, "ltuid_v2") : std::optional<std::string>{};
    if (token.find(';') != std::string::npos && !fromCookie) return false;
    auto uidv = fromCookie ? fromCookie : cookieField(id, "ltuid_v2");
    auto tok = cookieField(token, "ltoken_v2");
    if (!uidv || uidv->empty() || !tok || tok->empty()) return false;
    for (char c : *uidv) if (c < '0' || c > '9') return false;
    for (char c : *tok) if (c == ' ' || c == '\t' || c == ';') return false;
    uid = *uidv;
    secret = *tok;
    return true;
}

static std::optional<int> jsonInt(const Json* v) {
    if (!v) return std::nullopt;
    if (v->type == Json::NUM) return int(v->n);
    if (v->type == Json::STR) {
        try { return std::stoi(v->s); } catch (...) { return std::nullopt; }
    }
    return std::nullopt;
}

bool parseZZZNote(const std::string& json, ZZZNote& note, std::string& error) {
    Json root;
    try { root = parseJson(json); } catch (...) { error = "回應格式無法解析。"; return false; }
    int code = jsonInt(root.get("retcode")).value_or(-1);
    if (code != 0) {
        if (code == -100 || code == 10001 || code == -101) error = "登入憑證無效或已過期，請重新複製 ltuid_v2 與 ltoken_v2。";
        else if (code == 10102) error = "HoYoLAB 的即時便箋未公開，請到 HoYoLAB 戰績頁開啟「實時便箋」。";
        else if (code == -10001 || code == 10002 || code == -10002) error = "找不到這個 UID 的絕區零角色，請確認 UID 與伺服器。";
        else error = "HoYoLAB 回傳錯誤 " + std::to_string(code) + "：" + root.str("message");
        return false;
    }
    auto* data = root.get("data");
    auto* energy = data ? data->get("energy") : nullptr;
    auto* progress = energy ? energy->get("progress") : nullptr;
    auto current = progress ? jsonInt(progress->get("current")) : std::nullopt;
    auto maxv = progress ? jsonInt(progress->get("max")) : std::nullopt;
    if (!current || !maxv || *maxv < 1 || *maxv > 100000 || *current < 0 || *current > *maxv) {
        error = "回應格式無法解析。";
        return false;
    }
    note.current = *current;
    note.max = *maxv;
    note.restore = energy ? jsonInt(energy->get("restore")) : std::nullopt;
    if (auto* v = data->get("vitality")) {
        auto c = jsonInt(v->get("current")), m = jsonInt(v->get("max"));
        if (c && m) note.vitality = {*c, *m};
    }
    if (auto* sign = data->get("card_sign"); sign && sign->type == Json::STR)
        note.cardSignDone = sign->s == "CardSignDone";
    if (auto* vhs = data->get("vhs_sale")) {
        auto state = vhs->str("sale_state");
        if (state == "SaleStateDone") note.videoStore = "營收待領取";
        else if (state == "SaleStateDoing") note.videoStore = "營業中";
        else if (state == "SaleStateNo") note.videoStore = "尚未開店";
    }
    return true;
}

std::string energySnapshotJson(const EnergySnapshot& s) {
    std::ostringstream o;
    o << "{\"role\":" << jsonEscape(s.role) << ",\"server\":" << jsonEscape(s.server)
      << ",\"current\":" << s.current << ",\"max\":" << s.max << ",\"fetchedAt\":" << jsonNumber(s.fetchedAt);
    if (s.restore) o << ",\"restore\":" << *s.restore;
    o << "}";
    return o.str();
}

bool parseEnergySnapshot(const std::string& json, EnergySnapshot& s) {
    try {
        Json j = parseJson(json);
        s.role = j.str("role");
        s.server = j.str("server");
        s.current = j.integer("current");
        s.max = j.integer("max");
        s.fetchedAt = j.num("fetchedAt");
        if (j.get("restore")) s.restore = j.integer("restore");
        return s.max >= 1 && s.max <= 100000 && s.current >= 0 && s.current <= s.max;
    } catch (...) { return false; }
}
