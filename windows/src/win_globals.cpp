#include "win_app.hpp"

WinApp* gApp = nullptr;
int fullPresents = 0, movePresents = 0, skipPresents = 0, trayModifies = 0;
int resGdi0 = -1, resUser0 = -1, resHandle0 = -1;
int trayAdds = 0, hintTextPx = -1;
int lastTray = -1;
int frameExtended = 0, frameRect = 0;
std::wstring lastTip;
UINT wmTaskbarCreated = 0;
