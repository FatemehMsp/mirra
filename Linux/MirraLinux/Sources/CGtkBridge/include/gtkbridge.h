#ifndef GTKBRIDGE_H
#define GTKBRIDGE_H

// Minimal C shim over GTK4 + libadwaita so the Swift app drives native Linux widgets
// without an external Swift-GTK dependency. Each function is a thin, stable wrapper.

#include <gtk/gtk.h>
#include <adwaita.h>

typedef void (*MBCallback)(void *userData);
typedef void (*MBTextCallback)(const char *text, void *userData);

// App lifecycle
void mb_app_run(int argc, char **argv, MBCallback onActivate, void *userData);

// Window / layout
void *mb_window_new(const char *title, int width, int height);
void mb_window_present(void *window);
void mb_window_set_child(void *window, void *child);
void *mb_box_new(int orientation, int spacing);
void mb_box_append(void *box, void *child);
void *mb_paned_new(int orientation);
void mb_paned_set_start(void *paned, void *child);
void mb_paned_set_end(void *paned, void *child);
void mb_paned_set_position(void *paned, int position);
void *mb_scrolled_new(void *child);
void *mb_frame_new(const char *label, void *child);

// Widgets
void *mb_label_new(const char *text);
void mb_label_set_text(void *label, const char *text);
void *mb_button_new(const char *label, MBCallback onClick, void *userData);
void *mb_entry_new(const char *placeholder);
const char *mb_entry_text(void *entry);
void *mb_textview_new(void);
void mb_textview_append(void *textview, const char *text);
void mb_textview_clear(void *textview);
void *mb_listbox_new(MBCallback onRowSelected, void *userData);
void mb_listbox_clear(void *listbox);
void *mb_listbox_add_row(void *listbox, const char *title, const char *subtitle, const char *key);
const char *mb_listbox_selected_key(void *listbox);
void *mb_notebook_new(void);
void mb_notebook_add(void *notebook, const char *title, void *child);
void *mb_drawingarea_new(int width, int height);
void mb_drawingarea_set_frame(void *area, const unsigned char *rgba, int width, int height);
void *mb_image_new_from_file(const char *path);

// Helpers
void mb_widget_set_expand(void *widget, int hexpand, int vexpand);
void mb_widget_set_size(void *widget, int width, int height);
void mb_main_iteration(void);
void mb_main_context_invoke(MBCallback callback, void *userData);

#endif
