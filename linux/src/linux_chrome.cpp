#include "linux_app.hpp"
#include <pango/pangofc-fontmap.h>

static bool loadDialogueFont() {
    auto* map = pango_cairo_font_map_get_default();
    if (!PANGO_IS_FC_FONT_MAP(map)) return false;
    auto* fc = PANGO_FC_FONT_MAP(map);
    auto* config = pango_fc_font_map_get_config(fc);
    if (!config) config = FcConfigGetCurrent();
    auto file = exeDir() + "/fonts/NaikaiFont-Regular.ttf";
    if (!g_file_test(file.c_str(), G_FILE_TEST_IS_REGULAR))
        file = exeDir() + "/../macos/fonts/NaikaiFont-Regular.ttf";
    if (!FcConfigAppFontAddFile(config, reinterpret_cast<const FcChar8*>(file.c_str()))) return false;
    pango_fc_font_map_config_changed(fc);
    return true;
}

PangoLayout* hintLayout(GtkWidget* widget, const std::string& text, bool dialogue) {
    auto* layout = gtk_widget_create_pango_layout(widget, text.c_str());
    if (dialogue) {
        static const bool loaded = loadDialogueFont();
        if (loaded) {
            auto* desc = pango_font_description_new();
            pango_font_description_set_family(desc, "NaikaiFont");
            pango_layout_set_font_description(layout, desc);
            pango_font_description_free(desc);
        }
    }
    return layout;
}

void canvasToSurface(const Canvas& c, cairo_surface_t*& surf) {
    if (!surf || cairo_image_surface_get_width(surf) != c.w || cairo_image_surface_get_height(surf) != c.h) {
        if (surf) cairo_surface_destroy(surf);
        surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, c.w, c.h);
    }
    unsigned char* dst = cairo_image_surface_get_data(surf);
    int stride = cairo_image_surface_get_stride(surf);
    for (int y = 0; y < c.h; y++) {
        auto* row = reinterpret_cast<uint32_t*>(dst + y * stride);
        for (int x = 0; x < c.w; x++) {
            const uint8_t* p = c.px.data() + (size_t(y) * c.w + x) * 4;
            row[x] = (uint32_t(p[3]) << 24) | (uint32_t(p[2]) << 16) | (uint32_t(p[1]) << 8) | p[0];
        }
    }
    cairo_surface_mark_dirty(surf);
}

gboolean onDraw(GtkWidget*, cairo_t* cr, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    app->pet.render(app->canvas);
    canvasToSurface(app->canvas, app->frame);
    cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
    cairo_set_source_rgba(cr, 0, 0, 0, 0);
    cairo_paint(cr);
    if (app->frame) {
        cairo_set_operator(cr, CAIRO_OPERATOR_OVER);
        cairo_set_source_surface(cr, app->frame, 0, 0);
        cairo_paint(cr);
    }
    if (app->audit) {
        std::fprintf(app->audit, "t=%.2f state=%s pos=%.1f,%.1f\n", mono() - app->start, app->pet.activityName().c_str(),
                     app->pet.position.x, app->pet.position.y);
        std::fflush(app->audit);
    }
    return FALSE;
}

gboolean onHoverDraw(GtkWidget*, cairo_t* cr, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    Canvas c; c.resize(Product::kHoverBarWidth, Product::kHoverBarHeight);
    drawHoverBar(c, app->hoverIndex, app->pet.passThrough());
    cairo_surface_t* s = nullptr;
    canvasToSurface(c, s);
    cairo_set_source_surface(cr, s, 0, 0);
    cairo_paint(cr);
    cairo_surface_destroy(s);
    return FALSE;
}

gboolean onHintDraw(GtkWidget* w, cairo_t* cr, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    int width = 240, height = 30;
    gtk_window_get_size(GTK_WINDOW(w), &width, &height);
    Canvas c; c.resize(width, height);
    drawHintPill(c, app->hintText, app->hintBattery, app->hintFrac);
    cairo_surface_t* s = nullptr;
    canvasToSurface(c, s);
    cairo_set_source_surface(cr, s, 0, 0);
    cairo_paint(cr);
    cairo_surface_destroy(s);
    PangoLayout* layout = hintLayout(w, app->hintText, app->dialogueFont);
    cairo_set_source_rgb(cr, 0.94, 0.94, 0.92);
    cairo_move_to(cr, app->hintBattery ? 30 : 12, 7);
    pango_cairo_show_layout(cr, layout);
    g_object_unref(layout);
    return FALSE;
}

