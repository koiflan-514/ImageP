/* window.vala
 *
 * Copyright (c) 2026 ImageP contributors
 *
 * SPDX-License-Identifier: MIT
 */

namespace ImageP {

/**
 * ImageP 的主窗口。
 *
 * v0.1 开发第一阶段只提供可编译骨架：构造时建立 3.1 节的控件树并保持空状态，
 * 图片打开与导航逻辑由后续阶段实现。公开签名与 ARCHITECTURE.md 第 4.3 节一致。
 */
public class Window : Adw.ApplicationWindow {

    /** 当前目录的图片列表。 */
    public ImageP.ImageList image_list {
        get { return this.list; }
    }

    /** 当前窗口使用的异步图片加载器。 */
    public ImageP.ImageLoader image_loader {
        get { return this.loader; }
    }

    /** 画布控件；负责纹理绘制与缩放。 */
    public ImageP.ImageView image_view {
        get { return this.view; }
    }

    private ImageP.ImageList list = new ImageP.ImageList ();
    private ImageP.ImageLoader loader = new ImageP.ImageLoader ();
    private ImageP.ImageView view = new ImageP.ImageView ();

    private Adw.ToastOverlay toast_overlay = new Adw.ToastOverlay ();
    private Gtk.Label status_label = new Gtk.Label ("No image");

    /**
     * 创建主窗口并组装控件树。
     *
     * 不加载任何图片；打开文件由 %open_files 触发。
     *
     * @param app 所属应用
     */
    public Window (ImageP.Application app) {
        Object (application: app,
                title: "ImageP",
                default_width: 980,
                default_height: 680);

        this.build_ui ();
        this.setup_actions ();
    }

    /**
     * 打开文件集合：取第一个文件，重建列表并加载。
     *
     * 骨架阶段仅记录请求，不执行枚举或解码。
     *
     * @param files 候选文件；空数组时为空操作
     */
    public void open_files (GLib.File[] files) {
        if (files.length == 0) {
            return;
        }

        // TODO: 重建 ImageList 并异步加载第一个文件（ARCHITECTURE 5.1）。
        debug ("open_files is not implemented yet: %s",
               files[0].get_parse_name ());
    }

    /**
     * 以 toast 呈现非致命错误。
     *
     * @param message 面向用户的错误文案；空字符串忽略
     */
    public void show_error (string message) {
        if (message == "") {
            return;
        }

        var toast = new Adw.Toast (message);
        this.toast_overlay.add_toast (toast);
    }

    /**
     * 前进到下一张图片。
     *
     * 骨架阶段为空操作；后续阶段将通过 %ImageP.ImageList.next 实现。
     */
    public void next_image () {
        // TODO: 调用 ImageList.next() 并在索引变化时加载新文件。
    }

    /**
     * 后退到上一张图片。
     *
     * 骨架阶段为空操作；后续阶段将通过 %ImageP.ImageList.previous 实现。
     */
    public void previous_image () {
        // TODO: 调用 ImageList.previous() 并在索引变化时加载新文件。
    }

    /**
     * 注册 win.* action。
     *
     * 骨架阶段打开与导航为空操作；缩放与全屏动作直接转发给画布和窗口。
     */
    private void setup_actions () {
        var open_action = new GLib.SimpleAction ("open", null);
        open_action.activate.connect (this.on_open_activated);
        this.add_action (open_action);

        var next_action = new GLib.SimpleAction ("next", null);
        next_action.activate.connect (this.on_next_activated);
        this.add_action (next_action);

        var previous_action = new GLib.SimpleAction ("previous", null);
        previous_action.activate.connect (this.on_previous_activated);
        this.add_action (previous_action);

        var zoom_in_action = new GLib.SimpleAction ("zoom-in", null);
        zoom_in_action.activate.connect (this.on_zoom_in_activated);
        this.add_action (zoom_in_action);

        var zoom_out_action = new GLib.SimpleAction ("zoom-out", null);
        zoom_out_action.activate.connect (this.on_zoom_out_activated);
        this.add_action (zoom_out_action);

        var zoom_fit_action = new GLib.SimpleAction ("zoom-fit", null);
        zoom_fit_action.activate.connect (this.on_zoom_fit_activated);
        this.add_action (zoom_fit_action);

        var zoom_original_action = new GLib.SimpleAction ("zoom-original", null);
        zoom_original_action.activate.connect (this.on_zoom_original_activated);
        this.add_action (zoom_original_action);

        var fullscreen_action = new GLib.SimpleAction ("fullscreen", null);
        fullscreen_action.activate.connect (this.on_fullscreen_activated);
        this.add_action (fullscreen_action);
    }

    private void on_open_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        // TODO: 使用 Gtk.FileDialog 选择单个图片后调用 open_files()。
        debug ("win.open is not implemented yet");
    }

