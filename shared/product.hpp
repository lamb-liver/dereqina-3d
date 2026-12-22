#pragma once
#include "settings.hpp"
#include "version.hpp"
#include <algorithm>
#include <cmath>
#include <string>
#include <vector>

namespace Product {

inline constexpr double kHoverDelay = 0.30;
inline constexpr double kDismissHysteresis = 0.22;
inline constexpr int kHoverButtonCount = 4;
inline constexpr int kHoverButtonWidth = 34;
inline constexpr int kHoverBarWidth = kHoverButtonWidth * kHoverButtonCount + 8;
inline constexpr int kHoverBarHeight = 32;

inline std::string versionLabel(const std::string& version, int build) {
    std::string out = std::string(DEREQINA_PRODUCT) + " · " + version;
    if (build > 0) out += "（" + std::to_string(build) + "）";
    return out;
}

inline std::string bundledVersionLabel() {
    return versionLabel(DEREQINA_VERSION, DEREQINA_BUILD);
}

struct PassSources {
    bool preferenceManual = false;
    bool timed = false;
    bool rule = false;
    bool quietMode = false;
};

inline bool effectivePass(const PassSources& s) {
    return s.preferenceManual || s.timed || s.rule || s.quietMode;
}

inline PassSources clearManualPass(PassSources s) {
    s.preferenceManual = false;
    return s;
}

inline PassSources clearTimedPass(PassSources s) {
    s.timed = false;
    return s;
}

inline PassSources clearQuietMode(PassSources s) {
    s.quietMode = false;
    return s;
}

inline std::string passAnnotation(const PassSources& s) {
    if (s.preferenceManual && (s.rule || s.quietMode)) return "此 App 仍要求穿透";
    if (!s.preferenceManual && s.rule) return "此 App 仍要求穿透";
    if (!s.preferenceManual && s.quietMode) return "安靜陪伴暫停互動";
    if (s.timed && !s.preferenceManual) return "計時穿透尚未結束";
    return "";
}

struct LifeSources {
    bool preference = true;
    bool batteryPause = false;
    bool quietPause = false;
};

inline bool effectiveLife(const LifeSources& s) {
    return s.preference && !s.batteryPause && !s.quietPause;
}

inline std::string lifeAnnotation(const LifeSources& s) {
    if (s.preference && s.batteryPause) return "使用電池，暫停自主動作";
    if (s.preference && s.quietPause) return "安靜陪伴暫停自主動作";
    return "";
}

struct StatusInput {
    std::string modeTitle = "原地陪伴";
    std::string screenName = "主螢幕";
    std::string appName;
    std::string queuedAction;
    int hideMinutesLeft = 0;
    bool hiddenManual = false;
    bool hiddenByApp = false;
    bool hiddenByAvoidance = false;
    bool passManual = false;
    bool passTimed = false;
    bool passRule = false;
    bool quietMode = false;
    bool originalScreenMissing = false;
    bool onMainAfterFallback = false;
    bool perched = false;
    bool stayOnSill = false;
};

inline std::string clipScreenName(const std::string& name, size_t maxChars = 18) {
    if (name.size() <= maxChars) return name;
    return name.substr(0, maxChars - 1) + "…";
}

inline std::string statusSummary(const StatusInput& in) {
    if (!in.queuedAction.empty()) return "收步後" + in.queuedAction;
    if (in.hiddenManual) {
        if (in.hideMinutesLeft > 0) return "已收起 · " + std::to_string(in.hideMinutesLeft) + " 分鐘後顯示";
        return "已收起";
    }
    if (in.hiddenByApp) return "因 " + (in.appName.empty() ? std::string("App") : in.appName) + " 暫停顯示";
    if (in.hiddenByAvoidance) return "遊戲或全螢幕避讓中";
    if (in.passManual && in.passRule) return "已解除手動穿透 · 此 App 仍要求穿透";
    if (in.passManual || in.passTimed || in.passRule || in.quietMode) return "滑鼠穿透中";
    if (in.onMainAfterFallback || in.originalScreenMissing) return "目前位於主螢幕 · 原位置已保留";
    if (in.stayOnSill && in.perched) return "留在這個窗沿 · " + clipScreenName(in.screenName);
    return in.modeTitle + " · " + clipScreenName(in.screenName);
}

inline std::string recoveryAction(const StatusInput& in) {
    if (!in.queuedAction.empty()) return "取消下一個動作";
    if (in.hiddenManual) return "顯示角色";
    if (in.hiddenByApp) return "編輯此規則…";
    if (in.hiddenByAvoidance) return "查看生效規則…";
    if (in.passManual && in.passRule) return "查看生效規則…";
    if (in.passManual || in.passTimed) return "恢復互動";
    if (in.passRule || in.quietMode) return "查看生效規則…";
    if (in.originalScreenMissing || in.onMainAfterFallback) return "移到此螢幕";
    return "立即收起";
}

inline std::string hideShowTitle(bool hiddenManual) {
    return hiddenManual ? "顯示角色" : "立即收起";
}

// 頂層選單永遠保留「立即收起／顯示角色」；其他恢復動作另列，且不重複。
inline std::vector<std::string> topLevelControlTitles(const StatusInput& in) {
    std::string recovery = recoveryAction(in);
    std::string hide = hideShowTitle(in.hiddenManual);
    std::vector<std::string> out;
    if (!recovery.empty() && recovery != hide) out.push_back(recovery);
    out.push_back(hide);
    return out;
}

inline std::string missingScreenMessage() {
    return "原螢幕未連接，移至主螢幕";
}

enum class HoverPhase { Idle, Waiting, Visible, Dismissing };

struct HoverMachine {
    HoverPhase phase = HoverPhase::Idle;
    double waitUntil = 0;
    double hideAt = 0;
    int pressed = -1;
};

struct HoverSample {
    double now = 0;
    bool allowed = false;
    bool nearCharacter = false;
    bool onBar = false;
    bool towardBar = false;
};

inline bool hoverVisible(const HoverMachine& m) {
    return m.phase == HoverPhase::Visible || m.phase == HoverPhase::Dismissing;
}

inline bool updateHover(HoverMachine& m, const HoverSample& s) {
    if (!s.allowed) {
        m = {};
        return false;
    }
    const bool engaged = s.nearCharacter || s.onBar || (hoverVisible(m) && s.towardBar);
    if (engaged) {
        m.hideAt = 0;
        if (m.phase == HoverPhase::Visible || m.phase == HoverPhase::Dismissing) {
            m.phase = HoverPhase::Visible;
            return true;
        }
        if (m.phase == HoverPhase::Idle) {
            m.phase = HoverPhase::Waiting;
            m.waitUntil = s.now + kHoverDelay;
            return false;
        }
        if (m.phase == HoverPhase::Waiting) {
            if (s.now >= m.waitUntil) {
                m.phase = HoverPhase::Visible;
                return true;
            }
            return false;
        }
    }
    if (m.phase == HoverPhase::Waiting) {
        m.phase = HoverPhase::Idle;
        m.waitUntil = 0;
        return false;
    }
    if (m.phase == HoverPhase::Visible) {
        m.phase = HoverPhase::Dismissing;
        m.hideAt = s.now + kDismissHysteresis;
        return true;
    }
    if (m.phase == HoverPhase::Dismissing) {
        if (s.now >= m.hideAt) {
            m = {};
            return false;
        }
        return true;
    }
    return false;
}

inline void hoverPress(HoverMachine& m, int index) {
    m.pressed = index;
}

inline int hoverRelease(HoverMachine& m, int index, bool inside) {
    int pressed = m.pressed;
    m.pressed = -1;
    if (!inside || pressed < 0 || pressed != index) return -1;
    return pressed;
}

inline bool towardToolbar(double cursorX, double cursorY, double charMidX, double charMaxY,
                          double barMinX, double barMinY, double barMaxX, double barMaxY) {
    if (cursorX >= barMinX && cursorX <= barMaxX && cursorY >= barMinY && cursorY <= barMaxY) return true;
    double left = std::min(charMidX, barMinX) - 8;
    double right = std::max(charMidX, barMaxX) + 8;
    double bottom = std::min(charMaxY, barMinY) - 8;
    double top = std::max(charMaxY, barMaxY) + 8;
    return cursorX >= left && cursorX <= right && cursorY >= bottom && cursorY <= top;
}

struct IntroGate {
    bool seen = false;
    bool characterVisible = false;
    bool hiddenByAvoidance = false;
    bool hiddenByRule = false;
    bool asleep = false;
};

inline bool canConsumeIntro(const IntroGate& g) {
    return !g.seen && g.characterVisible && !g.hiddenByAvoidance && !g.hiddenByRule && !g.asleep;
}

inline std::string introHintText(bool menuBar) {
    return menuBar
        ? "選單在螢幕頂端狀態列 · 拖曳可放上窗沿 · 可從選單立即收起"
        : "選單在系統匣 · 拖曳可放上窗沿 · 可從選單立即收起";
}

enum class LoginKind { Enabled, Disabled, RequiresApproval, Failed };

inline std::string loginStatusLabel(LoginKind kind, const std::string& detail = "") {
    switch (kind) {
    case LoginKind::Enabled: return "已啟用";
    case LoginKind::Disabled: return "未啟用";
    case LoginKind::RequiresApproval: return "待系統批准";
    case LoginKind::Failed: return detail.empty() ? "失敗" : ("失敗 · " + detail);
    }
    return "未啟用";
}

inline std::vector<std::string> resetItemList() {
    return {
        "陪伴模式",
        "永遠置頂",
        "持續滑鼠穿透",
        "跟隨所有桌面",
        "各螢幕尺寸與底部位置",
        "靠近游標",
        "自己找窗沿",
        "自主動作、觸摸與注視",
        "浮動工具列",
        "快捷鍵",
        "App 避讓規則",
        "提醒與電量連動"
    };
}

inline std::string resetConfirmationText() {
    std::string out = "將重設以下設定：";
    auto items = resetItemList();
    for (size_t i = 0; i < items.size(); i++) {
        out += (i ? "、" : "") + items[i];
    }
    out += "。此動作無法復原。";
    return out;
}

struct PersistSnapshot {
    std::string companionMode = "free";
    bool pinned = true;
    bool lockClickThrough = false;
    bool followAllSpaces = true;
    bool approachCursor = true;
    bool seekSill = true;
    bool lifeEnabled = true;
    bool strokesEnabled = true;
    bool responsive = true;
    bool hoverChrome = true;
    bool reduceMotion = false;
    int widthPt = 144;
    std::string lastScreenKey;
    double lastFraction = 0.82;
};

inline void writeSnapshot(Settings& prefs, const PersistSnapshot& s) {
    prefs.setStr("companionMode", s.companionMode);
    prefs.setFlag("pet.pinned", s.pinned);
    prefs.setFlag("lockClickThrough", s.lockClickThrough);
    prefs.setFlag("followAllSpaces", s.followAllSpaces);
    prefs.setFlag("pet.approachCursor", s.approachCursor);
    prefs.setFlag("pet.seekSill", s.seekSill);
    prefs.setFlag("lifeEnabled", s.lifeEnabled);
    prefs.setFlag("strokesEnabled", s.strokesEnabled);
    prefs.setFlag("pet.responses", s.responsive);
    prefs.setFlag("pet.hoverChrome", s.hoverChrome);
    prefs.setFlag("pet.reduceMotion", s.reduceMotion);
    prefs.setInt("petWidthFallback.v1", s.widthPt);
    prefs.setStr("pet.lastScreenKey", s.lastScreenKey);
    prefs.setNum("pet.lastFraction", s.lastFraction);
    prefs.save();
}

inline PersistSnapshot readSnapshot(const Settings& prefs) {
    PersistSnapshot s;
    auto mode = prefs.str("companionMode", "free");
    s.companionMode = (mode == "stay" || mode == "quiet") ? mode : "free";
    s.pinned = prefs.flag("pet.pinned", true);
    s.lockClickThrough = prefs.flag("lockClickThrough", false);
    s.followAllSpaces = prefs.flag("followAllSpaces", true);
    bool legacyExplore = prefs.flag("pet.explore", true);
    s.approachCursor = prefs.root.get("pet.approachCursor") ? prefs.flag("pet.approachCursor", true) : legacyExplore;
    s.seekSill = prefs.root.get("pet.seekSill") ? prefs.flag("pet.seekSill", true) : legacyExplore;
    s.lifeEnabled = prefs.flag("lifeEnabled", true);
    s.strokesEnabled = prefs.flag("strokesEnabled", true);
    s.responsive = prefs.flag("pet.responses", true);
    s.hoverChrome = prefs.flag("pet.hoverChrome", true);
    s.reduceMotion = prefs.flag("pet.reduceMotion", false);
    s.widthPt = prefs.integer("petWidthFallback.v1", 144);
    if (s.widthPt < 108 || s.widthPt > 216) s.widthPt = 144;
    s.lastScreenKey = prefs.str("pet.lastScreenKey");
    s.lastFraction = prefs.num("pet.lastFraction", 0.82);
    if (!std::isfinite(s.lastFraction)) s.lastFraction = 0.82;
    s.lastFraction = std::min(1.0, std::max(0.0, s.lastFraction));
    return s;
}

}  // namespace Product
