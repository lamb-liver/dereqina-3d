// Test helper: a top-level X11 window with a chosen WM_CLASS/title, optionally full-screen, that takes focus.
// usage: fakewin CLASS TITLE FULLSCREEN(0|1) X Y W H SECONDS
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
int main(int argc, char** argv) {
    if (argc < 9) { fprintf(stderr, "usage\n"); return 2; }
    Display* d = XOpenDisplay(NULL); if (!d) return 1;
    int s = DefaultScreen(d); Window root = RootWindow(d, s);
    int full = atoi(argv[3]);
    int x = atoi(argv[4]), y = atoi(argv[5]), w = atoi(argv[6]), h = atoi(argv[7]);
    if (full) { x = 0; y = 0; w = DisplayWidth(d, s); h = DisplayHeight(d, s); }
    Window win = XCreateSimpleWindow(d, root, x, y, w, h, 0, 0, 0x3366aa);
    XClassHint ch = {argv[1], argv[1]}; XSetClassHint(d, win, &ch);
    XStoreName(d, win, argv[2]);
    XChangeProperty(d, win, XInternAtom(d, "_NET_WM_NAME", False), XInternAtom(d, "UTF8_STRING", False), 8, PropModeReplace, (unsigned char*)argv[2], strlen(argv[2]));
    long pid = getpid(); XChangeProperty(d, win, XInternAtom(d, "_NET_WM_PID", False), XA_CARDINAL, 32, PropModeReplace, (unsigned char*)&pid, 1);
    if (full) { Atom fs = XInternAtom(d, "_NET_WM_STATE_FULLSCREEN", False); XChangeProperty(d, win, XInternAtom(d, "_NET_WM_STATE", False), XA_ATOM, 32, PropModeReplace, (unsigned char*)&fs, 1); }
    XSizeHints hints; hints.flags = USPosition | USSize; hints.x = x; hints.y = y; hints.width = w; hints.height = h; XSetWMNormalHints(d, win, &hints);
    XMapRaised(d, win); XSync(d, False); usleep(300000);
    XSetInputFocus(d, win, RevertToParent, CurrentTime);
    XEvent e; memset(&e, 0, sizeof e); e.xclient.type = ClientMessage; e.xclient.window = win;
    e.xclient.message_type = XInternAtom(d, "_NET_ACTIVE_WINDOW", False); e.xclient.format = 32; e.xclient.data.l[0] = 1;
    XSendEvent(d, root, False, SubstructureRedirectMask | SubstructureNotifyMask, &e);
    XSync(d, False);
    printf("fakewin 0x%lx %s up\n", win, argv[1]); fflush(stdout);
    usleep((useconds_t)(atof(argv[8]) * 1e6));
    XDestroyWindow(d, win); XCloseDisplay(d); return 0;
}
