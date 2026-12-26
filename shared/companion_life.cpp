#include "companion.hpp"
#include "companion_rng.hpp"
#include "motion.hpp"
#include "rules.hpp"
#include "dialogue_file.hpp"
#include "version.hpp"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <ctime>
#include <random>
#include <sstream>
#include <utility>

bool Companion::prepareDialogueFile() {
    if (!host) return false;
    auto path = std::filesystem::u8path(dialogueFilePath());
    std::error_code error;
    std::filesystem::create_directories(path.parent_path(), error);
    return DialogueFile::prepare(path, dialogue);
}

void Companion::loadDialoguePreferences() {
    dialogue.custom.clear();
    dialogueError = pack.dialogueWarning;
    if (!host) return;
    if (prefs.flag(dialoguePreferenceKey(), false)) return;
    std::string issue;
    DialogueFile::load(dialogue, std::filesystem::u8path(dialogueFilePath()), &issue);
    if (!issue.empty()) dialogueError = issue;
}

void Companion::selectDialogue(bool builtin) {
    prefs.setFlag(dialoguePreferenceKey(), builtin);
    prefs.save();
    dialogue.custom.clear();
    dialogueError = pack.dialogueWarning;
    std::string issue;
    bool valid = !builtin && DialogueFile::load(dialogue, std::filesystem::u8path(dialogueFilePath()), &issue);
    if (!issue.empty()) dialogueError = issue;
    host->showHint(builtin ? "已恢復角色預設台詞，自訂檔仍保留" :
        !valid ? (issue.empty() ? "缺少 dialogue.txt" : issue) + "，已回到角色預設" :
        dialogue.custom.empty() ? "尚未填寫自訂台詞" : "已載入自訂台詞", "info", 5, false, 1);
}

Companion::LocalClock Companion::localClock() const {
    if (fakeClock) return *fakeClock;
    std::time_t t = host ? std::time_t(host->unixNow()) : std::time(nullptr);
    std::tm tm{};
#ifdef _WIN32
    localtime_s(&tm, &t);
#else
    localtime_r(&t, &tm);
#endif
    return {tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday, tm.tm_hour, tm.tm_min};
}

int Companion::localHour() const { return localClock().hour; }

int Companion::localMinute() const { return localClock().minute; }

std::string Companion::localDayKey() const {
    auto clock = localClock();
    char day[32];
    std::snprintf(day, sizeof day, "%04d-%02d-%02d", clock.year, clock.month, clock.day);
    return day;
}

bool Companion::reminderHoldsSpeech() const {
    return Rules::reminderHoldsSpeech(reminderDue, !reminderBanner.empty());
}

bool Companion::maybeMorningGreet(double now) {
    if (reminderHoldsSpeech() || !interactive() || refuge) return false;
    auto clock = localClock();
    auto day = localDayKey();
    if (!Rules::morningGreetDue(clock.hour, clock.minute, day, lastMorning)) return false;
    // Keep the day unmarked until the line actually appears, so cooldown
    // or a missing bubble can retry later the same morning.
    if (!speak("morning")) return false;
    lastMorning = day;
    savePrefs();
    previousLife = "greeting";
    life.remember("greeting");
    if (state == PetState::Idle && !seat && canAutonomous())
        enterState(PetState::Action, "greeting", now);
    return true;
}

bool Companion::speak(const std::string& event, const std::string& notice, bool full) {
    if (!host || !interactive() || refuge) return false;
    const double now = host->uptime();
    if (!quiet() && !passThrough() && !menuOpen) {
        // Dialogue must not consume the motion scheduler's random sequence.
        static thread_local std::mt19937 choices{std::random_device{}()};
        auto line = dialogue.candidate(event, localHour(), now, choices());
        if (!line.empty() && host->showDialogue(notice.empty() ? line : notice + " · " + line, !notice.empty(), false)) {
            emoteGlyph.clear();
            dialogue.shown(line, now);
            return true;
        }
    }
    if (!notice.empty()) host->showHint(notice, full ? "battery" : "info", 6, full, 1);
    return false;
}

void Companion::speakHeld(double now) {
    auto event = grabSpeech.holdEvent(now);
    if (!event.empty()) speak(event);
}

