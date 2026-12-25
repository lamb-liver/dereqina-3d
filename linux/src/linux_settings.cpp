#include "linux_app.hpp"

void buildMenu(LinuxApp* app) { rebuildMenu(app); }

void showSettings(LinuxApp* app) {
    GtkWidget* win = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_title(GTK_WINDOW(win), "德蕾琪娜 3D 設定");
    gtk_window_set_default_size(GTK_WINDOW(win), 420, 380);
    GtkWidget* notebook = gtk_notebook_new();
    gtk_container_add(GTK_CONTAINER(win), notebook);
    auto page = [&](const char* title) {
        GtkWidget* box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 6);
        gtk_container_set_border_width(GTK_CONTAINER(box), 12);
        gtk_notebook_append_page(GTK_NOTEBOOK(notebook), box, gtk_label_new(title));
        return box;
    };
    auto check = [&](GtkWidget* box, const char* title, bool on, GCallback cb) {
        GtkWidget* b = gtk_check_button_new_with_label(title);
        gtk_toggle_button_set_active(GTK_TOGGLE_BUTTON(b), on);
        g_signal_connect(b, "toggled", cb, app);
        gtk_box_pack_start(GTK_BOX(box), b, FALSE, FALSE, 0);
    };
    GtkWidget* general = page("一般");
    gtk_box_pack_start(GTK_BOX(general), gtk_label_new("快捷鍵預設未指定，可在此設定或清除。"), FALSE, FALSE, 0);
    GtkWidget* passBtn = gtk_button_new_with_label("設定穿透快捷鍵…");
    g_signal_connect(passBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { captureHotkey(static_cast<LinuxApp*>(d), true); }), app);
    gtk_box_pack_start(GTK_BOX(general), passBtn, FALSE, FALSE, 0);
    GtkWidget* hideBtn = gtk_button_new_with_label("設定收起快捷鍵…");
    g_signal_connect(hideBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { captureHotkey(static_cast<LinuxApp*>(d), false); }), app);
    gtk_box_pack_start(GTK_BOX(general), hideBtn, FALSE, FALSE, 0);
    GtkWidget* clearBtn = gtk_button_new_with_label("清除快捷鍵");
    g_signal_connect(clearBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.passHotkey = {};
        app->pet.hideHotkey = {};
        app->pet.savePrefs();
        registerHotkeys(app);
    }), app);
    gtk_box_pack_start(GTK_BOX(general), clearBtn, FALSE, FALSE, 0);
    GtkWidget* replay = gtk_button_new_with_label("重播操作提示");
    g_signal_connect(replay, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.seenIntro = false;
        app->pet.introAt = 0;
        app->pet.maybeShowIntro(app->pet.host->uptime());
    }), app);
    gtk_box_pack_start(GTK_BOX(general), replay, FALSE, FALSE, 0);
    GtkWidget* appear = page("外觀");
    GtkWidget* size = gtk_spin_button_new_with_range(108, 216, 1);
    gtk_spin_button_set_value(GTK_SPIN_BUTTON(size), app->pet.widthPt);
    g_signal_connect(size, "value-changed", G_CALLBACK(+[](GtkSpinButton* s, gpointer d) {
        static_cast<LinuxApp*>(d)->pet.setWidth(gtk_spin_button_get_value_as_int(s));
    }), app);
    gtk_box_pack_start(GTK_BOX(appear), size, FALSE, FALSE, 0);
    check(appear, "浮動工具列", app->pet.hoverChrome, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.hoverChrome = gtk_toggle_button_get_active(b);
        app->pet.savePrefs();
    }));
    check(appear, "減少動態效果", app->pet.reduceMotion, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.reduceMotion = gtk_toggle_button_get_active(b);
        app->pet.queuedAction.reset();
        app->pet.savePrefs();
    }));
    GtkWidget* behavior = page("行為");
    auto lifeNote = Product::lifeAnnotation({app->pet.lifeEnabled, app->pet.lowPower(), app->pet.quiet()});
    check(behavior, "自主動作", app->pet.lifeEnabled, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.lifeEnabled = gtk_toggle_button_get_active(b);
        app->pet.savePrefs();
    }));
    if (!lifeNote.empty()) gtk_box_pack_start(GTK_BOX(behavior), gtk_label_new(lifeNote.c_str()), FALSE, FALSE, 0);
    check(behavior, "靠近游標", app->pet.approachCursor, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.approachCursor = gtk_toggle_button_get_active(b);
        app->pet.exploreEnabled = app->pet.approachCursor || app->pet.seekSill;
        app->pet.savePrefs();
    }));
    check(behavior, "自己找窗沿", app->pet.seekSill, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.seekSill = gtk_toggle_button_get_active(b);
        app->pet.exploreEnabled = app->pet.approachCursor || app->pet.seekSill;
        app->pet.savePrefs();
    }));
    check(behavior, "觸摸分區與輕撫", app->pet.strokesEnabled, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.strokesEnabled = gtk_toggle_button_get_active(b);
        app->pet.savePrefs();
    }));
    check(behavior, "眼神注視", app->pet.responsive, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.responsive = gtk_toggle_button_get_active(b);
        app->pet.savePrefs();
    }));
    check(behavior, "安靜模式", app->pet.mode == CompanionMode::Quiet, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        static_cast<LinuxApp*>(d)->pet.setMode(gtk_toggle_button_get_active(b) ? CompanionMode::Quiet : CompanionMode::Free);
    }));
    GtkWidget* desktop = page("桌面");
    check(desktop, "永遠置頂", app->pet.pinned, G_CALLBACK(+[](GtkToggleButton* b, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        bool want = gtk_toggle_button_get_active(b);
        if (want != app->pet.pinned) app->pet.togglePinned();
        if (app->panel) gtk_window_set_keep_above(GTK_WINDOW(app->panel), app->pet.pinned);
    }));
    GtkWidget* remind = page("提醒");
    GtkWidget* rest = gtk_button_new_with_label("25 分鐘後提醒休息");
    g_signal_connect(rest, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { requestReminder(static_cast<LinuxApp*>(d), "rest", 25); }), app);
    gtk_box_pack_start(GTK_BOX(remind), rest, FALSE, FALSE, 0);
    GtkWidget* water = gtk_button_new_with_label("45 分鐘後提醒喝水");
    g_signal_connect(water, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { requestReminder(static_cast<LinuxApp*>(d), "water", 45); }), app);
    gtk_box_pack_start(GTK_BOX(remind), water, FALSE, FALSE, 0);
    GtkWidget* energyBtn = gtk_button_new_with_label("手動輸入目前電量…");
    g_signal_connect(energyBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { promptManualEnergy(static_cast<LinuxApp*>(d)); }), app);
    gtk_box_pack_start(GTK_BOX(remind), energyBtn, FALSE, FALSE, 0);
    GtkWidget* hoyoBtn = gtk_button_new_with_label(app->pet.hoyolabLinked ? "更改 HoYoLAB 連動…" : "連動 HoYoLAB 即時電量…");
    g_signal_connect(hoyoBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { promptHoYoLAB(static_cast<LinuxApp*>(d)); }), app);
    gtk_box_pack_start(GTK_BOX(remind), hoyoBtn, FALSE, FALSE, 0);
    if (app->pet.hoyolabLinked) {
        GtkWidget* unlinkBtn = gtk_button_new_with_label("解除 HoYoLAB 連動");
        g_signal_connect(unlinkBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { unlinkHoYoLABFromUI(static_cast<LinuxApp*>(d)); }), app);
        gtk_box_pack_start(GTK_BOX(remind), unlinkBtn, FALSE, FALSE, 0);
        gtk_box_pack_start(GTK_BOX(remind), gtk_label_new(("UID " + app->pet.maskedRole() + " · " + zzzServerTitle(app->pet.hoyolabServer)).c_str()), FALSE, FALSE, 0);
        gtk_box_pack_start(GTK_BOX(remind), gtk_label_new(app->pet.hoyolabStatus(false).c_str()), FALSE, FALSE, 0);
    }
    if (!app->pet.reminderStatus().empty()) gtk_box_pack_start(GTK_BOX(remind), gtk_label_new(app->pet.reminderStatus().c_str()), FALSE, FALSE, 0);
    GtkWidget* support = page("支援");
    gtk_box_pack_start(GTK_BOX(support), gtk_label_new(Product::bundledVersionLabel().c_str()), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(support), gtk_label_new("偏好存在本機設定檔。HoYoLAB 憑證存在 Secret Service。"), FALSE, FALSE, 0);
    GtkWidget* packBtn = gtk_button_new_with_label("選擇影格包…");
    g_signal_connect(packBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        GtkWidget* chooser = gtk_file_chooser_dialog_new("選擇影格包資料夾", nullptr, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
                                                         "取消", GTK_RESPONSE_CANCEL, "選擇", GTK_RESPONSE_ACCEPT, nullptr);
        if (gtk_dialog_run(GTK_DIALOG(chooser)) == GTK_RESPONSE_ACCEPT) {
            char* folder = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(chooser));
            if (folder) {
                if (!app->pet.tryExternalPack(folder, findExtras(folder))) {
                    GtkWidget* err = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_ERROR, GTK_BUTTONS_NONE,
                        "%s", Polish::packFallbackMessage(app->pet.packError).c_str());
                    gtk_dialog_add_button(GTK_DIALOG(err), "回到內建素材", GTK_RESPONSE_ACCEPT);
                    gtk_dialog_add_button(GTK_DIALOG(err), "關閉", GTK_RESPONSE_CANCEL);
                    if (gtk_dialog_run(GTK_DIALOG(err)) == GTK_RESPONSE_ACCEPT) app->pet.restoreBuiltinPack();
                    gtk_widget_destroy(err);
                }
                g_free(folder);
            }
        }
        gtk_widget_destroy(chooser);
    }), app);
    gtk_box_pack_start(GTK_BOX(support), packBtn, FALSE, FALSE, 0);
    GtkWidget* builtinBtn = gtk_button_new_with_label("回到內建素材");
    g_signal_connect(builtinBtn, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.restoreBuiltinPack(); }), app);
    gtk_box_pack_start(GTK_BOX(support), builtinBtn, FALSE, FALSE, 0);
    GtkWidget* reset = gtk_button_new_with_label("重設為預設值…");
    g_signal_connect(reset, "clicked", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        GtkWidget* dlg = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_QUESTION, GTK_BUTTONS_OK_CANCEL, "%s", Product::resetConfirmationText().c_str());
        if (gtk_dialog_run(GTK_DIALOG(dlg)) == GTK_RESPONSE_OK) app->pet.resetToDefaults();
        gtk_widget_destroy(dlg);
    }), app);
    gtk_box_pack_start(GTK_BOX(support), reset, FALSE, FALSE, 0);
    gtk_widget_show_all(win);
}
