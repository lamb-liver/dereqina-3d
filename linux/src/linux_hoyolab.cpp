#include "linux_app.hpp"

struct HoYoLABForm {
    LinuxApp* app = nullptr;
    GtkWidget* uid = nullptr;
    GtkWidget* server = nullptr;
    bool userPicked = false;
    bool filling = false;
};

void hoyolabSelectServer(HoYoLABForm* form, const std::string& code) {
    for (int i = 0; i < 4; i++) {
        if (code == kZZZServers[i].code) {
            form->filling = true;
            gtk_combo_box_set_active(GTK_COMBO_BOX(form->server), i);
            form->filling = false;
            return;
        }
    }
}

std::string hoyolabComboServer(HoYoLABForm* form) {
    int idx = gtk_combo_box_get_active(GTK_COMBO_BOX(form->server));
    if (idx < 0 || idx >= 4) return "prod_gf_jp";
    return kZZZServers[idx].code;
}

void onHoYoLABUidChanged(GtkEditable*, gpointer data) {
    auto* form = static_cast<HoYoLABForm*>(data);
    if (form->userPicked) return;
    std::string uid = gtk_entry_get_text(GTK_ENTRY(form->uid));
    auto suggested = zzzSuggestedServer(uid, hoyolabComboServer(form), false);
    hoyolabSelectServer(form, suggested);
}

void onHoYoLABServerChanged(GtkComboBox*, gpointer data) {
    auto* form = static_cast<HoYoLABForm*>(data);
    if (!form->filling) form->userPicked = true;
}

void unlinkHoYoLABFromUI(LinuxApp* app) {
    if (!app->pet.unlinkHoYoLAB()) {
        GtkWidget* err = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_WARNING, GTK_BUTTONS_OK,
            "%s", app->pet.hoyolabError.empty() ? "無法解除 HoYoLAB 連動。" : app->pet.hoyolabError.c_str());
        gtk_dialog_run(GTK_DIALOG(err));
        gtk_widget_destroy(err);
        return;
    }
    GtkWidget* ok = gtk_message_dialog_new(nullptr, GTK_DIALOG_MODAL, GTK_MESSAGE_INFO, GTK_BUTTONS_OK,
                                           "已解除 HoYoLAB 連動，登入憑證已從 Secret Service 刪除。");
    gtk_dialog_run(GTK_DIALOG(ok));
    gtk_widget_destroy(ok);
}

void promptHoYoLAB(LinuxApp* app) {
    GtkWidget* dlg = gtk_dialog_new_with_buttons(app->pet.hoyolabLinked ? "HoYoLAB 絕區零帳號連動" : "連動 HoYoLAB 即時電量",
                                                 nullptr, GTK_DIALOG_MODAL,
                                                 "儲存並連動", GTK_RESPONSE_ACCEPT, "取消", GTK_RESPONSE_CANCEL, nullptr);
    gtk_window_set_default_size(GTK_WINDOW(dlg), 440, 280);
    GtkWidget* box = gtk_dialog_get_content_area(GTK_DIALOG(dlg));
    gtk_container_set_border_width(GTK_CONTAINER(box), 10);
    GtkWidget* hint = gtk_label_new("這是非官方連動。會把 UID、伺服器與 ltuid_v2、ltoken_v2 送到 HoYoLAB。可改用手動電量估算。請勿輸入密碼。已存憑證不會填回此表單。");
    gtk_label_set_line_wrap(GTK_LABEL(hint), TRUE);
    gtk_label_set_xalign(GTK_LABEL(hint), 0);
    gtk_box_pack_start(GTK_BOX(box), hint, FALSE, FALSE, 4);
    GtkWidget* grid = gtk_grid_new();
    gtk_grid_set_row_spacing(GTK_GRID(grid), 6);
    gtk_grid_set_column_spacing(GTK_GRID(grid), 8);
    GtkWidget* uid = gtk_entry_new();
    gtk_entry_set_placeholder_text(GTK_ENTRY(uid), "遊戲內 UID，例如 15xxxxxxxx");
    if (!app->pet.hoyolabRole.empty()) gtk_entry_set_text(GTK_ENTRY(uid), app->pet.hoyolabRole.c_str());
    GtkWidget* server = gtk_combo_box_text_new();
    for (auto& s : kZZZServers)
        gtk_combo_box_text_append(GTK_COMBO_BOX_TEXT(server), s.code, zzzServerMenuTitle(s.code).c_str());
    GtkWidget* ltuid = gtk_entry_new();
    gtk_entry_set_placeholder_text(GTK_ENTRY(ltuid), "ltuid_v2");
    GtkWidget* ltoken = gtk_entry_new();
    gtk_entry_set_placeholder_text(GTK_ENTRY(ltoken), "ltoken_v2");
    gtk_entry_set_visibility(GTK_ENTRY(ltoken), FALSE);
    // Do not refill saved cookies into the form. The user pastes them again to change accounts.
    gtk_grid_attach(GTK_GRID(grid), gtk_label_new("UID"), 0, 0, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), uid, 1, 0, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), gtk_label_new("伺服器"), 0, 1, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), server, 1, 1, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), gtk_label_new("ltuid_v2"), 0, 2, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), ltuid, 1, 2, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), gtk_label_new("ltoken_v2"), 0, 3, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), ltoken, 1, 3, 1, 1);
    gtk_box_pack_start(GTK_BOX(box), grid, FALSE, FALSE, 4);
    GtkWidget* status = gtk_label_new(app->pet.hoyolabLinked ? ("目前 UID " + app->pet.maskedRole()).c_str() : " ");
    gtk_label_set_line_wrap(GTK_LABEL(status), TRUE);
    gtk_label_set_xalign(GTK_LABEL(status), 0);
    gtk_box_pack_start(GTK_BOX(box), status, FALSE, FALSE, 4);
    HoYoLABForm form{app, uid, server, app->pet.hoyolabLinked, true};
    hoyolabSelectServer(&form, zzzSavedServer(app->pet.hoyolabServer));
    form.filling = false;
    g_signal_connect(uid, "changed", G_CALLBACK(onHoYoLABUidChanged), &form);
    g_signal_connect(server, "changed", G_CALLBACK(onHoYoLABServerChanged), &form);
    gtk_widget_show_all(dlg);
    while (true) {
        int resp = gtk_dialog_run(GTK_DIALOG(dlg));
        if (resp != GTK_RESPONSE_ACCEPT) {
            gtk_widget_destroy(dlg);
            return;
        }
        std::string role = gtk_entry_get_text(GTK_ENTRY(uid));
        std::string id = gtk_entry_get_text(GTK_ENTRY(ltuid));
        std::string token = gtk_entry_get_text(GTK_ENTRY(ltoken));
        std::string code = zzzSavedServer(hoyolabComboServer(&form));
        bool digits = !role.empty();
        for (char c : role) if (c < '0' || c > '9') digits = false;
        std::string parsedUid, parsedToken;
        if (!digits || !hoyolabCredentials(id, token, parsedUid, parsedToken)) {
            gtk_label_set_text(GTK_LABEL(status), "請填寫數字 UID、ltuid_v2 與 ltoken_v2。");
            continue;
        }
        app->pet.linkHoYoLAB(role, code, id, token);
        if (!app->pet.hoyolabLinked) {
            gtk_label_set_text(GTK_LABEL(status), "無法寫入 Secret Service，請確認密鑰庫可用。");
            continue;
        }
        gtk_widget_destroy(dlg);
        return;
    }
}

