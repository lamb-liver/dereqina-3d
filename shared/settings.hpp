#pragma once
#include "json.hpp"
#include <fstream>
#include <map>
#include <string>
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#else
#include <cstdio>
#endif

struct Settings {
    std::string path;
    Json root;
    Settings() { root.type = Json::OBJ; }
    bool load(const std::string& file) {
        path = file;
        std::ifstream f(file);
        if (!f) { root.type = Json::OBJ; return false; }
        std::string text((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
        try { root = parseJson(text); if (root.type != Json::OBJ) root.type = Json::OBJ; }
        catch (...) { root.type = Json::OBJ; return false; }
        return true;
    }
    void save() const {
        if (path.empty()) return;
        std::string tmp = path + ".tmp";
        {
            std::ofstream f(tmp);
            if (!f) return;
            f << "{\n";
            bool first = true;
            auto comma = [&] { if (!first) f << ",\n"; first = false; };
            for (auto& kv : root.o) {
                comma();
                f << "  " << jsonEscape(kv.first) << ": ";
                const Json& v = kv.second;
                if (v.type == Json::BOOL) f << (v.b ? "true" : "false");
                else if (v.type == Json::NUM) f << jsonNumber(v.n);
                else if (v.type == Json::STR) f << jsonEscape(v.s);
                else f << "null";
            }
            f << "\n}\n";
            if (!f) return;
        }
#ifdef _WIN32
        auto wide = [](const std::string& s) {
            if (s.empty()) return std::wstring();
            int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), nullptr, 0);
            std::wstring w(n, 0);
            MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), &w[0], n);
            return w;
        };
        MoveFileExW(wide(tmp).c_str(), wide(path).c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
#else
        std::rename(tmp.c_str(), path.c_str());
#endif
    }
    bool flag(const std::string& k, bool d) const { return root.flag(k, d); }
    int integer(const std::string& k, int d) const {
        auto* v = root.get(k);
        return v && v->type == Json::NUM ? int(v->n) : d;
    }
    double num(const std::string& k, double d) const { return root.num(k, d); }
    std::string str(const std::string& k, const std::string& d = "") const { return root.str(k, d); }
    void setFlag(const std::string& k, bool v) { Json j; j.type = Json::BOOL; j.b = v; root.o[k] = j; }
    void setInt(const std::string& k, int v) { Json j; j.type = Json::NUM; j.n = v; root.o[k] = j; }
    void setNum(const std::string& k, double v) { Json j; j.type = Json::NUM; j.n = v; root.o[k] = j; }
    void setStr(const std::string& k, const std::string& v) { Json j; j.type = Json::STR; j.s = v; root.o[k] = j; }
    void remove(const std::string& k) { root.o.erase(k); }
};
