// Test helper: warp the pointer to X,Y and print which top-level window receives input there.
#include <X11/Xlib.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
int main(int argc, char** argv) {
    if (argc < 3) return 2;
    Display* d = XOpenDisplay(NULL); if (!d) return 1;
    Window root = DefaultRootWindow(d);
    XWarpPointer(d, None, root, 0, 0, 0, 0, atoi(argv[1]), atoi(argv[2])); XSync(d, False);
    // Pass-through is polled on the 33 ms tick, so wait a couple of frames
    // before asking which window owns the pointer.
    usleep(90000);
    Window r, child; int rx, ry, wx, wy; unsigned int m;
    XQueryPointer(d, root, &r, &child, &rx, &ry, &wx, &wy, &m);
    printf("0x%lx\n", child); XCloseDisplay(d); return 0;
}
