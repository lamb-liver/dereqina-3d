#include "companion.hpp"
#include "motion.hpp"
#include "rules.hpp"
#include "version.hpp"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <ctime>
#include <random>
#include <sstream>
#include <utility>

#include "companion_rng.hpp"

double Companion::visibleAlpha(Pt local) const {
    if (!shown || position.w <= 0 || position.h <= 0) return 0;
    double x = local.x / position.w, y = local.y / position.h;
    if (x < 0 || y < 0 || x >= 1 || y >= 1) return 0;
    SpriteXform xf = spriteXform();
    if (!xf.identity()) {
        double ox = x, oy = y;
        inverseSprite(x, y, xf, ox, oy);
        x = ox;
        y = oy;
        if (x < 0 || y < 0 || x >= 1 || y >= 1) return 0;
    }
    double current = shown->alpha(shownIndex, x, y, shownFlip) * (prevShown && crossfade < 0.99 ? crossfade : 1);
    if (prevShown && crossfade < 0.99) current += prevShown->alpha(prevIndex, x, y, prevFlip) * (1 - crossfade);
    return current;
}

SpriteXform Companion::spriteXform() const {
    SpriteXform xf;
    xf.scaleX = squash.scaleX;
    xf.scaleY = squash.scaleY;
    xf.tiltDeg = dragTilt;
    if (pack.externalGrab && sway.grip && position.h > 0 && position.w > 0) {
        xf.grip = sway.grip;
        xf.aspect = position.w / position.h;
    }
    xf.pivotX = 0.5;
    xf.pivotY = seat ? pack.manifest.seatYFrac : pack.manifest.footYFrac;
    return xf;
}

bool Companion::titlebarBlocksHit(Pt cursor) const {
    if (!seat) return false;
    auto insets = Safety::titlebarInsets(platform);
    return Safety::titlebarStripHit(cursor.x, cursor.y, trackedWindow, insets, true);
}

bool Companion::hitTest(Pt cursor) const {
    if (!interactive() || passThrough()) return false;
    if (titlebarBlocksHit(cursor)) return false;
    if (!position.contains(cursor.x, cursor.y)) return false;
    return visibleAlpha({cursor.x - position.x, cursor.y - position.y}) * 255 > pack.manifest.alphaThreshold;
}

void Companion::render(Canvas& canvas) {
#ifdef _WIN32
    canvas.resize(int(std::lround(panelW())), int(std::lround(panelH())));
#else
    canvas.resize(int(std::lround(panelW() * screen.scale)), int(std::lround(panelH() * screen.scale)));
#endif
    canvas.clear();
    double clearance = std::max(0.0, position.y - floorOrigin(screen.visible));
    ShadowPose shadow = contactShadowPose(clearance, panelH(), std::abs(walkSpeed), squash.scaleY, seat.has_value());
    if (dragged) shadow.alpha *= std::max(0.0, 1 - clearance / 36.0) / std::max(0.05, 1 - clampd(clearance / std::max(40.0, panelH() * 0.65), 0, 1));
    double yFrac = seat ? pack.manifest.seatYFrac : pack.manifest.footYFrac;
    if (sillGuide || insideShelf) drawSillGuide(canvas, yFrac, sillGuide.has_value());
    drawContactShadow(canvas, yFrac, shadow.alpha, shadow.width, shadow.height);
    SpriteXform xf = spriteXform();
    if (prevShown && crossfade < 0.99 && prevIndex < int(prevShown->images.size()))
        canvas.blitSprite(prevShown->images[prevIndex], prevFlip, 1 - crossfade, false, xf);
    if (shown && shownIndex < int(shown->images.size()))
        canvas.blitSprite(shown->images[shownIndex], shownFlip, prevShown && crossfade < 0.99 ? crossfade : 1,
                          prevShown && crossfade < 0.99, xf);
    if (!emoteGlyph.empty())
        drawEmoteBadge(canvas, emoteGlyph, emoteAge, emoteDuration, emoteX, emoteY, emoteDrift, batteryFrac);
}

std::string Companion::activityName() const {
    if (!interactive()) return statusTitle();
    if (dragged) return "拖曳中";
    switch (state) {
    case PetState::Rising: return "正在起身";
    case PetState::Hopping: return "跳上窗沿";
    case PetState::Falling: return "下落中";
    case PetState::Landing: return "落地緩衝";
    case PetState::SitDown: return "正在坐下";
    case PetState::Perched:
        if (activeClipID == "swing") return "晃腿看風景";
        if (activeClipID == "seatpat") return "坐著回應";
        if (activeClipID == "seattilt") return "坐著歪頭";
        return insideShelf ? "靠窗內側坐著" : "坐在窗沿";
    case PetState::StartWalk:
    case PetState::Walk: return visit ? "去窗邊坐坐" : "散步中";
    case PetState::StopWalk: return "正在收步";
    case PetState::Action: return "互動";
    case PetState::Idle:
        if (shown && (shown->spec.id == "gaze" || shown->spec.id == "breath")) return "看著游標";
        if (social.stage == 2) return "午休中";
        return statusTitle();
    }
    return statusTitle();
}

std::string Companion::statusTitle() const {
    if (snoozeUntil) return "已收起";
    if (refuge) return "副螢幕休息";
    if (shielded && *shielded) return "遊戲避讓中";
    if (seat) return "坐在窗沿";
    if (mode == CompanionMode::Stay) return "原地陪伴";
    if (mode == CompanionMode::Quiet) return "安靜陪伴";
    return "自由活動";
}

int Companion::trayIndicator() const {
    if (interactive() && passThrough()) return 1;
    if (!reminderKind.empty()) return 2;
    if (hoyolabLinked && energy) {
        auto live = energy->live(host ? host->unixNow() : 0);
        if (live.current >= live.max) return 3;
    }
    return 0;
}
