#pragma once
#include "geom.hpp"
#include <algorithm>
#include <cctype>
#include <string>
#include <vector>

namespace Safety {

enum class Platform { Mac, Linux, Windows };

struct HotkeyChord {
    bool assigned = false;
    unsigned key = 0;
    unsigned modifiers = 0;
    bool registered = false;
    bool conflict = false;
    std::string label;
};

inline bool advertised(const HotkeyChord& chord) {
    return chord.assigned && chord.registered && !chord.conflict && !chord.label.empty();
}

inline std::string advertisedLabel(const HotkeyChord& chord) {
    return advertised(chord) ? chord.label : std::string();
}

inline std::string menuTitle(const std::string& base, const HotkeyChord& chord) {
    auto label = advertisedLabel(chord);
    return label.empty() ? base : base + "（" + label + "）";
}

// Carbon / Win32 / X11 modifier bits used by this project.
enum Mod : unsigned {
    MacOption = 1u << 0,
    MacCommand = 1u << 1,
    MacShift = 1u << 2,
    MacControl = 1u << 3,
    LinuxAlt = 1u << 0,
    LinuxSuper = 1u << 1,
    LinuxShift = 1u << 2,
    LinuxControl = 1u << 3,
    WinAlt = 1u << 0,
    WinSuper = 1u << 1,
    WinShift = 1u << 2,
    WinControl = 1u << 3
};

inline unsigned asciiUpper(unsigned key) {
    if (key >= 'a' && key <= 'z') return key - 32;
    return key;
}

inline bool macSystemConflict(unsigned key, unsigned modifiers) {
    key = asciiUpper(key);
    unsigned optCmd = MacOption | MacCommand;
    if ((modifiers & optCmd) != optCmd) return false;
    // Show/Hide Dock, Hide Others, Force Quit, Mission Control-adjacent combos.
    return key == 'D' || key == 'H' || key == 'M' || key == 'W' || key == 'Q' || key == ' ' || key == 0x1B;
}

inline bool linuxReserved(unsigned key, unsigned modifiers) {
    key = asciiUpper(key);
    unsigned altSuper = LinuxAlt | LinuxSuper;
    if ((modifiers & altSuper) != altSuper) return false;
    return key == 'T' || key == 'S' || key == 'L' || key == 0x09;
}

inline bool windowsReserved(unsigned key, unsigned modifiers) {
    key = asciiUpper(key);
    if ((modifiers & WinSuper) && !(modifiers & WinAlt) && !(modifiers & WinControl)) return true;
    unsigned altWin = WinAlt | WinSuper;
    if ((modifiers & altWin) == altWin && (key == ' ' || key == 0x09)) return true;
    return false;
}

inline bool conflictsWithSystem(Platform platform, unsigned key, unsigned modifiers) {
    if (platform == Platform::Mac) return macSystemConflict(key, modifiers);
    if (platform == Platform::Linux) return linuxReserved(key, modifiers);
    return windowsReserved(key, modifiers);
}

inline std::string macLabel(unsigned key, unsigned modifiers) {
    std::string out;
    if (modifiers & MacControl) out += "⌃";
    if (modifiers & MacOption) out += "⌥";
    if (modifiers & MacShift) out += "⇧";
    if (modifiers & MacCommand) out += "⌘";
    char c = char(asciiUpper(key));
    if (c >= 32 && c < 127) out += c;
    return out;
}

inline std::string linuxLabel(unsigned key, unsigned modifiers) {
    std::string out;
    if (modifiers & LinuxControl) out += "Ctrl+";
    if (modifiers & LinuxAlt) out += "Alt+";
    if (modifiers & LinuxShift) out += "Shift+";
    if (modifiers & LinuxSuper) out += "Super+";
    char c = char(asciiUpper(key));
    if (c >= 32 && c < 127) out += c;
    return out;
}

inline std::string windowsLabel(unsigned key, unsigned modifiers) {
    std::string out;
    if (modifiers & WinControl) out += "Ctrl+";
    if (modifiers & WinAlt) out += "Alt+";
    if (modifiers & WinShift) out += "Shift+";
    if (modifiers & WinSuper) out += "Win+";
    char c = char(asciiUpper(key));
    if (c >= 32 && c < 127) out += c;
    return out;
}

inline std::string chordLabel(Platform platform, unsigned key, unsigned modifiers) {
    if (platform == Platform::Mac) return macLabel(key, modifiers);
    if (platform == Platform::Linux) return linuxLabel(key, modifiers);
    return windowsLabel(key, modifiers);
}

struct OverlayDecision {
    bool clickThrough = false;
    bool hideOverlays = false;
    bool showHoverBar = false;
    bool hoverIgnoresMouse = true;
    bool hintIgnoresMouse = true;
    bool closeIgnoresMouse = true;
};

inline OverlayDecision resolveOverlay(bool manualPass, bool timedPass, bool rulePass,
                                      bool hidden, bool hoverEnabled, bool interactive,
                                      bool held, bool menuOpen) {
    OverlayDecision d;
    bool anyPass = manualPass || timedPass || rulePass;
    d.clickThrough = anyPass || hidden || !interactive;
    d.hideOverlays = hidden || !interactive;
    d.showHoverBar = hoverEnabled && interactive && !hidden && !anyPass && !held && !menuOpen;
    d.hoverIgnoresMouse = !d.showHoverBar || d.clickThrough;
    d.hintIgnoresMouse = true;
    d.closeIgnoresMouse = d.clickThrough || d.hideOverlays;
    return d;
}

struct TitlebarInsets {
    double left = 100;
    double right = 40;
    double titlebarHeight = 28;
};

inline TitlebarInsets titlebarInsets(Platform platform) {
    if (platform == Platform::Windows) return {12, 140, 32};
    if (platform == Platform::Linux) return {100, 80, 28};
    return {100, 40, 28};
}

inline bool seatClearsTitlebar(double hipX, double boxMinX, double boxMaxX, TitlebarInsets insets) {
    return hipX >= boxMinX + insets.left && hipX <= boxMaxX - insets.right;
}

inline bool titlebarStripHit(double x, double y, const Rect& window, TitlebarInsets insets, bool yUp) {
    if (window.empty()) return false;
    double bandMin = yUp ? window.maxY() - insets.titlebarHeight : window.minY();
    double bandMax = yUp ? window.maxY() : window.minY() + insets.titlebarHeight;
    return x >= window.minX() && x <= window.maxX() && y >= bandMin && y <= bandMax;
}

inline std::string maskUID(const std::string& uid) {
    if (uid.empty()) return "";
    std::string digits;
    for (unsigned char c : uid) if (std::isdigit(c)) digits.push_back(char(c));
    const std::string& src = digits.empty() ? uid : digits;
    if (src.size() <= 4) return std::string(src.size(), '*');
    return std::string("••••") + src.substr(src.size() - 4);
}

inline bool looksSensitive(const std::string& text) {
    auto lower = text;
    for (char& c : lower) c = char(std::tolower(static_cast<unsigned char>(c)));
    return lower.find("ltoken") != std::string::npos || lower.find("ltuid") != std::string::npos ||
           lower.find("cookie:") != std::string::npos;
}

struct SecretDeleteResult {
    bool ok = true;
    bool missing = false;
    std::string error;
};

inline SecretDeleteResult interpretSecretDelete(bool apiSucceeded, bool notFound, const std::string& detail) {
    if (apiSucceeded || notFound) return {true, notFound, ""};
    std::string message = detail.empty() ? "無法刪除登入憑證，請稍後再試。" : detail;
    if (looksSensitive(message)) message = "無法刪除登入憑證，請稍後再試。";
    return {false, false, message};
}

inline bool staleHoYoLABResponse(int ticket, int epoch, bool linked) {
    return !linked || ticket != epoch;
}

struct RecoveryState {
    bool hidden = false;
    bool clickThrough = false;
    bool hoverOff = false;
    bool menuBarHidden = false;
    bool autoAvoidance = false;
    std::string hideReason;
    std::string passReason;
};

inline std::string recoverySummary(const RecoveryState& state) {
    std::vector<std::string> parts;
    if (state.hidden) parts.push_back(state.hideReason.empty() ? "角色目前收起或避讓中" : state.hideReason);
    if (state.clickThrough) parts.push_back(state.passReason.empty() ? "滑鼠穿透生效中" : state.passReason);
    if (state.hoverOff) parts.push_back("懸停工具列已關閉");
    if (state.menuBarHidden) parts.push_back("選單列圖示可能被隱藏");
    if (parts.empty()) return "德蕾琪娜 3D 仍在執行。可從這裡顯示角色、恢復互動或結束。";
    std::string out = "目前狀態：";
    for (size_t i = 0; i < parts.size(); i++) {
        if (i) out += "；";
        out += parts[i];
    }
    return out;
}

inline bool canRevealCharacter(const RecoveryState& state) {
    return state.hidden && !state.autoAvoidance;
}

inline bool canRestoreInteraction(const RecoveryState& state) {
    return state.clickThrough && state.passReason.find("規則") == std::string::npos &&
           state.passReason.find("安靜") == std::string::npos;
}

}  // namespace Safety
