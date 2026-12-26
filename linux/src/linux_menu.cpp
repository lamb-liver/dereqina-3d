#include "linux_app.hpp"

void registerHotkeys(LinuxApp* app);
bool captureHotkey(LinuxApp* app, bool pass);

void addItem(GtkWidget* menu, const char* title, GCallback cb, gpointer data) {
    GtkWidget* it = gtk_menu_item_new_with_label(title);
    g_signal_connect(it, "activate", cb, data);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), it);
}

Product::StatusInput linuxStatus(LinuxApp* app) {
    Product::StatusInput in;
    in.modeTitle = app->pet.mode == CompanionMode::Stay ? "原地陪伴" : app->pet.mode == CompanionMode::Quiet ? "安靜陪伴" : "自由活動";
    in.screenName = app->pet.screen.name.empty() ? "主螢幕" : app->pet.screen.name;
    in.hiddenManual = app->pet.snoozeUntil.has_value();
    if (app->pet.snoozeUntil && app->pet.host) {
        double left = *app->pet.snoozeUntil - app->pet.host->unixNow();
        if (left < 86400 * 30) in.hideMinutesLeft = std::max(1, int(std::ceil(left / 60.0)));
    }
    in.hiddenByAvoidance = (app->pet.shielded && *app->pet.shielded) && !app->pet.snoozeUntil;
    in.passManual = app->pet.lockClickThrough;
    in.passTimed = app->pet.temporaryUntil.has_value();
    in.quietMode = app->pet.mode == CompanionMode::Quiet;
    in.originalScreenMissing = app->pet.originalScreenMissing;
    in.onMainAfterFallback = app->pet.originalScreenMissing;
    in.perched = app->pet.seat.has_value();
    in.stayOnSill = app->pet.stayOnSill;
    if (app->pet.queuedAction) in.queuedAction = *app->pet.queuedAction;
    return in;
}

void addDisabled(GtkWidget* menu, const std::string& title) {
    GtkWidget* it = gtk_menu_item_new_with_label(title.c_str());
    gtk_widget_set_sensitive(it, FALSE);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), it);
}