void placeChrome(LinuxApp* app) {
    if (!app->hover || !app->panel) return;
    int px, py, pw, ph;
    gtk_window_get_position(GTK_WINDOW(app->panel), &px, &py);
    gtk_window_get_size(GTK_WINDOW(app->panel), &pw, &ph);
    int hx = px + pw / 2 - Product::kHoverBarWidth / 2, hy = py - Product::kHoverBarHeight - 6;
    if (hy < 2) { hx = px + pw + 8; hy = py + ph / 2; }
    if (hx + Product::kHoverBarWidth > int(app->rootH) + 4000) hx = px - Product::kHoverBarWidth - 8;
    gtk_window_move(GTK_WINDOW(app->hover), hx, hy);
    if (app->hint && !app->talking && gtk_widget_get_visible(app->hint)) {
        const auto& area = app->pet.screen.visible;
        int x = int(clampd(px + (pw - app->hintWidth) / 2, area.minX(), area.maxX() - app->hintWidth));
        gtk_window_move(GTK_WINDOW(app->hint), x, std::max(2, hy - 34));
    }
}

void LinuxHost::syncChrome() {
    if (!app->panel) return;
    Pt c = cursor();
    bool near = app->pet.position.insetBy(-14, -14).contains(c.x, c.y);
    auto overlay = Safety::resolveOverlay(app->pet.lockClickThrough,
                                          app->pet.temporaryUntil && app->pet.host && app->pet.host->unixNow() < *app->pet.temporaryUntil,
                                          false, !app->pet.interactive(), app->pet.hoverChrome, app->pet.interactive(),
                                          app->pet.held.has_value(), app->pet.menuOpen);
    placeChrome(app);
    int hx = 0, hy = 0, hw = Product::kHoverBarWidth, hh = Product::kHoverBarHeight;
    if (app->hover) gtk_window_get_position(GTK_WINDOW(app->hover), &hx, &hy);
    bool onBar = app->hover && gtk_widget_get_visible(app->hover) &&
                 c.x >= hx && c.x <= hx + hw && (app->rootH - c.y) >= hy && (app->rootH - c.y) <= hy + hh;
    int px = 0, py = 0, pw = 0, ph = 0;
    if (app->panel) {
        gtk_window_get_position(GTK_WINDOW(app->panel), &px, &py);
        gtk_window_get_size(GTK_WINDOW(app->panel), &pw, &ph);
    }
    bool toward = Product::towardToolbar(c.x, c.y, px + pw / 2.0, app->rootH - py, hx, app->rootH - (hy + hh), hx + hw, app->rootH - hy);
    Product::HoverSample sample;
    sample.now = app->pet.host ? app->pet.host->uptime() : 0;
    sample.allowed = overlay.showHoverBar && !app->pet.dragged;
    sample.nearCharacter = near;
    sample.onBar = onBar;
    sample.towardBar = toward;
    bool show = Product::updateHover(app->pet.hoverMachine, sample);
    if (show) {
        gtk_widget_show(app->hover);
        shapePass(app->hover, overlay.hoverIgnoresMouse);
        placeChrome(app);
    } else gtk_widget_hide(app->hover);
    shapePass(app->hint, true);
    if (!app->pet.interactive() && app->hint) gtk_widget_hide(app->hint);
    if (app->tray) {
        Canvas icon; icon.resize(19, 18);
        drawTrayIcon(icon, app->pet.trayIndicator());
        cairo_surface_t* s = nullptr;
        canvasToSurface(icon, s);
        GdkPixbuf* pb = gdk_pixbuf_get_from_surface(s, 0, 0, 19, 18);
        gtk_status_icon_set_from_pixbuf(app->tray, pb);
        g_object_unref(pb);
        cairo_surface_destroy(s);
        gtk_status_icon_set_tooltip_text(app->tray, (std::string(DEREQINA_VERSION_LABEL) + " · " + app->pet.activityName()).c_str());
    }
}

