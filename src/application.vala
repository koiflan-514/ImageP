// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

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
        this.install_accels ();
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
     * 注册 app.quit / app.about / app.shortcuts。
     *
     * 对应快捷键由 %install_accels 在应用启动时统一注册。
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
     * 以应用加速器安装 SPEC FR-12 的全部快捷键。
     *
     * 使用 Gtk.Application.set_accels_for_action 而不是手工向窗口添加
     * ShortcutController：前者由 GTK 按窗口生命周期管理控制器，避免
     * 手工控制器在 GtkWindow 的 shortcut-manager flatten 模型中留下
     * 已 unroot、widget 为 NULL 的条目（GTK 4.24 会在按键匹配时崩溃）。
     * win.* 动作随唯一主窗口存在，因此在这里统一注册不产生歧义。
     */
    private void install_accels () {
        ImageP.Application.install_accel (this, "app.quit", { "<Control>q" });
        ImageP.Application.install_accel (this, "app.shortcuts", { "F1" });

        ImageP.Application.install_accel (this, "win.open", { "<Control>o" });
        ImageP.Application.install_accel (this, "win.next",
            { "Right", "Page_Down" });
        ImageP.Application.install_accel (this, "win.previous",
            { "Left", "Page_Up" });
        ImageP.Application.install_accel (this, "win.zoom-in",
            { "plus", "equal" });
        ImageP.Application.install_accel (this, "win.zoom-out", { "minus" });
        ImageP.Application.install_accel (this, "win.zoom-original", { "1" });
        ImageP.Application.install_accel (this, "win.zoom-fit", { "0", "f" });
        ImageP.Application.install_accel (this, "win.fullscreen", { "F11" });
        ImageP.Application.install_accel (this, "win.leave-fullscreen",
            { "Escape" });
    }

    /*
     * C 侧包装把 Vala 生成的 gchar ** 转为 GTK 期望的
     * const char * const *，避免 valac 0.56 绑定的指针限定警告。
     */
    [CCode (cname = "imagep_application_set_accels_for_action")]
    private static extern void install_accel (
        Gtk.Application application,
        string action,
        [CCode (array_length = false, array_null_terminated = true)] string[] accels);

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

        var version_label = new Gtk.Label (
            _ ("Version %s").printf (ImageP.VERSION));
        version_label.add_css_class ("dim-label");
        content.append (version_label);

        var summary_label = new Gtk.Label (_ ("A lightweight image viewer for Wayland."));
        summary_label.set_wrap (true);
        summary_label.set_justify (Gtk.Justification.CENTER);
        content.append (summary_label);

        var id_label = new Gtk.Label ("io.github.imagep.ImageP");
        id_label.add_css_class ("dim-label");
        id_label.set_selectable (true);
        content.append (id_label);

        var license_label = new Gtk.Label (
            _ ("Licensed under the GNU General Public License v3.0 or later."));
        license_label.add_css_class ("dim-label");
        content.append (license_label);

        this.present_secondary_window (_ ("About ImageP"), content, 380);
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
            _ ("Open file"),
            _ ("Next image"),
            _ ("Previous image"),
            _ ("Zoom in"),
            _ ("Zoom out"),
            _ ("Original size (100%)"),
            _ ("Fit to window"),
            _ ("Toggle fullscreen"),
            _ ("Leave fullscreen"),
            _ ("Keyboard shortcuts"),
            _ ("Quit"),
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

        this.present_secondary_window (_ ("Keyboard Shortcuts"), grid, 360);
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