void rebuildMenu(LinuxApp* app) {
    if (app->menu) gtk_widget_destroy(app->menu);
    app->menu = gtk_menu_new();
    auto status = linuxStatus(app);
    addDisabled(app->menu, Product::statusSummary(status));
    std::string recovery = Product::recoveryAction(status);
    std::string hideTitle = Product::hideShowTitle(status.hiddenManual);
    if (recovery != hideTitle) {
        if (recovery == "恢復互動") addItem(app->menu, "恢復互動", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.recoverInteraction(); }), app);
        else if (recovery == "查看生效規則…" || recovery == "編輯此規則…")
            addItem(app->menu, recovery.c_str(), G_CALLBACK(+[](GtkWidget*, gpointer d) {
                auto* app = static_cast<LinuxApp*>(d);
                GtkWidget* dlg = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_INFO, GTK_BUTTONS_OK, "%s", app->pet.recoverySummary().c_str());
                gtk_dialog_run(GTK_DIALOG(dlg));
                gtk_widget_destroy(dlg);
            }), app);
        else if (recovery == "取消下一個動作") addItem(app->menu, "取消下一個動作", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.queuedAction.reset(); }), app);
    }
    if (hideTitle == "顯示角色")
        addItem(app->menu, Safety::menuTitle(hideTitle, app->pet.hideHotkey).c_str(), G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.recoverShowCharacter(); }), app);
    else
        addItem(app->menu, Safety::menuTitle(hideTitle, app->pet.hideHotkey).c_str(), G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.toggleHide(); }), app);
    addItem(app->menu, Safety::menuTitle("滑鼠穿透", app->pet.passHotkey).c_str(), G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.togglePass(); }), app);
    auto passNote = Product::passAnnotation({app->pet.lockClickThrough, app->pet.temporaryUntil.has_value(), false, app->pet.mode == CompanionMode::Quiet});
    if (!passNote.empty()) addDisabled(app->menu, passNote);
    GtkWidget* timed = gtk_menu_item_new_with_label("計時選項");
    GtkWidget* timedMenu = gtk_menu_new();
    addItem(timedMenu, "收起 10 分鐘", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.hideFor(10); }), app);
    addItem(timedMenu, "收起 30 分鐘", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.hideFor(30); }), app);
    addItem(timedMenu, "收起 60 分鐘", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.hideFor(60); }), app);
    addItem(timedMenu, "滑鼠穿透 10 分鐘", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        app->pet.temporaryUntil = app->pet.host->unixNow() + 600;
        app->pet.host->announcePass(true);
    }), app);
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(timed), timedMenu);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), timed);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), gtk_separator_menu_item_new());
    GtkWidget* modes = gtk_menu_item_new_with_label("陪伴模式");
    GtkWidget* modeMenu = gtk_menu_new();
    addItem(modeMenu, "自由活動", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setMode(CompanionMode::Free); }), app);
    addItem(modeMenu, "原地陪伴", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setMode(CompanionMode::Stay); }), app);
    addItem(modeMenu, "安靜陪伴", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setMode(CompanionMode::Quiet); }), app);
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(modes), modeMenu);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), modes);
    GtkWidget* interact = gtk_menu_item_new_with_label("互動");
    GtkWidget* interactMenu = gtk_menu_new();
    if (app->pet.seat) {
        addItem(interactMenu, app->pet.stayOnSill ? "取消留在這個窗沿" : "留在這個窗沿", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.stayHereOnSill(); }), app);
        addItem(interactMenu, "起身", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.trigger("rise"); }), app);
    }
    addItem(interactMenu, "打招呼", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.trigger("greeting"); }), app);
    addItem(interactMenu, "伸懶腰", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.trigger("stretch"); }), app);
    addItem(interactMenu, "整理頭髮", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.trigger("tuck"); }), app);
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(interact), interactMenu);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), interact);
    GtkWidget* place = gtk_menu_item_new_with_label("大小與位置");
    GtkWidget* placeMenu = gtk_menu_new();
    addItem(placeMenu, "小 · 108 pt", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setWidth(108); }), app);
    addItem(placeMenu, "標準 · 144 pt", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setWidth(144); }), app);
    addItem(placeMenu, "中大 · 180 pt", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setWidth(180); }), app);
    addItem(placeMenu, "大 · 216 pt", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.setWidth(216); }), app);
    addItem(placeMenu, "自由桌面漫步（不強制掉落）", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.toggleFreeRoam(); }), app);
    addItem(placeMenu, "回到螢幕底部", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->pet.returnToFloor(); }), app);
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(place), placeMenu);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), place);
    GtkWidget* remind = gtk_menu_item_new_with_label("提醒與電量");
    GtkWidget* remindMenu = gtk_menu_new();
    addItem(remindMenu, "25 分鐘後提醒休息", G_CALLBACK(+[](GtkWidget*, gpointer d) { requestReminder(static_cast<LinuxApp*>(d), "rest", 25); }), app);
    addItem(remindMenu, "45 分鐘後提醒喝水", G_CALLBACK(+[](GtkWidget*, gpointer d) { requestReminder(static_cast<LinuxApp*>(d), "water", 45); }), app);
    addItem(remindMenu, "手動輸入目前電量…", G_CALLBACK(+[](GtkWidget*, gpointer d) { promptManualEnergy(static_cast<LinuxApp*>(d)); }), app);
    if (app->pet.hoyolabLinked) {
        addDisabled(remindMenu, "UID " + app->pet.maskedRole() + " · " + zzzServerTitle(app->pet.hoyolabServer));
        addItem(remindMenu, "更改 HoYoLAB 連動…", G_CALLBACK(+[](GtkWidget*, gpointer d) { promptHoYoLAB(static_cast<LinuxApp*>(d)); }), app);
        addItem(remindMenu, "解除 HoYoLAB 連動", G_CALLBACK(+[](GtkWidget*, gpointer d) { unlinkHoYoLABFromUI(static_cast<LinuxApp*>(d)); }), app);
    } else {
        addItem(remindMenu, "連動 HoYoLAB 即時電量…", G_CALLBACK(+[](GtkWidget*, gpointer d) { promptHoYoLAB(static_cast<LinuxApp*>(d)); }), app);
    }
    if (!app->pet.reminderStatus().empty()) addDisabled(remindMenu, app->pet.reminderStatus());
    if (app->pet.hoyolabLinked) addDisabled(remindMenu, app->pet.hoyolabStatus(true));
    if (app->pet.packFallbackNotice) {
        addItem(remindMenu, "回到內建素材", G_CALLBACK(+[](GtkWidget*, gpointer d) { static_cast<LinuxApp*>(d)->selectBuiltin(); }), app);
    }
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(remind), remindMenu);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), remind);
    GtkWidget* dialogueItem = gtk_menu_item_new_with_label("對話台詞");
    GtkWidget* lines = gtk_menu_new();
    addItem(lines, "開啟台詞檔…", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        if (app->pet.prepareDialogueFile()) {
            gchar* uri = g_filename_to_uri(app->pet.dialogueFilePath().c_str(), nullptr, nullptr);
            bool ok = uri && gtk_show_uri_on_window(nullptr, uri, GDK_CURRENT_TIME, nullptr);
            g_free(uri);
            if (ok) return;
        }
        app->pet.host->showHint("無法開啟台詞檔，請檢查檔案與權限", "info", 5, false, 1);
    }), app);
    addItem(lines, "重新載入台詞", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        static_cast<LinuxApp*>(d)->pet.selectDialogue(false);
    }), app);
    addItem(lines, "恢復內建台詞（保留自訂檔）", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        static_cast<LinuxApp*>(d)->pet.selectDialogue(true);
    }), app);
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(dialogueItem), lines);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), dialogueItem);
    GtkWidget* packsItem = gtk_menu_item_new_with_label("角色包");
    GtkWidget* packsMenu = gtk_menu_new();
    auto currentId = app->pet.currentPackId.empty() ? std::string("dereqina") : app->pet.currentPackId;
    app->menuPacks = {app->pet.builtinListing()};
    for (const auto& note : {app->pet.packProgress, app->pet.packError, app->pet.dialogueError})
        if (!note.empty()) addDisabled(packsMenu, note);
    addItem(packsMenu, currentId == "dereqina" ? "✓ 德蕾琪娜" : "德蕾琪娜", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        static_cast<LinuxApp*>(d)->selectBuiltin();
    }), app);
    for (auto& pack : app->pet.listCharacterPacks()) {
        if (!pack.problem.empty()) { addDisabled(packsMenu, pack.problem); continue; }
        app->menuPacks.push_back(pack);
        std::string title = (currentId == pack.id ? "✓ " : "") + pack.title();
        GtkWidget* item = gtk_menu_item_new_with_label(title.c_str());
        g_object_set_data(G_OBJECT(item), "pack-index", GINT_TO_POINTER(int(app->menuPacks.size()) - 1));
        g_signal_connect(item, "activate", G_CALLBACK(+[](GtkWidget* widget, gpointer d) {
            auto* app = static_cast<LinuxApp*>(d);
            int index = GPOINTER_TO_INT(g_object_get_data(G_OBJECT(widget), "pack-index"));
            if (index >= 0 && index < int(app->menuPacks.size()))
                app->selectPack(app->menuPacks[size_t(index)]);
        }), app);
        gtk_menu_shell_append(GTK_MENU_SHELL(packsMenu), item);
    }
    gtk_menu_shell_append(GTK_MENU_SHELL(packsMenu), gtk_separator_menu_item_new());
    addItem(packsMenu, "打開角色包資料夾", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        auto dir = app->pet.packsRoot();
        g_mkdir_with_parents(dir.c_str(), 0755);
        gchar* uri = g_filename_to_uri(dir.c_str(), nullptr, nullptr);
        if (uri) {
            gtk_show_uri_on_window(nullptr, uri, GDK_CURRENT_TIME, nullptr);
            g_free(uri);
        }
    }), app);
    gtk_menu_item_set_submenu(GTK_MENU_ITEM(packsItem), packsMenu);
    gtk_menu_shell_append(GTK_MENU_SHELL(app->menu), packsItem);
    addItem(app->menu, "設定…", G_CALLBACK(+[](GtkWidget*, gpointer d) { showSettings(static_cast<LinuxApp*>(d)); }), app);
    addItem(app->menu, "操作說明", G_CALLBACK(+[](GtkWidget*, gpointer d) {
        auto* app = static_cast<LinuxApp*>(d);
        GtkWidget* dlg = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_INFO, GTK_BUTTONS_OK,
            "• 開啟選單：在她身上按右鍵、把滑鼠停在她身上再按頭頂的「⋯」，或點系統匣圖示。\n"
            "• 拖曳：按住她拖到窗沿，出現導引線時放手就會坐下。\n"
            "• 立即收起與結束是分開的操作。\n"
            "• 若角色收起或穿透後找不到，再執行一次程式即可叫出恢復選單。\n\n%s",
            Product::bundledVersionLabel().c_str());
        gtk_dialog_run(GTK_DIALOG(dlg));
        gtk_widget_destroy(dlg);
        (void)app;
    }), app);
    addItem(app->menu, "結束德蕾琪娜 3D", G_CALLBACK(+[](GtkWidget*, gpointer) { gtk_main_quit(); }), app);
    gtk_widget_show_all(app->menu);
}