gboolean onTick(gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    app->pet.tick();
    if (app->hint && gtk_widget_get_visible(app->hint)) {
        if (mono() >= app->hintUntil) gtk_widget_hide(app->hint);
        else if (app->talking) {
            auto box = Rules::bubble(app->pet.position, app->pet.screen.visible, app->hintWidth, 30);
            if (box && !app->pet.refuge && app->pet.interactive())
                gtk_window_move(GTK_WINDOW(app->hint), int(box->x), int(app->rootH - box->maxY()));
            else gtk_widget_hide(app->hint);
        }
    }
    if (app->quitAfter > 0 && mono() - app->start >= app->quitAfter) gtk_main_quit();
    return TRUE;
}

gboolean onScan(gpointer data) {
    static_cast<LinuxApp*>(data)->pet.refreshActivity();
    return TRUE;
}

void rebuildMenu(LinuxApp* app);
void requestReminder(LinuxApp* app, const std::string& kind, double minutes);
void promptManualEnergy(LinuxApp* app);
void promptHoYoLAB(LinuxApp* app);
void unlinkHoYoLABFromUI(LinuxApp* app);

gboolean onButton(GtkWidget*, GdkEventButton* e, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    Pt p{e->x_root, app->rootH - e->y_root};
    if (e->type == GDK_BUTTON_PRESS && e->button == 1) app->pet.grab(p);
    else if (e->type == GDK_BUTTON_RELEASE && e->button == 1) app->pet.release(e->type == GDK_2BUTTON_PRESS ? 2 : 1, p);
    else if (e->type == GDK_2BUTTON_PRESS && e->button == 1) app->pet.release(2, p);
    else if (e->type == GDK_BUTTON_PRESS && e->button == 3 && app->menu) {
        app->pet.menuOpen = true;
        rebuildMenu(app);
        gtk_menu_popup_at_pointer(GTK_MENU(app->menu), (GdkEvent*)e);
        app->pet.menuOpen = false;
    }
    return TRUE;
}

gboolean onMotion(GtkWidget*, GdkEventMotion* e, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    if (app->pet.held) app->pet.drag({e->x_root, app->rootH - e->y_root});
    return TRUE;
}

void rebuildMenu(LinuxApp* app);
void showSettings(LinuxApp* app);

gboolean onHoverButton(GtkWidget*, GdkEventButton* e, gpointer data) {
    auto* app = static_cast<LinuxApp*>(data);
    int i = int((e->x - 4) / 34);
    if (i < 0 || i >= Product::kHoverButtonCount) return TRUE;
    if (e->type == GDK_BUTTON_PRESS) {
        app->hoverPressed = i;
        app->hoverIndex = i;
        Product::hoverPress(app->pet.hoverMachine, i);
        return TRUE;
    }
    if (e->type != GDK_BUTTON_RELEASE) return TRUE;
    int activated = Product::hoverRelease(app->pet.hoverMachine, i, i == app->hoverPressed);
    app->hoverPressed = -1;
    if (activated == 0 && app->menu) {
        rebuildMenu(app);
        gtk_menu_popup_at_pointer(GTK_MENU(app->menu), (GdkEvent*)e);
    } else if (activated == 1) app->pet.togglePass();
    else if (activated == 2) app->pet.toggleHide();
    else if (activated == 3) gtk_main_quit();
    return TRUE;
}

GtkWidget* makePopup(const char* title, int w, int h) {
    GtkWidget* win = gtk_window_new(GTK_WINDOW_POPUP);
    gtk_window_set_title(GTK_WINDOW(win), title);
    gtk_window_set_default_size(GTK_WINDOW(win), w, h);
    gtk_window_set_keep_above(GTK_WINDOW(win), TRUE);
    gtk_window_set_skip_taskbar_hint(GTK_WINDOW(win), TRUE);
    gtk_window_set_accept_focus(GTK_WINDOW(win), FALSE);
    gtk_window_set_focus_on_map(GTK_WINDOW(win), FALSE);
    gtk_window_set_type_hint(GTK_WINDOW(win), GDK_WINDOW_TYPE_HINT_UTILITY);
    gtk_widget_set_app_paintable(win, TRUE);
    GdkScreen* screen = gtk_widget_get_screen(win);
    GdkVisual* vis = gdk_screen_get_rgba_visual(screen);
    if (vis) gtk_widget_set_visual(win, vis);
    return win;
}

