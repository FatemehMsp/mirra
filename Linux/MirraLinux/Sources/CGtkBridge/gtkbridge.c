#include "include/gtkbridge.h"
#include <string.h>
#include <stdlib.h>

typedef struct {
    MBCallback callback;
    void *userData;
} MBClosure;

static void mb_closure_free(gpointer data, GClosure *closure) {
    (void)closure;
    free(data);
}

static void mb_on_button_clicked(GtkButton *button, gpointer userData) {
    (void)button;
    MBClosure *closure = userData;
    if (closure && closure->callback) closure->callback(closure->userData);
}

static void mb_on_activate(GApplication *app, gpointer userData) {
    (void)app;
    MBClosure *closure = userData;
    if (closure && closure->callback) closure->callback(closure->userData);
}

static AdwApplication *mb_shared_app = NULL;

void mb_app_run(int argc, char **argv, MBCallback onActivate, void *userData) {
    adw_init();
    mb_shared_app = adw_application_new("com.fatemeh.mirra", G_APPLICATION_DEFAULT_FLAGS);
    MBClosure *closure = malloc(sizeof(MBClosure));
    closure->callback = onActivate;
    closure->userData = userData;
    g_signal_connect_data(mb_shared_app, "activate", G_CALLBACK(mb_on_activate), closure, mb_closure_free, 0);
    g_application_run(G_APPLICATION(mb_shared_app), argc, argv);
    g_object_unref(mb_shared_app);
    mb_shared_app = NULL;
}

void *mb_window_new(const char *title, int width, int height) {
    GtkWidget *window = gtk_window_new();
    gtk_window_set_title(GTK_WINDOW(window), title);
    gtk_window_set_default_size(GTK_WINDOW(window), width, height);
    // Attach to the application: without an owned window, g_application_run
    // would exit immediately after activate().
    if (mb_shared_app) {
        gtk_window_set_application(GTK_WINDOW(window), GTK_APPLICATION(mb_shared_app));
    }
    return window;
}

void mb_window_present(void *window) { gtk_window_present(GTK_WINDOW(window)); }
void mb_window_set_child(void *window, void *child) { gtk_window_set_child(GTK_WINDOW(window), child); }

void *mb_box_new(int orientation, int spacing) {
    return gtk_box_new(orientation == 0 ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL, spacing);
}
void mb_box_append(void *box, void *child) { gtk_box_append(GTK_BOX(box), child); }

void *mb_paned_new(int orientation) {
    return gtk_paned_new(orientation == 0 ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL);
}
void mb_paned_set_start(void *paned, void *child) { gtk_paned_set_start_child(GTK_PANED(paned), child); }
void mb_paned_set_end(void *paned, void *child) { gtk_paned_set_end_child(GTK_PANED(paned), child); }
void mb_paned_set_position(void *paned, int position) { gtk_paned_set_position(GTK_PANED(paned), position); }

void *mb_scrolled_new(void *child) {
    GtkWidget *scrolled = gtk_scrolled_window_new();
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scrolled), child);
    gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(scrolled), GTK_POLICY_AUTOMATIC, GTK_POLICY_AUTOMATIC);
    return scrolled;
}

void *mb_frame_new(const char *label, void *child) {
    GtkWidget *frame = gtk_frame_new(label);
    gtk_frame_set_child(GTK_FRAME(frame), child);
    return frame;
}

void *mb_label_new(const char *text) {
    GtkWidget *label = gtk_label_new(text);
    gtk_label_set_wrap(GTK_LABEL(label), TRUE);
    gtk_label_set_xalign(GTK_LABEL(label), 0.0);
    return label;
}
void mb_label_set_text(void *label, const char *text) { gtk_label_set_text(GTK_LABEL(label), text); }

void *mb_button_new(const char *label, MBCallback onClick, void *userData) {
    GtkWidget *button = gtk_button_new_with_label(label);
    MBClosure *closure = malloc(sizeof(MBClosure));
    closure->callback = onClick;
    closure->userData = userData;
    g_signal_connect_data(button, "clicked", G_CALLBACK(mb_on_button_clicked), closure, mb_closure_free, 0);
    return button;
}

