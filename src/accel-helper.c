// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

#include <gtk/gtk.h>

/*
 * gtk4.vapi（valac 0.56）把 gtk_application_set_accels_for_action() 的
 * const char * const * 参数声明为 gchar **。Vala 生成的 C 代码会因此触发
 * -Wincompatible-pointer-types。此包装接受 gchar ** 并在 C 侧完成 const
 * 转换，使快捷键注册不再产生编译警告。
 */
void imagep_application_set_accels_for_action (GtkApplication *application,
                                               const char *action,
                                               gchar **accels) {
    gtk_application_set_accels_for_action (application, action,
                                          (const char * const *) accels);
}
