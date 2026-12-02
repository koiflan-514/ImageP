/* application.vala
 *
 * Copyright (c) 2026 ImageP contributors
 *
 * SPDX-License-Identifier: MIT
 */

namespace ImageP {

/**
 * ImageP 的应用对象。
 *
 * 负责单实例、单窗口、Wayland 显示类型校验与 app.* action；窗口相关逻辑
 * 转发给 %ImageP.Window。应用使用 %GLib.ApplicationFlags.HANDLES_OPEN，
 * 命令行与二次启动的文件都经由 %open 进入。
 */
public class Application : Adw.Application {

    /** 当前唯一主窗口；不存在时为 null。 */
    public ImageP.Window? window { get; private set; default = null; }

    /**
     * 创建应用对象并设置应用 ID 与打开文件标志。
     */
    public Application () {
        this.application_id = "io.github.imagep.ImageP";
        this.flags = GLib.ApplicationFlags.HANDLES_OPEN;
    }

    /**
     * 执行 GTK 启动流程、校验 Wayland 显示并注册应用级 action。
     *
     * 显示对象不是 %Gdk.Wayland.Display（或为空）时向 stderr 输出错误并以
     * 退出码 1 结束；不创建窗口。
     */
    protected override void startup () {
        base.startup ();

        /* Vala 绑定名为 Gdk.Wayland.Display；对应 C 的 GdkWaylandDisplay。 */
        Gdk.Display? display = Gdk.Display.get_default ();
        if (!(display is Gdk.Wayland.Display)) {
            stderr.printf ("ImageP requires a Wayland session " +
                           "(GDK_BACKEND=wayland and a Gdk.WaylandDisplay). " +
                           "Check WAYLAND_DISPLAY and XDG_RUNTIME_DIR.\n");
            GLib.Process.exit (1);
        }

        this.setup_actions ();
    }

    /**
     * 应用激活回调：只确保唯一窗口存在。
     */
    protected override void activate () {
        this.ensure_window ();
    }

    /**
     * HANDLES_OPEN 入口：忽略提示字符串，把文件转交给唯一窗口。
     *
     * @param files 启动命令或二次启动传入的文件
     * @param hint 平台提供的打开提示，v0.1 忽略
     */
    protected override void open (GLib.File[] files, string hint) {
        if (files.length == 0) {
            this.activate ();
            return;
        }

        this.open_files (files);
    }

    /**
     * 确保主窗口存在并返回。
     *
     * 窗口已存在时只重新呈现；否则创建 %ImageP.Window 并 present。
     * win.* action 由窗口在构造时注册到自身 action map。
     *
     * @return 唯一主窗口
     */
    public ImageP.Window ensure_window () {
        ImageP.Window? existing = this.window;
        if (existing != null) {
            existing.present ();
            return existing;
        }

        var window = new ImageP.Window (this);
        this.install_app_shortcuts (window);
        this.window = window;
        window.present ();
        return window;
    }

    /**
     * 把文件转发给唯一窗口。
     *
     * 空数组时仅确保窗口存在，不触发任何加载。
     *
     * @param files 待打开的候选文件
     */
    public void open_files (GLib.File[] files) {
        var window = this.ensure_window ();
        if (files.length == 0) {
            return;
        }

        window.open_files (files);
    }

    /**
     * 注册 app.quit / app.about / app.shortcuts 及其快捷键。
     */
    private void setup_actions () {
        var quit_action = new GLib.SimpleAction ("quit", null);
        quit_action.activate.connect (this.on_quit_activated);
        this.add_action (quit_action);

        var about_action = new GLib.SimpleAction ("about", null);
        about_action.activate.connect (this.on_about_activated);
        this.add_action (about_action);

        var shortcuts_action = new GLib.SimpleAction ("shortcuts", null);
        shortcuts_action.activate.connect (this.on_shortcuts_activated);
        this.add_action (shortcuts_action);
    }

