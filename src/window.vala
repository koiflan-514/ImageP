// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

namespace ImageP {

/**
 * 一次加载回调的结果分类。
 *
 * 取消可能来自 %ImageP.LoaderError.CANCELLED，也可能由 Vala async/GTask
 * 机制以 %GLib.IOError.CANCELLED 抛出；两者都必须与真正失败区分开。仅供
 * %Window 内部使用。
 */
internal class WindowLoadOutcome : GLib.Object {

    /** 成功时的解码结果；失败或取消时为 null。 */
    public ImageP.LoadResult? result = null;

    /** 是否为静默取消。 */
    public bool is_cancelled = false;

    /** 是否为需要提示的加载失败。 */
    public bool is_failed = false;
}

/**
 * ImageP 的主窗口。
 *
 * 窗口按 ARCHITECTURE.md 3.1 组装 HeaderBar、画布与状态条，并协调
 * %ImageP.ImageList、%ImageP.ImageLoader 与 %ImageP.ImageView。打开失败时
 * 保留上一次成功显示的图片、列表与状态条，错误以非阻塞 toast 呈现。
 */
public class Window : Adw.ApplicationWindow {

    /** toast 默认停留秒数，与 SPEC FR-10 一致。 */
    private const uint TOAST_TIMEOUT_SECONDS = 3;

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
    private Gtk.HeaderBar header_bar = new Gtk.HeaderBar ();
    private Gtk.Box status_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
    private Gtk.Overlay content_overlay = new Gtk.Overlay ();
    private Gtk.Box empty_state = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);

    private Gtk.Label file_label = new Gtk.Label (_ ("No image"));
    private Gtk.Label index_label = new Gtk.Label ("");
    private Gtk.Label dimensions_label = new Gtk.Label ("");
    private Gtk.Label size_label = new Gtk.Label ("");
    private Gtk.Label format_label = new Gtk.Label ("");

    private Gtk.Button zoom_in_button = new Gtk.Button.from_icon_name ("zoom-in-symbolic");
    private Gtk.Button zoom_out_button = new Gtk.Button.from_icon_name ("zoom-out-symbolic");
    private Gtk.Button zoom_fit_button = new Gtk.Button.from_icon_name ("zoom-fit-best-symbolic");
    private Gtk.Button zoom_original_button = new Gtk.Button.with_label ("1:1");

    private GLib.SimpleAction next_action = new GLib.SimpleAction ("next", null);
    private GLib.SimpleAction previous_action = new GLib.SimpleAction ("previous", null);
    private GLib.SimpleAction zoom_in_action = new GLib.SimpleAction ("zoom-in", null);
    private GLib.SimpleAction zoom_out_action = new GLib.SimpleAction ("zoom-out", null);
    private GLib.SimpleAction zoom_fit_action = new GLib.SimpleAction ("zoom-fit", null);
    private GLib.SimpleAction zoom_original_action =
        new GLib.SimpleAction ("zoom-original", null);

    private GLib.Cancellable? cancellable = null;
    private bool is_closed = false;
    /* 最近一次成功显示的图片名，用于动图帧失败 toast。 */
    private string current_name = "";

    /* 等待 "image painted" 标记的一次性 after_paint 订阅。 */
    private Gdk.FrameClock? paint_clock = null;
    private ulong paint_handler = 0;