void requestReminder(LinuxApp* app, const std::string& kind, double minutes) {
    if (!app->pet.reminderKind.empty()) {
        std::string clock = app->pet.reminderStatus();
        GtkWidget* dlg = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_QUESTION, GTK_BUTTONS_NONE,
            "%s", Polish::reminderReplacePrompt(app->pet.reminderKind, clock).c_str());
        gtk_dialog_add_button(GTK_DIALOG(dlg), "取代", GTK_RESPONSE_ACCEPT);
        gtk_dialog_add_button(GTK_DIALOG(dlg), "取消", GTK_RESPONSE_CANCEL);
        int resp = gtk_dialog_run(GTK_DIALOG(dlg));
        gtk_widget_destroy(dlg);
        if (resp != GTK_RESPONSE_ACCEPT) return;
        app->pet.remind(kind, minutes, true);
        return;
    }
    app->pet.remind(kind, minutes, true);
}

void promptManualEnergy(LinuxApp* app) {
    GtkWidget* dlg = gtk_dialog_new_with_buttons("絕區零電量回滿提醒", nullptr, GTK_DIALOG_MODAL,
                                                 "開始倒數", GTK_RESPONSE_ACCEPT, "取消", GTK_RESPONSE_CANCEL, nullptr);
    gtk_window_set_default_size(GTK_WINDOW(dlg), 380, 160);
    GtkWidget* box = gtk_dialog_get_content_area(GTK_DIALOG(dlg));
    gtk_container_set_border_width(GTK_CONTAINER(box), 10);
    GtkWidget* entry = gtk_entry_new();
    gtk_entry_set_placeholder_text(GTK_ENTRY(entry), "例如 120");
    GtkWidget* note = gtk_label_new("上限 240、每 6 分鐘 +1");
    gtk_label_set_line_wrap(GTK_LABEL(note), TRUE);
    gtk_label_set_max_width_chars(GTK_LABEL(note), 42);
    gtk_label_set_xalign(GTK_LABEL(note), 0);
    gtk_box_pack_start(GTK_BOX(box), entry, FALSE, FALSE, 6);
    gtk_box_pack_start(GTK_BOX(box), note, FALSE, FALSE, 6);
    gtk_widget_show_all(dlg);
    while (true) {
        int resp = gtk_dialog_run(GTK_DIALOG(dlg));
        if (resp != GTK_RESPONSE_ACCEPT) {
            gtk_widget_destroy(dlg);
            return;
        }
        auto check = app->pet.previewManualEnergy(gtk_entry_get_text(GTK_ENTRY(entry)), false);
        if (check.ok) {
            app->pet.applyManualEnergy(gtk_entry_get_text(GTK_ENTRY(entry)));
            gtk_widget_destroy(dlg);
            return;
        }
        gtk_label_set_text(GTK_LABEL(note), (check.error + " · " + check.assumption).c_str());
    }
}

