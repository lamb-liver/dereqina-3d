#include "linux_app.hpp"

int gGrabErrors = 0;
int grabErrorHandler(Display*, XErrorEvent*) {
    gGrabErrors += 1;
    return 0;
}

unsigned linuxModsFromState(unsigned state) {
    unsigned mods = 0;
    if (state & Mod1Mask) mods |= Safety::LinuxAlt;
    if (state & Mod4Mask) mods |= Safety::LinuxSuper;
    if (state & ShiftMask) mods |= Safety::LinuxShift;
    if (state & ControlMask) mods |= Safety::LinuxControl;
    return mods;
}

unsigned xMods(unsigned mods) {
    unsigned out = 0;
    if (mods & Safety::LinuxAlt) out |= Mod1Mask;
    if (mods & Safety::LinuxSuper) out |= Mod4Mask;
    if (mods & Safety::LinuxShift) out |= ShiftMask;
    if (mods & Safety::LinuxControl) out |= ControlMask;
    return out;
}

void ungrabHotkeys(LinuxApp* app) {
    if (!app->dpy) return;
    Window root = DefaultRootWindow(app->dpy);
    unsigned extras[] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};
    auto drop = [&](const Safety::HotkeyChord& chord) {
        if (!chord.assigned || !chord.key) return;
        KeySym sym = chord.key;
        int code = XKeysymToKeycode(app->dpy, sym);
        if (!code) return;
        unsigned base = xMods(chord.modifiers);
        for (auto extra : extras) XUngrabKey(app->dpy, code, base | extra, root);
    };
    drop(app->pet.passHotkey);
    drop(app->pet.hideHotkey);
    app->passHotkeyLive = false;
    app->hideHotkeyLive = false;
}

bool grabOne(LinuxApp* app, const Safety::HotkeyChord& chord, std::string& error) {
    if (!chord.assigned || !chord.key) return false;
    if (Safety::conflictsWithSystem(Safety::Platform::Linux, chord.key, chord.modifiers)) {
        error = "這個組合與系統快捷鍵衝突，未註冊。";
        return false;
    }
    int code = XKeysymToKeycode(app->dpy, chord.key);
    if (!code) {
        error = "無法辨識這個按鍵。";
        return false;
    }
    Window root = DefaultRootWindow(app->dpy);
    unsigned extras[] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};
    XSync(app->dpy, False);
    gGrabErrors = 0;
    auto old = XSetErrorHandler(grabErrorHandler);
    unsigned base = xMods(chord.modifiers);
    for (auto extra : extras) XGrabKey(app->dpy, code, base | extra, root, True, GrabModeAsync, GrabModeAsync);
    XSync(app->dpy, False);
    XSetErrorHandler(old);
    if (gGrabErrors) {
        error = "快捷鍵註冊失敗，可能已被其他程式占用。";
        unsigned extras2[] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};
        for (auto extra : extras2) XUngrabKey(app->dpy, code, base | extra, root);
        return false;
    }
    error.clear();
    return true;
}

void registerHotkeys(LinuxApp* app) {
    ungrabHotkeys(app);
    std::string passErr, hideErr;
    bool passOK = grabOne(app, app->pet.passHotkey, passErr);
    bool hideOK = grabOne(app, app->pet.hideHotkey, hideErr);
    app->passHotkeyLive = passOK;
    app->hideHotkeyLive = hideOK;
    app->pet.applyHotkeyRegistration(passOK, hideOK, passErr, hideErr);
    app->hotkeyError.clear();
    if (app->pet.passHotkey.assigned && !passOK) app->hotkeyError += "穿透快捷鍵：" + passErr + " ";
    if (app->pet.hideHotkey.assigned && !hideOK) app->hotkeyError += "收起快捷鍵：" + hideErr;
}

GdkFilterReturn hotkeyFilter(GdkXEvent* xevent, GdkEvent*, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    XEvent* e = static_cast<XEvent*>(xevent);
    if (e->type == KeyPress) {
        KeySym ks = XLookupKeysym(&e->xkey, 0);
        unsigned mods = linuxModsFromState(e->xkey.state);
        unsigned key = unsigned(ks);
        if (ks >= XK_a && ks <= XK_z) key = unsigned(ks - 32);
        if (app->passHotkeyLive && app->pet.passHotkey.assigned && key == Safety::asciiUpper(app->pet.passHotkey.key) &&
            mods == app->pet.passHotkey.modifiers)
            app->pet.togglePass();
        if (app->hideHotkeyLive && app->pet.hideHotkey.assigned && key == Safety::asciiUpper(app->pet.hideHotkey.key) &&
            mods == app->pet.hideHotkey.modifiers)
            app->pet.toggleHide();
    }
    return GDK_FILTER_CONTINUE;
}