    /**
     * 创建主窗口并组装控件树。
     *
     * 不加载任何图片；打开文件由 %open_files 触发。构造时同时注册
     * win.* action、快捷键、拖放目标与信号处理器。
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
        this.setup_drop_target ();
        this.install_pause_controller ();
        this.connect_signals ();
        this.update_action_sensitivity ();
        this.on_zoom_changed (this.view.zoom);

        /* 可测试性标记：首个绘制帧完成（TESTING.md L3 的 P-01 依赖此标记）。 */
        this.add_tick_callback (this.on_startup_frame);
    }

    private bool on_startup_frame (Gtk.Widget widget, Gdk.FrameClock frame_clock) {
        ImageP.Window.emit_benchmark_marker ("startup: first frame");
        return false;
    }

    private bool on_image_frame (Gtk.Widget widget, Gdk.FrameClock frame_clock) {
        ImageP.Window.emit_benchmark_marker ("image ready");
        /* "image ready" 发生在 tick 阶段；真实上屏要等同一帧的 after_paint。 */
        this.watch_after_paint (frame_clock);
        return false;
    }

    /**
     * 订阅下一帧的 after_paint，输出一次性 "image painted" 标记。
     *
     * after_paint 在绘制提交后发出，是比 tick 阶段更接近真实上屏的口径。
     * 同一时刻只保留一个订阅；连续导航时后一帧会替换前一帧未触发的订阅。
     */
    private void watch_after_paint (Gdk.FrameClock frame_clock) {
        this.clear_after_paint ();

        this.paint_clock = frame_clock;
        this.paint_handler = frame_clock.after_paint.connect (this.on_image_paint);
    }

    private void on_image_paint () {
        this.clear_after_paint ();
        ImageP.Window.emit_benchmark_marker ("image painted");
    }

    private void clear_after_paint () {
        if (this.paint_clock != null && this.paint_handler != 0) {
            this.paint_clock.disconnect (this.paint_handler);
        }

        this.paint_clock = null;
        this.paint_handler = 0;
    }

    /**
     * 仅在显式设置 G_MESSAGES_DEBUG 时输出 L3 计时标记到 stderr。
     *
     * GTK 初始化会关闭 GLib 的 debug 输出，因此这里直接写 stderr，保证
     * TESTING.md 的 imagep-wait-log.sh 能稳定捕获标记。
     */
    private static void emit_benchmark_marker (string marker) {
        if (GLib.Environment.get_variable ("G_MESSAGES_DEBUG") != null) {
            stderr.printf ("%s\n", marker);
        }
    }

    /**
     * 打开文件集合：取第一个文件，重建列表并加载。
     *
     * 列表先在一个临时 %ImageP.ImageList 上构建，只有解码成功后才替换当前
     * 列表；因此打开失败不会破坏已有图片、索引与状态条。
     *
     * @param files 候选文件；空数组时为空操作
     */
    public void open_files (GLib.File[] files) {
        if (files.length == 0) {
            return;
        }

        this.begin_open (files[0]);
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
        toast.set_timeout (ImageP.Window.TOAST_TIMEOUT_SECONDS);
        this.toast_overlay.add_toast (toast);
    }

    /**
     * 前进到下一张图片。
     *
     * 无图片时为空操作；索引变化后加载新的 current_file。
     */
    public void next_image () {
        this.navigate (true);
    }

    /**
     * 后退到上一张图片。
     *
     * 无图片时为空操作；索引变化后加载新的 current_file。
     */
    public void previous_image () {
        this.navigate (false);
    }

    /**
     * 组装 HeaderBar、画布、空状态、状态条与 toast 覆盖层。
     */
    private void build_ui () {
        this.view.set_hexpand (true);
        this.view.set_vexpand (true);

        /* §4.4 允许 Window 在画布上叠加空状态提示。 */
        this.content_overlay.set_child (this.view);
        this.content_overlay.add_overlay (this.build_empty_state ());

        var toolbar = new Adw.ToolbarView ();
        toolbar.add_top_bar (this.build_header_bar ());
        toolbar.set_content (this.content_overlay);
        toolbar.add_bottom_bar (this.build_status_bar ());

        this.toast_overlay.set_child (toolbar);
        this.set_content (this.toast_overlay);

        this.update_empty_status ();
    }

    private Gtk.Widget build_header_bar () {
        var open_button = new Gtk.Button.from_icon_name ("folder-open-symbolic");
        open_button.set_tooltip_text (_ ("Open file (Ctrl+O)"));
        open_button.set_action_name ("win.open");
        this.header_bar.pack_start (open_button);

        var previous_button = new Gtk.Button.from_icon_name ("go-previous-symbolic");
        previous_button.set_tooltip_text (_ ("Previous image (Left)"));
        previous_button.set_action_name ("win.previous");

        var next_button = new Gtk.Button.from_icon_name ("go-next-symbolic");
        next_button.set_tooltip_text (_ ("Next image (Right)"));
        next_button.set_action_name ("win.next");

        var navigation_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        navigation_box.add_css_class ("linked");
        navigation_box.append (previous_button);
        navigation_box.append (next_button);
        this.header_bar.pack_start (navigation_box);

        this.zoom_out_button.set_action_name ("win.zoom-out");
        this.zoom_in_button.set_action_name ("win.zoom-in");
        this.zoom_fit_button.set_action_name ("win.zoom-fit");
        this.zoom_original_button.set_action_name ("win.zoom-original");

        var zoom_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        zoom_box.add_css_class ("linked");
        zoom_box.append (this.zoom_out_button);
        zoom_box.append (this.zoom_in_button);
        zoom_box.append (this.zoom_fit_button);
        zoom_box.append (this.zoom_original_button);
        this.header_bar.pack_end (this.build_menu_button ());
        this.header_bar.pack_end (zoom_box);
        return this.header_bar;
    }

    private Gtk.Widget build_menu_button () {
        var menu = new GLib.Menu ();
        menu.append (_ ("Fullscreen"), "win.fullscreen");
        menu.append (_ ("Keyboard Shortcuts"), "app.shortcuts");
        menu.append (_ ("About ImageP"), "app.about");
        menu.append (_ ("Quit"), "app.quit");

        var menu_button = new Gtk.MenuButton ();
        menu_button.set_icon_name ("open-menu-symbolic");
        menu_button.set_tooltip_text (_ ("Main menu"));
        menu_button.set_menu_model (menu);
        return menu_button;
    }

    private Gtk.Widget build_empty_state () {
        this.empty_state.set_halign (Gtk.Align.CENTER);
        this.empty_state.set_valign (Gtk.Align.CENTER);

        var icon = new Gtk.Image.from_icon_name ("image-x-generic-symbolic");
        icon.set_pixel_size (96);
        icon.add_css_class ("dim-label");
        this.empty_state.append (icon);

        var title = new Gtk.Label (_ ("Open an image to start viewing"));
        title.add_css_class ("title-2");
        this.empty_state.append (title);

        var hint = new Gtk.Label (_ ("Press Ctrl+O or drag an image here"));
        hint.add_css_class ("dim-label");
        this.empty_state.append (hint);

        var open_button = new Gtk.Button.with_label (_ ("Open Image"));
        open_button.set_halign (Gtk.Align.CENTER);
        open_button.set_action_name ("win.open");
        this.empty_state.append (open_button);

        return this.empty_state;
    }

    private Gtk.Widget build_status_bar () {
        this.file_label.set_xalign (0.0f);
        this.file_label.set_hexpand (true);
        this.file_label.set_ellipsize (Pango.EllipsizeMode.END);

        this.index_label.add_css_class ("dim-label");
        this.dimensions_label.add_css_class ("dim-label");
        this.size_label.add_css_class ("dim-label");
        this.format_label.add_css_class ("dim-label");

        this.status_bar.set_margin_top (6);
        this.status_bar.set_margin_bottom (6);
        this.status_bar.set_margin_start (12);
        this.status_bar.set_margin_end (12);
        this.status_bar.append (this.file_label);
        this.status_bar.append (this.index_label);
        this.status_bar.append (this.dimensions_label);
        this.status_bar.append (this.size_label);
        this.status_bar.append (this.format_label);
        return this.status_bar;
    }

    /**
     * 注册 win.* action；导航与缩放动作在无图片时保持禁用。
     */
    private void setup_actions () {
        var open_action = new GLib.SimpleAction ("open", null);
        open_action.activate.connect (this.on_open_activated);
        this.add_action (open_action);

        this.next_action.activate.connect (this.on_next_activated);
        this.previous_action.activate.connect (this.on_previous_activated);
        this.zoom_in_action.activate.connect (this.on_zoom_in_activated);
        this.zoom_out_action.activate.connect (this.on_zoom_out_activated);
        this.zoom_fit_action.activate.connect (this.on_zoom_fit_activated);
        this.zoom_original_action.activate.connect (this.on_zoom_original_activated);

        this.add_action (this.next_action);
        this.add_action (this.previous_action);
        this.add_action (this.zoom_in_action);
        this.add_action (this.zoom_out_action);
        this.add_action (this.zoom_fit_action);
        this.add_action (this.zoom_original_action);

        var fullscreen_action = new GLib.SimpleAction ("fullscreen", null);
        fullscreen_action.activate.connect (this.on_fullscreen_activated);
        this.add_action (fullscreen_action);

        var leave_fullscreen_action = new GLib.SimpleAction ("leave-fullscreen", null);
        leave_fullscreen_action.activate.connect (this.on_leave_fullscreen_activated);
        this.add_action (leave_fullscreen_action);
    }

    /**
     * 在内容区安装 Gdk.FileList 拖放目标；只处理第一个文件。
     */
    private void setup_drop_target () {
        var drop_target = new Gtk.DropTarget (typeof (Gdk.FileList),
                                              Gdk.DragAction.COPY);
        drop_target.drop.connect (this.on_drop);
        this.content_overlay.add_controller (drop_target);
    }

    /**
     * 安装按住 Ctrl 暂停动图的按键控制器。
     *
     * 使用 %Gtk.EventControllerKey 而非加速键：只看修饰键本身，不消费按键，
     * 因此 Ctrl+O / Ctrl+Q 等组合仍由 GTK 加速键正常处理。焦点回到窗口时
     * 重新读取键盘修饰状态，弥补对话框期间丢失 key-release 的情况。
     */
    private void install_pause_controller () {
        var key_controller = new Gtk.EventControllerKey ();
        key_controller.set_propagation_phase (Gtk.PropagationPhase.CAPTURE);
        key_controller.key_pressed.connect (this.on_key_pressed);
        key_controller.key_released.connect (this.on_key_released);
        /* Gtk.Window 以其 ShortcutManager.add_controller 遮蔽 Widget 版本。 */
        ((Gtk.Widget) this).add_controller (key_controller);

        var focus_controller = new Gtk.EventControllerFocus ();
        focus_controller.enter.connect (this.on_window_focus_enter);
        ((Gtk.Widget) this).add_controller (focus_controller);
    }

    private bool on_key_pressed (Gtk.EventControllerKey controller,
                                 uint keyval, uint keycode,
                                 Gdk.ModifierType state) {
        if (ImageP.Window.is_control_key (keyval)) {
            debug ("Pause: Ctrl pressed");
            this.view.paused = true;
        }

        /* 不消费按键：组合键继续传播给应用加速键。 */
        return false;
    }

    private void on_key_released (Gtk.EventControllerKey controller,
                                  uint keyval, uint keycode,
                                  Gdk.ModifierType state) {
        if (ImageP.Window.is_control_key (keyval)) {
            /* 两个 Ctrl 都松开才恢复；直接查询设备状态避免事件顺序歧义。 */
            bool held = ImageP.Window.is_control_held ();
            debug ("Pause: Ctrl released (still held: %s)", held.to_string ());
            this.view.paused = held;
        }
    }

    private void on_window_focus_enter () {
        bool held = ImageP.Window.is_control_held ();
        debug ("Pause: focus entered (Ctrl held: %s)", held.to_string ());
        this.view.paused = held;
    }

    private static bool is_control_key (uint keyval) {
        return keyval == Gdk.Key.Control_L || keyval == Gdk.Key.Control_R;
    }

    private static bool is_control_held () {
        Gdk.Display? display = Gdk.Display.get_default ();
        if (display == null) {
            return false;
        }

        Gdk.Seat? seat = display.get_default_seat ();
        if (seat == null) {
            return false;
        }

        Gdk.Device? keyboard = seat.get_keyboard ();
        if (keyboard == null) {
            return false;
        }

        return (keyboard.get_modifier_state () &
                Gdk.ModifierType.CONTROL_MASK) != 0;
    }

    private void connect_signals () {
        this.view.zoom_changed.connect (this.on_zoom_changed);
        this.view.animation_failed.connect (this.on_animation_failed);
        this.close_request.connect (this.on_close_request);
        this.notify["fullscreened"].connect (this.on_fullscreen_changed);
    }

    private void begin_open (GLib.File file) {
        /* 加载新图先停旧动画循环；不取消在途 glycin 帧请求。 */
        this.view.set_animation (null);
        this.cancel_pending ();

        var request_cancellable = new GLib.Cancellable ();
        this.cancellable = request_cancellable;
        this.open_file.begin (file, request_cancellable);
    }

    /**
     * 打开路径的异步主流程。
     *
     * 目录参数直接报 IO 错误，不交给解码器；列表在临时实例上构建，解码成功
     * 后才提交，确保失败路径保持上一次成功状态。
     */
    internal async void open_file (GLib.File file, GLib.Cancellable request) {
        GLib.FileType file_type = GLib.FileType.UNKNOWN;
        try {
            GLib.FileInfo info = yield file.query_info_async (
                GLib.FileAttribute.STANDARD_TYPE,
                GLib.FileQueryInfoFlags.NONE,
                GLib.Priority.DEFAULT,
                request);
            file_type = info.get_file_type ();
        } catch (GLib.Error e) {
            if (request.is_cancelled () || e is GLib.IOError.CANCELLED) {
                debug ("Open cancelled before enumeration: %s", file.get_parse_name ());
                this.finish_request (request);
                return;
            }

            /* 无法预检时交给加载器归一化并给出统一 toast。 */
            debug ("File type query failed for %s: %s", file.get_parse_name (), e.message);
        }

        if (request.is_cancelled () || this.is_closed) {
            this.finish_request (request);
            return;
        }

        if (file_type == GLib.FileType.DIRECTORY) {
            this.show_error (_ ("Cannot read file: %s").printf (file.get_basename ()));
            this.finish_request (request);
            return;
        }

        var candidate = new ImageP.ImageList ();
        bool is_list_ready = false;
        GLib.File target = file;
        try {
            bool is_listed = yield candidate.open (file, request);
            is_list_ready = true;
            GLib.File? listed_file = candidate.current_file;
            if (is_listed && listed_file != null) {
                target = listed_file;
            }
        } catch (GLib.Error e) {
            if (request.is_cancelled () || e is GLib.IOError.CANCELLED) {
                debug ("List open cancelled for %s", file.get_parse_name ());
                this.finish_request (request);
                return;
            }

            warning ("Failed to enumerate directory for “%s”: %s",
                     file.get_parse_name (), e.message);
            /* 契约要求降级为单文件列表；此路径由 ImageList 内部处理。 */
        }

        if (request.is_cancelled () || this.is_closed) {
            this.finish_request (request);
            return;
        }

        ImageP.WindowLoadOutcome outcome = yield this.load_file (target, request);
        if (outcome.result == null) {
            /* 打开失败或取消：不提交临时列表，保留上一次成功状态。 */
            this.finish_request (request);
            return;
        }

        if (request.is_cancelled () || this.is_closed) {
            this.finish_request (request);
            return;
        }

        if (is_list_ready) {
            this.list = candidate;
        }

        this.apply_result (outcome.result, target);
        this.finish_request (request);
    }

    private void navigate (bool forward) {
        if (!this.view.has_image) {
            return;
        }

        bool moved = forward ? this.list.next () : this.list.previous ();
        if (!moved) {
            return;
        }

        GLib.File? file = this.list.current_file;
        if (file == null) {
            return;
        }

        /* 旧动画立即停止调度；迟到帧由 ImageView 按代号丢弃。 */
        this.view.set_animation (null);
        this.cancel_pending ();
        var request_cancellable = new GLib.Cancellable ();
        this.cancellable = request_cancellable;
        this.load_navigation.begin (file, request_cancellable);
    }

    internal async void load_navigation (GLib.File file, GLib.Cancellable request) {
        ImageP.WindowLoadOutcome outcome = yield this.load_file (file, request);
        if (!request.is_cancelled () && !this.is_closed) {
            if (outcome.result != null) {
                this.apply_result (outcome.result, file);
            } else if (outcome.is_failed) {
                /*
                 * 导航失败：索引已经前进，文件名与 i/N 跟随列表；像素元数据
                 * 与画布纹理保留上一次成功加载的内容（SPEC 导航失败条款）。
                 */
                this.update_status_for_failed_navigation (file);
            }
        }

        this.finish_request (request);
    }

    /**
     * 解码单个文件并把错误映射为 toast；取消静默返回。
     *
     * 取消可能来自 %ImageP.LoaderError.CANCELLED，也可能由 Vala async/GTask
     * 以 %GLib.IOError.CANCELLED 抛出；两者均不得提示或修改状态。
     */
    internal async ImageP.WindowLoadOutcome load_file (GLib.File file,
                                                       GLib.Cancellable request) {
        var outcome = new ImageP.WindowLoadOutcome ();

        try {
            ImageP.LoadResult result = yield this.load_raw (file, request);
            if (request.is_cancelled ()) {
                debug ("Discarding cancelled result for %s", file.get_parse_name ());
                outcome.is_cancelled = true;
                return outcome;
            }

            outcome.result = result;
            return outcome;
        } catch (GLib.Error e) {
            if (ImageP.Window.is_cancel_error (e, request)) {
                debug ("Load cancelled for %s", file.get_parse_name ());
                outcome.is_cancelled = true;
                return outcome;
            }

            warning ("Failed to load “%s”: %s", file.get_parse_name (), e.message);
            this.show_load_error (file, e);
            outcome.is_failed = true;
            return outcome;
        }
    }

    /**
     * 把加载器的错误域统一为 GLib.Error，以便同时捕获 LoaderError 与
     * Vala async/GTask 可能泄漏的 GLib.IOError.CANCELLED。
     */
    private async ImageP.LoadResult load_raw (GLib.File file,
                                              GLib.Cancellable request)
                                              throws GLib.Error {
        return yield this.loader.load (file, request);
    }

    private static bool is_cancel_error (GLib.Error error, GLib.Cancellable request) {
        return request.is_cancelled () ||
               error is ImageP.LoaderError.CANCELLED ||
               error is GLib.IOError.CANCELLED;
    }

    private void show_load_error (GLib.File file, GLib.Error error) {
        if (this.is_closed) {
            return;
        }

        if (error is ImageP.LoaderError.IO || error is GLib.IOError) {
            this.show_error (_ ("Cannot read file: %s").printf (file.get_basename ()));
        } else if (error is ImageP.LoaderError.UNSUPPORTED_FORMAT) {
            this.show_error (_ ("Unsupported image format: %s").printf (file.get_basename ()));
        } else {
            this.show_error (_ ("Failed to decode image: %s").printf (file.get_basename ()));
        }
    }

    private void apply_result (ImageP.LoadResult result, GLib.File file) {
        debug ("Applied image: %s", file.get_basename ());
        this.current_name = file.get_basename () ?? "";
        this.view.texture = result.texture;
        /* 同值写入让 FIT 依据新纹理重算；ORIGINAL/FREE 保持既有语义。 */
        this.view.zoom_mode = this.view.zoom_mode;

        ImageP.Animation? animation = result.animation;
        if (result.is_animated && animation != null) {
            this.view.set_animation (animation);
        } else {
            /* 静态图（含无 glycin 构建的动图首帧）不启动帧循环。 */
            this.view.set_animation (null);
        }

        this.update_status (result, file);
        this.empty_state.set_visible (false);
        this.update_action_sensitivity ();

        /* 可测试性标记：新纹理的首个绘制帧（TESTING.md L3 的 P-02 依赖此标记）。 */
        this.add_tick_callback (this.on_image_frame);
    }

    /**
     * 用 LoadResult 的原始元数据刷新状态条。
     *
     * 尺寸与格式来自解码器，绝不使用 ImageView 的缩放值。
     */
    private void update_status (ImageP.LoadResult result, GLib.File file) {
        this.file_label.set_text (file.get_basename ());

        int index = this.list.current_index;
        int count = this.list.count;
        if (index < 0 || count <= 0) {
            this.index_label.set_text ("1/1");
        } else {
            this.index_label.set_text ("%d/%d".printf (index + 1, count));
        }

        this.dimensions_label.set_text ("%d×%d".printf (result.width, result.height));
        this.size_label.set_text (ImageP.Window.format_file_size (result.file_size));
        this.format_label.set_text (result.format_name.up ());
        this.set_status_fields_visible (true);
    }

    /**
     * 导航解码失败时刷新文件名与 i/N，保留最后一次成功的像素元数据。
     *
     * 画布纹理、W×H、文件大小与格式仍来自上一次成功的 %ImageP.LoadResult；
     * 只有列表位置与当前文件名前进到失败文件。
     */
    private void update_status_for_failed_navigation (GLib.File file) {
        this.file_label.set_text (file.get_basename ());

        int index = this.list.current_index;
        int count = this.list.count;
        if (index < 0 || count <= 0) {
            this.index_label.set_text ("1/1");
        } else {
            this.index_label.set_text ("%d/%d".printf (index + 1, count));
        }

        this.set_status_fields_visible (true);
    }

    private void update_empty_status () {
        this.file_label.set_text (_ ("No image"));
        this.index_label.set_text ("");
        this.dimensions_label.set_text ("");
        this.size_label.set_text ("");
        this.format_label.set_text ("");
        this.set_status_fields_visible (false);
    }

    private void set_status_fields_visible (bool is_visible) {
        this.index_label.set_visible (is_visible);
        this.dimensions_label.set_visible (is_visible);
        this.size_label.set_visible (is_visible);
        this.format_label.set_visible (is_visible);
    }

    /**
     * 把字节数格式化为 1024 进制的人类可读文本。
     *
     * 不足 1 KB 显示字节数，其余保留一位小数。
     */
    private static string format_file_size (int64 file_size) {
        if (file_size < 1024) {
            return file_size.to_string () + " B";
        }

        double kilobytes = file_size / 1024.0;
        if (kilobytes < 1024.0) {
            return "%.1f KB".printf (kilobytes);
        }

        double megabytes = kilobytes / 1024.0;
        if (megabytes < 1024.0) {
            return "%.1f MB".printf (megabytes);
        }

        return "%.1f GB".printf (megabytes / 1024.0);
    }

    private void update_action_sensitivity () {
        bool has_image = this.view.has_image;
        bool can_navigate = has_image && this.list.count > 1;

        this.next_action.set_enabled (can_navigate);
        this.previous_action.set_enabled (can_navigate);
        this.zoom_in_action.set_enabled (has_image);
        this.zoom_out_action.set_enabled (has_image);
        this.zoom_fit_action.set_enabled (has_image);
        this.zoom_original_action.set_enabled (has_image);
    }

    private void cancel_pending () {
        if (this.cancellable != null) {
            this.cancellable.cancel ();
            this.cancellable = null;
        }

        this.loader.cancel ();
    }

    private void finish_request (GLib.Cancellable request) {
        if (this.cancellable == request) {
            this.cancellable = null;
        }
    }

    private void update_fullscreen_chrome () {
        bool is_fullscreen = this.is_fullscreen ();
        this.header_bar.set_visible (!is_fullscreen);
        this.status_bar.set_visible (!is_fullscreen);
    }

    internal async void present_open_dialog () {
        debug ("Opening file dialog");
        var images_filter = new Gtk.FileFilter ();
        images_filter.set_filter_name (_ ("Images"));
        foreach (string mime_type in ImageP.ImageLoader.supported_mime_types ()) {
            images_filter.add_mime_type (mime_type);
        }

        var all_filter = new Gtk.FileFilter ();
        all_filter.set_filter_name (_ ("All files"));
        all_filter.add_pattern ("*");

        var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
        filters.append (images_filter);
        filters.append (all_filter);

        var dialog = new Gtk.FileDialog ();
        dialog.set_title (_ ("Open Image"));
        dialog.set_modal (true);
        dialog.set_filters (filters);
        dialog.set_default_filter (images_filter);

        try {
            GLib.File? file = yield dialog.open (this, null);
            if (this.is_closed) {
                return;
            }

            if (file != null) {
                this.open_files ({ file });
            }
        } catch (GLib.Error e) {
            if (e is Gtk.DialogError.DISMISSED || e is Gtk.DialogError.CANCELLED) {
                debug ("Open dialog dismissed");
                return;
            }

            warning ("Open dialog failed: %s", e.message);
            if (!this.is_closed) {
                this.show_error (_ ("Cannot open file chooser"));
            }
        }
    }

    private void on_open_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        this.present_open_dialog.begin ();
    }

    private void on_next_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        this.next_image ();
    }

    private void on_previous_activated (GLib.SimpleAction action,
                                        GLib.Variant? parameter) {
        this.previous_image ();
    }

    private void on_zoom_in_activated (GLib.SimpleAction action,
                                       GLib.Variant? parameter) {
        if (this.view.has_image) {
            this.view.zoom_in ();
        }
    }

    private void on_zoom_out_activated (GLib.SimpleAction action,
                                        GLib.Variant? parameter) {
        if (this.view.has_image) {
            this.view.zoom_out ();
        }
    }

    private void on_zoom_fit_activated (GLib.SimpleAction action,
                                        GLib.Variant? parameter) {
        if (this.view.has_image) {
            this.view.zoom_fit ();
        }
    }

    private void on_zoom_original_activated (GLib.SimpleAction action,
                                             GLib.Variant? parameter) {
        if (this.view.has_image) {
            this.view.zoom_original ();
        }
    }

    private void on_fullscreen_activated (GLib.SimpleAction action,
                                          GLib.Variant? parameter) {
        if (this.is_fullscreen ()) {
            this.unfullscreen ();
        } else {
            this.fullscreen ();
        }

        this.update_fullscreen_chrome ();
    }

    private void on_leave_fullscreen_activated (GLib.SimpleAction action,
                                                GLib.Variant? parameter) {
        if (!this.is_fullscreen ()) {
            return;
        }

        this.unfullscreen ();
        this.update_fullscreen_chrome ();
    }

    private bool on_drop (Gtk.DropTarget target, GLib.Value value,
                          double x, double y) {
        Gdk.FileList? file_list = (Gdk.FileList) value;
        if (file_list == null) {
            return false;
        }

        GLib.SList<weak GLib.File> files = file_list.get_files ();
        if (files == null || files.length () == 0) {
            return false;
        }

        GLib.File selected = files.nth_data (0);
        this.open_files ({ selected });
        return true;
    }

    private void on_animation_failed () {
        if (this.is_closed) {
            return;
        }

        string name = this.current_name;
        this.show_error (_ ("Failed to decode animation frame: %s").printf (name));
    }

    private void on_zoom_changed (double zoom) {
        debug ("Zoom changed: %.4f", zoom);
        string percentage = "%d%%".printf ((int) (zoom * 100.0 + 0.5));
        this.zoom_in_button.set_tooltip_text (_ ("Zoom in (%s)").printf (percentage));
        this.zoom_out_button.set_tooltip_text (_ ("Zoom out (%s)").printf (percentage));
        this.zoom_fit_button.set_tooltip_text (_ ("Fit to window (%s)").printf (percentage));
        this.zoom_original_button.set_tooltip_text (
            _ ("Original size (%s)").printf (percentage));
    }

    private void on_fullscreen_changed (GLib.Object sender, GLib.ParamSpec spec) {
        debug ("Fullscreen: %s", this.is_fullscreen () ? "on" : "off");
        this.update_fullscreen_chrome ();
    }

    private bool on_close_request () {
        this.is_closed = true;
        this.clear_after_paint ();
        this.view.set_animation (null);
        this.cancel_pending ();
        return false;
    }
}

}