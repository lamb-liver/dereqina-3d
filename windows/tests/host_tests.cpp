#include "../src/win_decide.hpp"

static bool winDecideTests() {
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