    /**
     * 在主窗口上安装应用级快捷键。
     *
     * 使用 Gtk.ShortcutController 而非 set_accels_for_action，避免依赖
     * 物理键码并保持快捷键作用域显式。
     */
    private void install_app_shortcuts (Gtk.Window window) {
        var controller = new Gtk.ShortcutController ();
        controller.set_scope (Gtk.ShortcutScope.GLOBAL);

        Gtk.ShortcutTrigger? quit_trigger =
            Gtk.ShortcutTrigger.parse_string ("<Control>q");
        Gtk.ShortcutAction? quit_action =
            Gtk.ShortcutAction.parse_string ("app.quit");
        controller.add_shortcut (new Gtk.Shortcut (quit_trigger, quit_action));

        Gtk.ShortcutTrigger? help_trigger =
            Gtk.ShortcutTrigger.parse_string ("F1");
        Gtk.ShortcutAction? help_action =
            Gtk.ShortcutAction.parse_string ("app.shortcuts");
        controller.add_shortcut (new Gtk.Shortcut (help_trigger, help_action));

        window.add_controller (controller);
    }

    private void on_quit_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        this.quit ();
    }

    private void on_about_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        this.present_about_window ();
    }

    private void on_shortcuts_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        this.present_shortcuts_window ();
    }

    /**
     * 展示非模态的“关于”窗口。
     *
     * 信息完全来自编译期常量，不联网；关闭窗口不影响主窗口状态。
     */
    private void present_about_window () {
        var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        content.set_margin_top (24);
        content.set_margin_bottom (24);
        content.set_margin_start (24);
        content.set_margin_end (24);

        var icon = new Gtk.Image.from_icon_name ("image-x-generic");
        icon.set_pixel_size (96);
        content.append (icon);

        var name_label = new Gtk.Label ("ImageP");
        name_label.add_css_class ("title-1");
        content.append (name_label);

        var version_label = new Gtk.Label ("Version 0.1.0");
        version_label.add_css_class ("dim-label");
        content.append (version_label);

        var summary_label = new Gtk.Label ("A lightweight image viewer for Wayland.");
        summary_label.set_wrap (true);
        summary_label.set_justify (Gtk.Justification.CENTER);
        content.append (summary_label);

        var id_label = new Gtk.Label ("io.github.imagep.ImageP");
        id_label.add_css_class ("dim-label");
        id_label.set_selectable (true);
        content.append (id_label);

        var license_label = new Gtk.Label ("Licensed under the MIT License.");
        license_label.add_css_class ("dim-label");
        content.append (license_label);

        this.present_secondary_window ("About ImageP", content, 380);
    }

    /**
     * 展示非模态的快捷键帮助窗口。
     *
     * 列表与 SPEC FR-12 的绑定保持一致；关闭窗口不影响主窗口状态。
     */
    private void present_shortcuts_window () {
        string[] accelerators = {
            "Ctrl+O",
            "Right / Page Down",
            "Left / Page Up",
            "+ / =",
            "-",
            "1",
            "0 / F",
            "F11",
            "Esc",
            "F1",
            "Ctrl+Q",
        };
        string[] descriptions = {
            "Open file",
            "Next image",
            "Previous image",
            "Zoom in",
            "Zoom out",
            "Original size (100%)",
            "Fit to window",
            "Toggle fullscreen",
            "Leave fullscreen",
            "Keyboard shortcuts",
            "Quit",
        };

        var grid = new Gtk.Grid ();
        grid.set_row_spacing (8);
        grid.set_column_spacing (24);
        grid.set_margin_top (18);
        grid.set_margin_bottom (18);
        grid.set_margin_start (18);
        grid.set_margin_end (18);

        for (var i = 0; i < accelerators.length; i++) {
            var accel_label = new Gtk.Label (accelerators[i]);
            accel_label.set_xalign (0.0f);
            accel_label.add_css_class ("dim-label");

            var description_label = new Gtk.Label (descriptions[i]);
            description_label.set_xalign (0.0f);
            description_label.set_hexpand (true);

            grid.attach (accel_label, 0, i, 1, 1);
            grid.attach (description_label, 1, i, 1, 1);
        }

        this.present_secondary_window ("Keyboard Shortcuts", grid, 360);
    }

    /**
     * 用一个临时的非模态窗口承载辅助内容。
     *
     * 窗口以主窗口为 transient 父窗口，关闭后由 GTK 销毁。
     */
    private void present_secondary_window (string title, Gtk.Widget content, int width) {
        var window = new Gtk.Window ();
        window.set_title (title);
        window.set_default_size (width, -1);
        window.set_resizable (false);

        ImageP.Window? parent = this.window;
        if (parent != null) {
            window.set_transient_for (parent);
        }

        var header = new Adw.HeaderBar ();

        var toolbar = new Adw.ToolbarView ();
        toolbar.add_top_bar (header);
        toolbar.set_content (content);

        window.set_child (toolbar);
        window.present ();
    }
}

}