void *mb_entry_new(const char *placeholder) {
    GtkWidget *entry = gtk_entry_new();
    if (placeholder) gtk_entry_set_placeholder_text(GTK_ENTRY(entry), placeholder);
    return entry;
}
const char *mb_entry_text(void *entry) { return gtk_editable_get_text(GTK_EDITABLE(entry)); }

void *mb_textview_new(void) {
    GtkWidget *view = gtk_text_view_new();
    gtk_text_view_set_editable(GTK_TEXT_VIEW(view), FALSE);
    gtk_text_view_set_monospace(GTK_TEXT_VIEW(view), TRUE);
    gtk_text_view_set_wrap_mode(GTK_TEXT_VIEW(view), GTK_WRAP_WORD_CHAR);
    return view;
}
void mb_textview_append(void *textview, const char *text) {
    GtkTextBuffer *buffer = gtk_text_view_get_buffer(GTK_TEXT_VIEW(textview));
    GtkTextIter end;
    gtk_text_buffer_get_end_iter(buffer, &end);
    gtk_text_buffer_insert(buffer, &end, text, -1);
}
void mb_textview_clear(void *textview) {
    GtkTextBuffer *buffer = gtk_text_view_get_buffer(GTK_TEXT_VIEW(textview));
    gtk_text_buffer_set_text(buffer, "", -1);
}

typedef struct {
    MBCallback callback;
    void *userData;
    GtkListBox *listbox;
} MBListClosure;

static void mb_on_row_selected(GtkListBox *box, GtkListBoxRow *row, gpointer userData) {
    (void)box; (void)row;
    MBListClosure *closure = userData;
    if (closure && closure->callback) closure->callback(closure->userData);
}

void *mb_listbox_new(MBCallback onRowSelected, void *userData) {
    GtkWidget *listbox = gtk_list_box_new();
    MBListClosure *closure = malloc(sizeof(MBListClosure));
    closure->callback = onRowSelected;
    closure->userData = userData;
    closure->listbox = GTK_LIST_BOX(listbox);
    g_signal_connect_data(listbox, "row-selected", G_CALLBACK(mb_on_row_selected), closure, mb_closure_free, 0);
    return listbox;
}
void mb_listbox_clear(void *listbox) {
    GtkWidget *child = gtk_widget_get_first_child(GTK_WIDGET(listbox));
    while (child) {
        GtkWidget *next = gtk_widget_get_next_sibling(child);
        gtk_list_box_remove(GTK_LIST_BOX(listbox), child);
        child = next;
    }
}
void *mb_listbox_add_row(void *listbox, const char *title, const char *subtitle, const char *key) {
    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 2);
    gtk_widget_set_margin_start(box, 8);
    gtk_widget_set_margin_end(box, 8);
    gtk_widget_set_margin_top(box, 4);
    gtk_widget_set_margin_bottom(box, 4);
    GtkWidget *titleLabel = gtk_label_new(title);
    gtk_label_set_xalign(GTK_LABEL(titleLabel), 0.0);
    gtk_box_append(GTK_BOX(box), titleLabel);
    if (subtitle) {
        GtkWidget *sub = gtk_label_new(subtitle);
        gtk_label_set_xalign(GTK_LABEL(sub), 0.0);
        gtk_widget_add_css_class(sub, "dim-label");
        gtk_widget_add_css_class(sub, "caption");
        gtk_box_append(GTK_BOX(box), sub);
    }
    gtk_list_box_append(GTK_LIST_BOX(listbox), box);
    GtkListBoxRow *row = GTK_LIST_BOX_ROW(gtk_widget_get_parent(box));
    g_object_set_data_full(G_OBJECT(row), "mb-key", g_strdup(key), g_free);
    return row;
}
const char *mb_listbox_selected_key(void *listbox) {
    GtkListBoxRow *row = gtk_list_box_get_selected_row(GTK_LIST_BOX(listbox));
    if (!row) return NULL;
    return g_object_get_data(G_OBJECT(row), "mb-key");
}