void showRecovery(LinuxApp* app) {
    std::string text = app->pet.recoverySummary();
    if (!app->hotkeyError.empty()) text += "\n" + app->hotkeyError;
    GtkWidget* dlg = gtk_dialog_new_with_buttons("德蕾琪娜 3D · 恢復控制", nullptr, GTK_DIALOG_MODAL,
                                                 "顯示角色", 1, "恢復互動", 2, "查看生效規則", 3, "結束", 4, "關閉", 5, nullptr);
    GtkWidget* label = gtk_label_new(text.c_str());
    gtk_label_set_line_wrap(GTK_LABEL(label), TRUE);
    gtk_container_add(GTK_CONTAINER(gtk_dialog_get_content_area(GTK_DIALOG(dlg))), label);
    gtk_widget_show_all(dlg);
    int resp = gtk_dialog_run(GTK_DIALOG(dlg));
    gtk_widget_destroy(dlg);
    if (resp == 1 && !app->pet.recoverShowCharacter()) showRecovery(app);
    else if (resp == 2 && !app->pet.recoverInteraction()) showRecovery(app);
    else if (resp == 3) {
        GtkWidget* rules = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_INFO, GTK_BUTTONS_OK, "%s", app->pet.recoverySummary().c_str());
        gtk_dialog_run(GTK_DIALOG(rules));
        gtk_widget_destroy(rules);
    } else if (resp == 4) gtk_main_quit();
}

gboolean onRecoverIO(GIOChannel*, GIOCondition, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    if (app->recoverFd >= 0) {
        char buf[32];
        while (recv(app->recoverFd, buf, sizeof buf, MSG_DONTWAIT) > 0) {}
    }
    showRecovery(app);
    return TRUE;
}

std::string recoverSocketPath() {
    return std::string(getenv("XDG_RUNTIME_DIR") ? getenv("XDG_RUNTIME_DIR") : "/tmp") + "/dereqina-pet.recover";
}

void notifyRunningInstance() {
    int fd = socket(AF_UNIX, SOCK_DGRAM, 0);
    if (fd < 0) return;
    sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    std::string path = recoverSocketPath();
    std::snprintf(addr.sun_path, sizeof addr.sun_path, "%s", path.c_str());
    sendto(fd, "recover", 7, 0, reinterpret_cast<sockaddr*>(&addr), sizeof addr);
    close(fd);
}

struct HotkeyCapture { LinuxApp* app; bool pass; bool done = false; };

gboolean onCaptureKey(GtkWidget* w, GdkEventKey* e, gpointer data) {
    auto* cap = static_cast<HotkeyCapture*>(data);
    if (e->keyval == GDK_KEY_Escape) { gtk_dialog_response(GTK_DIALOG(w), GTK_RESPONSE_CANCEL); return TRUE; }
    guint key = e->keyval;
    if (key >= GDK_KEY_a && key <= GDK_KEY_z) key -= 32;
    if (key < 32 || key > 126) return TRUE;
    unsigned mods = 0;
    if (e->state & GDK_MOD1_MASK) mods |= Safety::LinuxAlt;
    if (e->state & GDK_MOD4_MASK) mods |= Safety::LinuxSuper;
    if (e->state & GDK_SHIFT_MASK) mods |= Safety::LinuxShift;
    if (e->state & GDK_CONTROL_MASK) mods |= Safety::LinuxControl;
    if (!mods) return TRUE;
    Safety::HotkeyChord chord{true, unsigned(key), mods, false, Safety::conflictsWithSystem(Safety::Platform::Linux, key, mods),
                              Safety::linuxLabel(key, mods)};
    if (cap->pass) cap->app->pet.passHotkey = chord;
    else cap->app->pet.hideHotkey = chord;
    cap->done = true;
    gtk_dialog_response(GTK_DIALOG(w), GTK_RESPONSE_OK);
    return TRUE;
}

bool captureHotkey(LinuxApp* app, bool pass) {
    GtkWidget* dlg = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_INFO, GTK_BUTTONS_CANCEL,
                                            "請按下新的快捷鍵（需包含修飾鍵），或取消。");
    gtk_widget_add_events(dlg, GDK_KEY_PRESS_MASK);
    HotkeyCapture cap{app, pass, false};
    g_signal_connect(dlg, "key-press-event", G_CALLBACK(onCaptureKey), &cap);
    gtk_dialog_run(GTK_DIALOG(dlg));
    gtk_widget_destroy(dlg);
    if (!cap.done) return false;
    cap.app->pet.savePrefs();
    registerHotkeys(cap.app);
    if (!cap.app->hotkeyError.empty()) {
        GtkWidget* err = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_WARNING, GTK_BUTTONS_OK, "%s", cap.app->hotkeyError.c_str());
        gtk_dialog_run(GTK_DIALOG(err));
        gtk_widget_destroy(err);
    }
    return true;
}