    private void on_next_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        this.next_image ();
    }

    private void on_previous_activated (GLib.SimpleAction action,
                                        GLib.Variant? parameter) {
        this.previous_image ();
    }

    private void on_zoom_in_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        this.image_view.zoom_in ();
    }

    private void on_zoom_out_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        this.image_view.zoom_out ();
    }

    private void on_zoom_fit_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        this.image_view.zoom_fit ();
    }

    private void on_zoom_original_activated (GLib.SimpleAction action,
                                             GLib.Variant? parameter) {
        this.image_view.zoom_original ();
    }

    private void on_fullscreen_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        if (this.is_fullscreen ()) {
            this.unfullscreen ();
        } else {
            this.fullscreen ();
        }
    }

    /**
     * 组装 HeaderBar、画布、状态条与 toast 覆盖层。
     */
    private void build_ui () {
        this.view.set_hexpand (true);
        this.view.set_vexpand (true);

        var toolbar = new Adw.ToolbarView ();
        toolbar.add_top_bar (this.build_header_bar ());
        toolbar.set_content (this.view);
        toolbar.add_bottom_bar (this.build_status_bar ());

        this.toast_overlay.set_child (toolbar);
        this.set_content (this.toast_overlay);
    }

    private Gtk.Widget build_header_bar () {
        var header = new Adw.HeaderBar ();

        var open_button = new Gtk.Button.from_icon_name ("folder-open-symbolic");
        open_button.set_tooltip_text ("Open file");
        open_button.set_action_name ("win.open");
        header.pack_start (open_button);

        var previous_button = new Gtk.Button.from_icon_name ("go-previous-symbolic");
        previous_button.set_tooltip_text ("Previous image");
        previous_button.set_action_name ("win.previous");
        previous_button.set_sensitive (false);

        var next_button = new Gtk.Button.from_icon_name ("go-next-symbolic");
        next_button.set_tooltip_text ("Next image");
        next_button.set_action_name ("win.next");
        next_button.set_sensitive (false);

        var navigation_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        navigation_box.add_css_class ("linked");
        navigation_box.append (previous_button);
        navigation_box.append (next_button);
        header.pack_start (navigation_box);

        var zoom_out_button = new Gtk.Button.from_icon_name ("zoom-out-symbolic");
        zoom_out_button.set_tooltip_text ("Zoom out");
        zoom_out_button.set_action_name ("win.zoom-out");
        zoom_out_button.set_sensitive (false);

        var zoom_in_button = new Gtk.Button.from_icon_name ("zoom-in-symbolic");
        zoom_in_button.set_tooltip_text ("Zoom in");
        zoom_in_button.set_action_name ("win.zoom-in");
        zoom_in_button.set_sensitive (false);

        var zoom_fit_button = new Gtk.Button.from_icon_name ("zoom-fit-best-symbolic");
        zoom_fit_button.set_tooltip_text ("Fit to window");
        zoom_fit_button.set_action_name ("win.zoom-fit");
        zoom_fit_button.set_sensitive (false);

        var zoom_original_button = new Gtk.Button.with_label ("1:1");
        zoom_original_button.set_tooltip_text ("Original size");
        zoom_original_button.set_action_name ("win.zoom-original");
        zoom_original_button.set_sensitive (false);

        var zoom_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        zoom_box.add_css_class ("linked");
        zoom_box.append (zoom_out_button);
        zoom_box.append (zoom_in_button);
        zoom_box.append (zoom_fit_button);
        zoom_box.append (zoom_original_button);
        header.pack_end (zoom_box);

        header.pack_end (this.build_menu_button ());
        return header;
    }

    private Gtk.Widget build_menu_button () {
        var menu = new GLib.Menu ();
        menu.append ("Fullscreen", "win.fullscreen");
        menu.append ("Keyboard Shortcuts", "app.shortcuts");
        menu.append ("About ImageP", "app.about");
        menu.append ("Quit", "app.quit");

        var menu_button = new Gtk.MenuButton ();
        menu_button.set_icon_name ("open-menu-symbolic");
        menu_button.set_tooltip_text ("Main menu");
        menu_button.set_menu_model (menu);
        return menu_button;
    }

    private Gtk.Widget build_status_bar () {
        this.status_label.set_xalign (0.0f);
        this.status_label.set_hexpand (true);
        this.status_label.set_ellipsize (Pango.EllipsizeMode.END);
        this.status_label.add_css_class ("dim-label");
        this.status_label.set_margin_top (6);
        this.status_label.set_margin_bottom (6);
        this.status_label.set_margin_start (12);
        this.status_label.set_margin_end (12);

        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        bar.append (this.status_label);
        return bar;
    }
}

}