void *mb_notebook_new(void) { return gtk_notebook_new(); }
void mb_notebook_add(void *notebook, const char *title, void *child) {
    gtk_notebook_append_page(GTK_NOTEBOOK(notebook), child, gtk_label_new(title));
}

// The drawing area keeps the latest RGBA frame and paints it via a snapshot.
typedef struct {
    GBytes *frame;
    int width;
    int height;
} MBFrameState;

static void mb_draw(GtkDrawingArea *area, cairo_t *cr, int width, int height, gpointer userData) {
    (void)area;
    MBFrameState *state = userData;
    if (!state || !state->frame) return;
    gsize size = 0;
    unsigned char *data = (unsigned char *)g_bytes_get_data(state->frame, &size);
    int expected = state->width * state->height * 4;
    if ((int)size < expected) return;
    // RGBA -> cairo ARGB32 (premultiplied), converting in place.
    for (int i = 0; i < expected; i += 4) {
        unsigned char r = data[i], g = data[i + 1], b = data[i + 2], a = data[i + 3];
#if G_BYTE_ORDER == G_LITTLE_ENDIAN
        data[i] = b; data[i + 1] = g; data[i + 2] = r; data[i + 3] = a;
#else
        data[i] = a; data[i + 1] = r; data[i + 2] = g; data[i + 3] = b;
#endif
    }
    cairo_surface_t *surface = cairo_image_surface_create_for_data(
        data, CAIRO_FORMAT_ARGB32, state->width, state->height,
        cairo_format_stride_for_width(CAIRO_FORMAT_ARGB32, state->width));
    double sx = (double)width / state->width;
    double sy = (double)height / state->height;
    double scale = sx < sy ? sx : sy;
    cairo_scale(cr, scale, scale);
    cairo_set_source_surface(cr, surface, 0, 0);
    cairo_paint(cr);
    cairo_surface_destroy(surface);
}

void *mb_drawingarea_new(int width, int height) {
    GtkWidget *area = gtk_drawing_area_new();
    gtk_drawing_area_set_content_width(GTK_DRAWING_AREA(area), width);
    gtk_drawing_area_set_content_height(GTK_DRAWING_AREA(area), height);
    MBFrameState *state = calloc(1, sizeof(MBFrameState));
    g_object_set_data(G_OBJECT(area), "mb-state", state);
    gtk_drawing_area_set_draw_func(GTK_DRAWING_AREA(area), mb_draw, state, NULL);
    return area;
}

void mb_drawingarea_set_frame(void *area, const unsigned char *rgba, int width, int height) {
    MBFrameState *state = g_object_get_data(G_OBJECT(area), "mb-state");
    if (!state) return;
    if (state->frame) g_bytes_unref(state->frame);
    state->frame = g_bytes_new(rgba, (gsize)width * height * 4);
    state->width = width;
    state->height = height;
    gtk_widget_queue_draw(GTK_WIDGET(area));
}

void *mb_image_new_from_file(const char *path) { return gtk_image_new_from_file(path); }

void mb_widget_set_expand(void *widget, int hexpand, int vexpand) {
    gtk_widget_set_hexpand(GTK_WIDGET(widget), hexpand);
    gtk_widget_set_vexpand(GTK_WIDGET(widget), vexpand);
}
void mb_widget_set_size(void *widget, int width, int height) {
    gtk_widget_set_size_request(GTK_WIDGET(widget), width, height);
}

void mb_main_iteration(void) {
    while (g_main_context_iteration(NULL, FALSE)) {}
}

void mb_main_context_invoke(MBCallback callback, void *userData) {
    MBClosure *closure = malloc(sizeof(MBClosure));
    closure->callback = callback;
    closure->userData = userData;
    g_idle_add_full(G_PRIORITY_DEFAULT, (GSourceFunc)mb_on_button_clicked, closure, (GDestroyNotify)free);
}