std::string Companion::nextLifeAction() {
    int hour = localHour();
    if (maybeMorningGreet(host ? host->uptime() : 0)) return "greeting";
    std::string pick = life.pick(companionRnd(0, 1), hour, social.contacts, pack.stretchEnabled(), pack.hasPoses, social.away,
                                 pack.hasClip("tilt"), pack.hasClip("twirl"));
    if ((pick == "tilt" && !pack.hasClip("tilt")) || (pick == "twirl" && !pack.hasClip("twirl"))) pick = "look";
    previousLife = pick;
    return pick;
}

void Companion::checkReminders(double now) {
    if (!reminderBanner.empty() && now >= reminderBannerUntil) reminderBanner.clear();
    if (reminderKind.empty() || !host) return;
    double overdue = host->unixNow() - reminderFireAt;
    if (overdue < 0) return;
    bool blocked = !interactive() || refuge.has_value() || (shielded && *shielded);
    auto policy = Polish::missedReminderPolicy(reminderKind, overdue, blocked, reminderDelivered);
    if (policy == Polish::MissedReminder::Hold) {
        reminderDue = true;
        reminderBanner = reminderKind == "rest" ? "休息提醒已到" : reminderKind == "water" ? "喝水提醒已到" : "電量提醒已到";
        return;
    }
    if (policy == Polish::MissedReminder::SkipStale) {
        reminderKind.clear();
        reminderFireAt = 0;
        reminderDue = false;
        reminderDelivered = false;
        savePrefs();
        return;
    }
    if (policy == Polish::MissedReminder::RefreshEnergyFirst) {
        if (hoyolabLinked) refreshHoYoLAB(true);
        auto freshness = energyFreshness();
        if (!energy || !Polish::mayAnnounceFull(*energy, host->unixNow(), freshness, energyAnnouncedFull)) {
            reminderDue = true;
            reminderBanner = "電量提醒待確認 · " + energyFreshnessLine();
            return;
        }
    }
    std::string kind = reminderKind;
    reminderDelivered = true;
    reminderDue = true;
    reminderKind.clear();
    reminderFireAt = 0;
    savePrefs();
    reminderBanner = kind == "rest" ? "該起來休息一下囉" : kind == "water" ? "記得補充水分" : "絕區零電量已回滿（240/240）";
    reminderBannerUntil = now + 60;
    if (state == PetState::Idle && !seat && canClick())
        enterState(PetState::Action, kind == "zzzBattery" ? "greeting" : "look", now);
    speak(kind, reminderBanner, kind == "zzzBattery");
    emoteGlyph.clear();
    reminderDue = false;
}

bool Companion::remind(const std::string& kind, double minutes, bool confirmedReplace) {
    if (!reminderKind.empty() && !confirmedReplace) {
        pendingReminderKind = kind;
        pendingReminderMinutes = minutes;
        return false;
    }
    reminderKind = kind;
    reminderFireAt = host->unixNow() + std::max(1.0, minutes * 60);
    reminderDue = false;
    reminderDelivered = false;
    pendingReminderKind.clear();
    savePrefs();
    respond(kind == "rest" ? "coffee" : kind == "water" ? "drop" : "battery");
    return true;
}

void Companion::cancelReminder() {
    reminderKind.clear();
    reminderFireAt = 0;
    reminderBanner.clear();
    reminderDue = false;
    reminderDelivered = false;
    pendingReminderKind.clear();
    savePrefs();
}

std::string Companion::reminderStatus() const {
    if (reminderDue && !reminderBanner.empty()) return reminderBanner;
    if (reminderKind.empty() || !host) return "";
    int left = std::max(0, int(std::ceil((reminderFireAt - host->unixNow()) / 60.0)));
    return Polish::reminderTitle(reminderKind) + " · 約 " + std::to_string(std::max(1, left)) + " 分後";
}

Polish::ManualEnergyCheck Companion::previewManualEnergy(const std::string& text, bool cancelled) const {
    return Polish::validateManualEnergy(text, cancelled);
}

bool Companion::applyManualEnergy(const std::string& text) {
    auto check = Polish::validateManualEnergy(text, false);
    if (!check.ok) return false;
    return remind("zzzBattery", check.minutesToFull, true);
}
