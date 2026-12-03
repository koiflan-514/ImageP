// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

/* 分配器调优：固定 glibc mmap 阈值，避免大块像素缓冲滞留 malloc arena。 */
[CCode (cname = "imagep_tune_allocator")]
extern void imagep_tune_allocator ();

/**
 * ImageP 进程入口。
 *
 * 在任何 GTK/GDK 调用之前完成分配器调优并强制 Wayland 后端，然后检查
 * WAYLAND_DISPLAY；检查通过后把命令行参数交给 %ImageP.Application。
 *
 * @param args 进程命令行参数
 * @return 应用退出码；非 Wayland 会话固定为 1
 */
int main (string[] args) {
    imagep_tune_allocator ();

    /* 必须早于任何 GTK/GDK 调用；overwrite=true 覆盖外部 GDK_BACKEND。 */
    GLib.Environment.set_variable ("GDK_BACKEND", "wayland", true);

    string? wayland_display = GLib.Environment.get_variable ("WAYLAND_DISPLAY");
    if (wayland_display == null || wayland_display == "") {
        stderr.printf ("ImageP requires a Wayland session: " +
                       "WAYLAND_DISPLAY is not set. " +
                       "Check WAYLAND_DISPLAY and XDG_RUNTIME_DIR.\n");
        return 1;
    }

    var app = new ImageP.Application ();
    return app.run (args);
}