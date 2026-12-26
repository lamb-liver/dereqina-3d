#include "linux_app.hpp"

int main(int argc, char** argv) {
    std::string packOverride, extrasOverride;
    bool selfTest = false, checkMasks = false;
    double quitAfter = 0;
    std::string verify;
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        if (a == "--self-test") selfTest = true;
        else if (a == "--check-masks") checkMasks = true;
        else if (a == "--version") { std::printf("dereqina-pet %s (Linux)\n", DEREQINA_VERSION); return 0; }
        else if (a == "--pack" && i + 1 < argc) packOverride = argv[++i];
        else if (a == "--extras" && i + 1 < argc) extrasOverride = argv[++i];
        else if (a == "--quit-after" && i + 1 < argc) quitAfter = std::atof(argv[++i]);
        else if (a == "--verify" && i + 1 < argc) verify = argv[++i];
        else if (a == "--verify-seconds" && i + 1 < argc) ++i;
    }
    std::string pack = findPack(packOverride);
    std::string extras = extrasOverride.empty() ? findExtras(pack) : extrasOverride;
    if (selfTest || checkMasks) {
        Companion pet;
        if (!pet.loadPack(pack, extras)) {
            std::fprintf(stderr, "ERROR: %s\n", pet.pack.error.c_str());
            return 1;
        }
        std::string report = pet.selfTest();
        if (report.rfind("ERROR:", 0) == 0) { std::fputs(report.c_str(), stderr); return 1; }
        std::fputs(report.c_str(), stdout);
        return 0;
    }

    gdk_set_allowed_backends("x11");
    g_set_application_name(DEREQINA_PRODUCT);
    gtk_init(&argc, &argv);
    curl_global_init(CURL_GLOBAL_DEFAULT);

    std::string lockPath = std::string(getenv("XDG_RUNTIME_DIR") ? getenv("XDG_RUNTIME_DIR") : "/tmp") + "/dereqina-pet.lock";
    int lockfd = open(lockPath.c_str(), O_CREAT | O_RDWR, 0644);
    if (lockfd >= 0 && flock(lockfd, LOCK_EX | LOCK_NB) != 0) {
        notifyRunningInstance();
        return 0;
    }

    LinuxApp app;
    LinuxHost host;
    host.app = &app;
    app.host = &host;
    app.pet.host = &host;
    app.dpy = gdk_x11_get_default_xdisplay();
    app.rootH = DisplayHeight(app.dpy, DefaultScreen(app.dpy));
    app.scan.init(app.dpy);
    app.quitAfter = quitAfter;
    app.start = mono();
    if (!verify.empty()) app.audit = std::fopen(verify.c_str(), "w");

    if (!app.pet.loadPack(pack, extras)) {
        std::fprintf(stderr, "ERROR: %s\n", app.pet.pack.error.c_str());
        return 1;
    }
    app.pet.platform = Safety::Platform::Linux;
    app.pet.loadPrefs(configDir() + "/settings.json");
    app.pet.loadDialoguePreferences();
    if (app.pet.packFallbackNotice) {
        GtkWidget* err = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_WARNING, GTK_BUTTONS_NONE,
            "%s", Polish::packFallbackMessage(app.pet.packError).c_str());
        gtk_dialog_add_button(GTK_DIALOG(err), "回到內建素材", GTK_RESPONSE_ACCEPT);
        gtk_dialog_run(GTK_DIALOG(err));
        gtk_widget_destroy(err);
        app.pet.restoreBuiltinPack();
    }
    app.pet.start(mono());

    app.panel = makePopup("桌寵", int(app.pet.panelW()), int(app.pet.panelH()));
    gtk_widget_add_events(app.panel, GDK_BUTTON_PRESS_MASK | GDK_BUTTON_RELEASE_MASK | GDK_POINTER_MOTION_MASK);
    g_signal_connect(app.panel, "draw", G_CALLBACK(onDraw), &app);
    g_signal_connect(app.panel, "button-press-event", G_CALLBACK(onButton), &app);
    g_signal_connect(app.panel, "button-release-event", G_CALLBACK(onButton), &app);
    g_signal_connect(app.panel, "motion-notify-event", G_CALLBACK(onMotion), &app);
    gtk_widget_show(app.panel);
    host.place(app.pet.position);

    app.hover = makePopup("桌寵工具列", Product::kHoverBarWidth, Product::kHoverBarHeight);
    gtk_widget_add_events(app.hover, GDK_BUTTON_PRESS_MASK | GDK_BUTTON_RELEASE_MASK);
    g_signal_connect(app.hover, "draw", G_CALLBACK(onHoverDraw), &app);
    g_signal_connect(app.hover, "button-press-event", G_CALLBACK(onHoverButton), &app);
    g_signal_connect(app.hover, "button-release-event", G_CALLBACK(onHoverButton), &app);

    app.hint = makePopup("桌寵提示", 240, 30);
    gtk_widget_set_sensitive(app.hint, FALSE);
    g_signal_connect(app.hint, "draw", G_CALLBACK(onHintDraw), &app);

    app.tray = gtk_status_icon_new();
    gtk_status_icon_set_visible(app.tray, TRUE);
    buildMenu(&app);
    g_signal_connect(app.tray, "popup-menu", G_CALLBACK(+[](GtkStatusIcon*, guint button, guint time, gpointer data) {
        auto* app = static_cast<LinuxApp*>(data);
        rebuildMenu(app);
        gtk_menu_popup(GTK_MENU(app->menu), nullptr, nullptr, gtk_status_icon_position_menu, app->tray, button, time);
    }), &app);
    g_signal_connect(app.tray, "activate", G_CALLBACK(+[](GtkStatusIcon*, gpointer data) {
        auto* app = static_cast<LinuxApp*>(data);
        rebuildMenu(app);
        gtk_menu_popup(GTK_MENU(app->menu), nullptr, nullptr, gtk_status_icon_position_menu, app->tray, 0, gtk_get_current_event_time());
    }), &app);

    gdk_window_add_filter(nullptr, hotkeyFilter, &app);
    registerHotkeys(&app);
    if (app.pet.hotkeyUpgradeNotice || !app.hotkeyError.empty()) {
        std::string msg = app.pet.hotkeyUpgradeNotice
            ? "先前的預設快捷鍵可能與系統衝突，已改為未註冊。請從系統匣選單重新指定。"
            : app.hotkeyError;
        host.showHint(msg, "info", 6, false, 1);
        app.pet.hotkeyUpgradeNotice = false;
    }

    unlink(recoverSocketPath().c_str());
    app.recoverFd = socket(AF_UNIX, SOCK_DGRAM, 0);
    if (app.recoverFd >= 0) {
        sockaddr_un addr{};
        addr.sun_family = AF_UNIX;
        std::snprintf(addr.sun_path, sizeof addr.sun_path, "%s", recoverSocketPath().c_str());
        if (bind(app.recoverFd, reinterpret_cast<sockaddr*>(&addr), sizeof addr) == 0) {
            GIOChannel* ch = g_io_channel_unix_new(app.recoverFd);
            g_io_add_watch(ch, G_IO_IN, onRecoverIO, &app);
            g_io_channel_unref(ch);
        }
    }

    app.pet.refreshActivity();
    app.tickId = g_timeout_add(33, onTick, &app);
    app.scanId = g_timeout_add(1000, onScan, &app);
    gtk_main();
    if (app.tickId) g_source_remove(app.tickId);
    if (app.scanId) g_source_remove(app.scanId);
    ungrabHotkeys(&app);
    gdk_window_remove_filter(nullptr, hotkeyFilter, &app);
    if (app.hover) gtk_widget_hide(app.hover);
    if (app.hint) gtk_widget_hide(app.hint);
    if (app.panel) gtk_widget_hide(app.panel);
    if (app.tray) gtk_status_icon_set_visible(app.tray, FALSE);
    if (app.recoverFd >= 0) {
        close(app.recoverFd);
        app.recoverFd = -1;
    }
    unlink(recoverSocketPath().c_str());
    app.pet.savePrefs();
    if (app.audit) std::fclose(app.audit);
    if (lockfd >= 0) close(lockfd);
    return 0;
}
