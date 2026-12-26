#include "../src/win_decide.hpp"
#include "../../shared/shield.hpp"
#include "../../shared/product.hpp"
#include "../../shared/safety.hpp"

static bool desktopAndHoverTests() {
    using GameShield::Destination;
    const std::vector<Rect> screens{{0,0,1920,1080}, {1920,0,1920,1080}};
    auto route = [&](const wchar_t* cls, int width, bool game) {
        std::vector<ActivityWindow> windows;
        if (!desktopBackgroundClass(cls))
            windows.push_back({42, {0,0,double(width),1080}, true, game, 1, true, 0});
        return GameShield::destination(42, game, windows, screens, {true,true}, 0);
    };
    if (!(route(L"Progman",3840,false) == Destination::normal()) ||
        !(route(L"WorkerW",3840,false) == Destination::normal()) ||
        !(route(L"CabinetWClass",1920,false) == Destination::rest(1)) ||
        !(route(L"GameWindow",3840,true) == Destination::hidden())) return false;

    Product::HoverMachine bar;
    auto hover = [&](double now, bool nearPet, bool onBar, bool passing) {
        auto overlay = Safety::resolveOverlay(passing,false,false,false,true,true,false,false);
        return Product::updateHover(bar, {now,overlay.showHoverBar,nearPet,onBar,false}) &&
               !overlay.hoverIgnoresMouse;
    };
    if (hover(0,true,false,false) || !hover(0.4,true,false,false) ||
        !hover(0.5,false,true,false) || !keepHoverPosition(true,true,false)) return false;
    Product::hoverPress(bar,0);
    if (!keepHoverPosition(true,false,true) || !hover(0.6,false,true,false) ||
        Product::hoverRelease(bar,0,true) != 0) return false;
    return !keepHoverPosition(true,false,false) && !hover(0.7,false,true,true);
}

static bool winDecideTests() {
    if (!desktopAndHoverTests()) return false;
    if (presentKind(true, true, true, true) != PresentKind::Skip) return false;
    if (presentKind(true, true, false, true) != PresentKind::Move) return false;
    if (presentKind(true, false, false, true) != PresentKind::Full) return false;
    if (presentKind(false, true, true, true) != PresentKind::Full) return false;
    if (presentKind(true, true, false, false) != PresentKind::Full) return false;
    if (hintWidthPx(0, 12) != 180 || hintWidthPx(200, 30) != 248 || hintWidthPx(800, 12) != 640) return false;
    if (hintDurationSec(2) != 2 || hintDurationSec(0) != 6 || hintDurationSec(0.2) != 6) return false;
    if (hintDurationSec(0.21) != 0.21) return false;
    if (desktopYUp(0, 1080, 100) != 980 || desktopYDown(0, 1080, 980) != 100) return false;
    if (desktopYUp(-200, 1080, 10) != 870) return false;
    if (!frameUsable(12, 12) || frameUsable(11, 40) || frameUsable(40, 11)) return false;
    if (!trayUnchanged(2, 2, true) || trayUnchanged(2, 3, true) || trayUnchanged(2, 2, false)) return false;
    return true;
}

#define DEREQINA_HOST_TEST_HOOK winDecideTests
#include "../../linux/tests/host_tests.cpp"
