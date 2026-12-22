#pragma once
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <map>
#include <stdexcept>
#include <string>
#include <vector>

struct Json {
    enum Type { NUL, BOOL, NUM, STR, ARR, OBJ } type = NUL;
    bool b = false;
    double n = 0;
    std::string s;
    std::vector<Json> a;
    std::map<std::string, Json> o;

    int asInt(int d = 0) const { return type == NUM ? int(n) : d; }
    const Json* get(const std::string& k) const {
        auto it = o.find(k);
        return it == o.end() ? nullptr : &it->second;
    }
    std::string str(const std::string& k, const std::string& d = "") const {
        auto* v = get(k);
        return v && v->type == STR ? v->s : d;
    }
    double num(const std::string& k, double d = 0) const {
        auto* v = get(k);
        return v && v->type == NUM ? v->n : d;
    }
    int integer(const std::string& k, int d = 0) const { return int(num(k, d)); }
    bool flag(const std::string& k, bool d = false) const {
        auto* v = get(k);
        return v && v->type == BOOL ? v->b : d;
    }
};

class JsonParser {
    const std::string& t;
    size_t i = 0;
    void skip() {
        while (i < t.size() && std::isspace(static_cast<unsigned char>(t[i]))) ++i;
    }
    char peek() { skip(); return i < t.size() ? t[i] : 0; }
    char take() { skip(); return i < t.size() ? t[i++] : 0; }
    void expect(char c) {
        if (take() != c) throw std::runtime_error("json");
    }
    Json parseValue() {
        char c = peek();
        if (c == '{') return parseObj();
        if (c == '[') return parseArr();
        if (c == '"') return parseStr();
        if (c == 't' || c == 'f') return parseBool();
        if (c == 'n') { parseNull(); Json j; return j; }
        return parseNum();
    }
    Json parseObj() {
        expect('{');
        Json j; j.type = Json::OBJ;
        if (peek() == '}') { take(); return j; }
        for (;;) {
            Json k = parseStr();
            expect(':');
            j.o[k.s] = parseValue();
            char c = take();
            if (c == '}') break;
            if (c != ',') throw std::runtime_error("json");
        }
        return j;
    }
    Json parseArr() {
        expect('[');
        Json j; j.type = Json::ARR;
        if (peek() == ']') { take(); return j; }
        for (;;) {
            j.a.push_back(parseValue());
            char c = take();
            if (c == ']') break;
            if (c != ',') throw std::runtime_error("json");
        }
        return j;
    }
    Json parseStr() {
        expect('"');
        Json j; j.type = Json::STR;
        while (i < t.size()) {
            char c = t[i++];
            if (c == '"') return j;
            if (c == '\\') {
                if (i >= t.size()) break;
                char e = t[i++];
                switch (e) {
                case '"': case '\\': case '/': j.s.push_back(e); break;
                case 'b': j.s.push_back('\b'); break;
                case 'f': j.s.push_back('\f'); break;
                case 'n': j.s.push_back('\n'); break;
                case 'r': j.s.push_back('\r'); break;
                case 't': j.s.push_back('\t'); break;
                case 'u': {
                    if (i + 4 > t.size()) throw std::runtime_error("json");
                    unsigned cp = 0;
                    for (int k = 0; k < 4; k++) {
                        char h = t[i++];
                        cp <<= 4;
                        if (h >= '0' && h <= '9') cp |= h - '0';
                        else if (h >= 'a' && h <= 'f') cp |= h - 'a' + 10;
                        else if (h >= 'A' && h <= 'F') cp |= h - 'A' + 10;
                        else throw std::runtime_error("json");
                    }
                    if (cp < 0x80) j.s.push_back(char(cp));
                    else if (cp < 0x800) {
                        j.s.push_back(char(0xC0 | (cp >> 6)));
                        j.s.push_back(char(0x80 | (cp & 0x3F)));
                    } else {
                        j.s.push_back(char(0xE0 | (cp >> 12)));
                        j.s.push_back(char(0x80 | ((cp >> 6) & 0x3F)));
                        j.s.push_back(char(0x80 | (cp & 0x3F)));
                    }
                    break;
                }
                default: throw std::runtime_error("json");
                }
            } else j.s.push_back(c);
        }
        throw std::runtime_error("json");
    }
    Json parseBool() {
        Json j; j.type = Json::BOOL;
        if (t.compare(i, 4, "true") == 0) { i += 4; j.b = true; return j; }
        if (t.compare(i, 5, "false") == 0) { i += 5; j.b = false; return j; }
        throw std::runtime_error("json");
    }
    void parseNull() {
        if (t.compare(i, 4, "null") == 0) { i += 4; return; }
        throw std::runtime_error("json");
    }
    Json parseNum() {
        skip();
        size_t start = i;
        if (i < t.size() && (t[i] == '-' || t[i] == '+')) ++i;
        while (i < t.size() && (std::isdigit(static_cast<unsigned char>(t[i])) || t[i] == '.' || t[i] == 'e' || t[i] == 'E' || t[i] == '+' || t[i] == '-')) ++i;
        if (start == i) throw std::runtime_error("json");
        Json j; j.type = Json::NUM;
        j.n = std::strtod(t.c_str() + start, nullptr);
        return j;
    }
public:
    explicit JsonParser(const std::string& text) : t(text) {}
    Json parse() {
        Json j = parseValue();
        skip();
        if (i != t.size()) throw std::runtime_error("json");
        return j;
    }
};

inline Json parseJson(const std::string& text) { return JsonParser(text).parse(); }

inline std::string jsonNumber(double n) {
    if (!std::isfinite(n)) return "0";
    char buf[64];
    if (n == std::trunc(n) && std::fabs(n) <= 9007199254740991.0) {
        std::snprintf(buf, sizeof buf, "%.0f", n);
        return buf;
    }
    std::snprintf(buf, sizeof buf, "%.17g", n);
    return buf;
}

inline std::string jsonEscape(const std::string& s) {
    std::string o;
    o.push_back('"');
    for (unsigned char c : s) {
        switch (c) {
        case '"': o += "\\\""; break;
        case '\\': o += "\\\\"; break;
        case '\n': o += "\\n"; break;
        case '\r': o += "\\r"; break;
        case '\t': o += "\\t"; break;
        default:
            if (c < 0x20) {
                char buf[8];
                std::snprintf(buf, sizeof buf, "\\u%04x", c);
                o += buf;
            } else o.push_back(char(c));
        }
    }
    o.push_back('"');
    return o;
}
