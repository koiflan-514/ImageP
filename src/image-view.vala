// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

namespace ImageP {

/**
 * 缩放模式。
 */
public enum ZoomMode {
    /** 适应窗口；默认不放大超过 100%。 */
    FIT,
    /** 原始大小，固定 1.0。 */
    ORIGINAL,
    /** 用户自由缩放。 */
    FREE
}

/**
 * 图片画布控件。
 *
 * 负责单张纹理的绘制、缩放与平移状态机以及鼠标/触摸手势。缩放模型为
 * `screen = image_point * zoom + centering + pan`：图像在视口中按缩放后的
 * 尺寸居中，%pan_x / %pan_y 表示相对居中位置的用户平移量，图像小于视口时
 * 恒为 0。
 */
public class ImageView : Gtk.Widget {

    /** 缩放下限，与 SPEC FR-05 一致。 */
    public const double MIN_ZOOM = 0.05;

    /** 缩放上限，与 SPEC FR-05 一致。 */
    public const double MAX_ZOOM = 32.0;

    /** 一次滚轮/快捷键缩放的固定倍率，与 SPEC FR-05 一致。 */
    private const double ZOOM_STEP = 1.2;

    /** 当前纹理；null 表示空状态。 */
    public Gdk.Texture? texture {
        get { return this.current_texture; }
        set {
            this.current_texture = value;
            this.current_pan_x = 0.0;
            this.current_pan_y = 0.0;
            this.clamp_pan ();
            this.queue_resize ();
            this.queue_draw ();
        }
    }

    /** 当前缩放值；写入时钳制到 [0.05, 32.0]，且不改变缩放模式。 */
    public double zoom {
        get { return this.current_zoom; }
        set { this.commit_zoom (value); }
    }

    /** 当前缩放模式；写入会按模式语义重算缩放。 */
    public ImageP.ZoomMode zoom_mode {
        get { return this.current_zoom_mode; }
        set { this.set_zoom_mode_internal (value); }
    }

    /** FIT 模式是否允许放大超过 1.0；默认 false。 */
    public bool allow_upscale {
        get { return this.upscale_allowed; }
        set {
            if (this.upscale_allowed == value) {
                return;
            }

            this.upscale_allowed = value;
            if (this.current_zoom_mode == ImageP.ZoomMode.FIT) {
                this.recompute_fit ();
            }
        }
    }

    /** 当前是否存在可绘制纹理。 */
    public bool has_image {
        get { return this.current_texture != null; }
    }

    /** 水平平移偏移（相对居中位置）；图像小于视口时为 0。 */
    public double pan_x {
        get { return this.current_pan_x; }
    }

    /** 垂直平移偏移（相对居中位置）；图像小于视口时为 0。 */
    public double pan_y {
        get { return this.current_pan_y; }
    }

    /**
     * true 冻结当前帧并暂停调度；保留已预取帧，帧请求不受影响。
     *
     * 静态图无效果。暂停期间不保留待触发的帧定时器。
     */
    public bool paused {
        get { return this.paused_state; }
        set { this.apply_paused (value); }
    }

    /** 帧请求失败（非取消）；当前帧保持不变。 */
    public signal void animation_failed ();

    /** 播放侧帧延迟下限（微秒），防止 100fps 级动图解码跟不上。 */
    private const int64 MIN_FRAME_DELAY_US = 20000;

    private Gdk.Texture? current_texture = null;
    private double current_zoom = 1.0;
    private ImageP.ZoomMode current_zoom_mode = ImageP.ZoomMode.FIT;
    private bool upscale_allowed = false;
    private double current_pan_x = 0.0;
    private double current_pan_y = 0.0;
    private int viewport_width = 0;
    private int viewport_height = 0;

    private double drag_base_pan_x = 0.0;
    private double drag_base_pan_y = 0.0;

    private double pinch_base_zoom = 1.0;
    private double pinch_anchor_x = 0.0;
    private double pinch_anchor_y = 0.0;
    private bool pinch_has_anchor = false;

    private Gtk.GestureZoom pinch_gesture = new Gtk.GestureZoom ();

    private double pointer_x = 0.0;
    private double pointer_y = 0.0;
    private bool has_pointer = false;

    /* 动图帧循环状态；所有访问都在主线程。 */
    private ImageP.Animation? animation = null;
    private uint frame_timer_id = 0;
    private uint frame_generation = 0;
    private bool frame_in_flight = false;
    private ImageP.Frame? pending_frame = null;
    private bool frame_deadline_reached = true;
    private int64 frame_delay_us = 0;
    private bool paused_state = false;

    /** 缩放实际变化后发出；参数为钳制后的最终值。 */
    public signal void zoom_changed (double zoom);

    /**
     * 创建空画布并安装手势控制器。
     */
    public ImageView () {
        Object (hexpand: true, vexpand: true);

        this.set_overflow (Gtk.Overflow.HIDDEN);
        this.install_gestures ();
    }

    /**
     * 以视口中心为锚点放大 1.2 倍。
     *
     * 无图片时为空操作。
     */
    public void zoom_in () {
        if (!this.has_image) {
            return;
        }

        this.set_zoom_at (this.current_zoom * ImageP.ImageView.ZOOM_STEP,
                          this.viewport_width / 2.0,
                          this.viewport_height / 2.0);
    }

    /**
     * 以视口中心为锚点缩小 1 / 1.2 倍。
     *
     * 无图片时为空操作。
     */
    public void zoom_out () {
        if (!this.has_image) {
            return;
        }

        this.set_zoom_at (this.current_zoom / ImageP.ImageView.ZOOM_STEP,
                          this.viewport_width / 2.0,
                          this.viewport_height / 2.0);
    }

    /**
     * 切换到 FIT 模式并重算缩放。
     */
    public void zoom_fit () {
        this.set_zoom_mode_internal (ImageP.ZoomMode.FIT);
    }

    /**
     * 切换到 ORIGINAL 模式，缩放固定为 1.0。
     */
    public void zoom_original () {
        this.set_zoom_mode_internal (ImageP.ZoomMode.ORIGINAL);
    }

    /**
     * 以视口坐标 (x, y) 为锚点设置绝对缩放。
     *
     * 方法隐式把模式置为 %ImageP.ZoomMode.FREE；锚点下的图像坐标在缩放
     * 前后保持不动（平移被钳制时以钳制结果为准）。无图片时为空操作。
     *
     * @param zoom 期望缩放值
     * @param x 锚点视口横坐标
     * @param y 锚点视口纵坐标
     */
    public void set_zoom_at (double zoom, double x, double y) {
        if (this.current_texture == null ||
            this.viewport_width <= 0 ||
            this.viewport_height <= 0) {
            return;
        }

        double old_zoom = this.current_zoom;
        double old_offset_x = this.centering_offset_x (old_zoom) + this.current_pan_x;
        double old_offset_y = this.centering_offset_y (old_zoom) + this.current_pan_y;
        double anchor_image_x = (x - old_offset_x) / old_zoom;
        double anchor_image_y = (y - old_offset_y) / old_zoom;

        this.current_zoom_mode = ImageP.ZoomMode.FREE;

        double new_zoom = ImageP.ImageView.clamp_zoom (zoom, old_zoom);
        this.current_pan_x = x - anchor_image_x * new_zoom -
                             this.centering_offset_x (new_zoom);
        this.current_pan_y = y - anchor_image_y * new_zoom -
                             this.centering_offset_y (new_zoom);
        this.commit_zoom (new_zoom);
    }

    /**
     * 接管动画帧循环；传入 null 停止调度并保留当前纹理。
     *
     * 当前首帧已由 Window 通过 %texture 显示；本方法只预取下一帧并按首帧
     * 延迟启动定时器。帧替换走内部路径，不重置 zoom / pan / zoom_mode。
     *
     * @param animation 动画帧流；null 表示停止
     */
    public void set_animation (ImageP.Animation? animation) {
        this.stop_frame_timer ();
        this.frame_generation++;
        this.animation = animation;
        this.pending_frame = null;
        this.frame_in_flight = false;
        this.frame_deadline_reached = true;
        this.frame_delay_us = 0;

        if (animation == null) {
            return;
        }

        this.frame_delay_us = animation.initial_delay_us;
        /* 首帧正在显示，立即预取下一帧（至多一个在途请求）。 */
        this.request_frame (this.frame_generation);

        if (!this.paused_state && this.frame_delay_us > 0) {
            this.frame_deadline_reached = false;
            this.arm_frame_timer (this.frame_delay_us);
        }
    }

    /**
     * 预取下一帧；同一 Animation 同时至多一个在途请求。
     *
     * 迟到回调按代号丢弃；绝不向 glycin 传 cancellable。
     */
    private void request_frame (uint generation) {
        var anim = this.animation;
        if (anim == null || this.frame_in_flight) {
            return;
        }

        this.frame_in_flight = true;
        anim.next_frame.begin (null, (obj, res) => {
            if (generation != this.frame_generation) {
                /* 旧动画已被替换；结果直接丢弃。 */
                return;
            }

            this.frame_in_flight = false;
            ImageP.Frame frame;
            try {
                frame = anim.next_frame.end (res);
            } catch (GLib.Error e) {
                if (generation != this.frame_generation) {
                    return;
                }

                if (e is ImageP.LoaderError.CANCELLED) {
                    /* 逻辑取消静默：停调度即可，当前帧保持。 */
                    return;
                }

                warning ("Animation frame failed: %s", e.message);
                this.set_animation (null);
                this.animation_failed ();
                return;
            }

            if (generation != this.frame_generation) {
                return;
            }

            if (this.paused_state) {
                /* 暂停时只保留一个已解码预取帧，不启动定时器。 */
                this.pending_frame = frame;
            } else if (this.frame_deadline_reached) {
                this.present_frame (frame);
            } else {
                this.pending_frame = frame;
            }
        });
    }

    /**
     * 替换当前帧纹理：保持 zoom / pan / zoom_mode，不调用公开 texture setter。
     */
    private void apply_frame_texture (Gdk.Texture texture) {
        this.current_texture = texture;
        this.clamp_pan ();
        this.queue_draw ();
        debug ("Animation frame applied (zoom=%.4f pan=%.2f,%.2f)",
               this.current_zoom, this.current_pan_x, this.current_pan_y);
    }

    /**
     * 显示到期帧并继续预取、重新计时。
     */
    private void present_frame (ImageP.Frame frame) {
        var generation = this.frame_generation;

        this.apply_frame_texture (frame.texture);
        this.frame_delay_us = frame.delay_us;

        if (generation != this.frame_generation) {
            return;
        }

        if (this.frame_delay_us <= 0) {
            /* 理论上不会出现（Animation 只在首帧 delay > 0 时创建）。 */
            this.set_animation (null);
            return;
        }

        /* 显示当前帧时预取下一帧。 */
        this.request_frame (generation);

        if (!this.paused_state) {
            this.frame_deadline_reached = false;
            this.arm_frame_timer (this.frame_delay_us);
        }
    }

    /**
     * 按当前帧延迟启动一次性定时器；毫秒四舍五入且下限 20ms。
     */
    private void arm_frame_timer (int64 delay_us) {
        this.stop_frame_timer ();

        int64 clamped = delay_us < ImageP.ImageView.MIN_FRAME_DELAY_US
            ? ImageP.ImageView.MIN_FRAME_DELAY_US
            : delay_us;
        uint milliseconds = (uint) ((clamped + 500) / 1000);
        if (milliseconds < 1) {
            milliseconds = 1;
        }

        var generation = this.frame_generation;
        this.frame_timer_id = GLib.Timeout.add (milliseconds, () => {
            this.frame_timer_id = 0;
            if (generation != this.frame_generation) {
                return false;
            }

            this.on_frame_deadline ();
            return false;
        });
    }

    private void on_frame_deadline () {
        this.frame_deadline_reached = true;

        if (this.paused_state || this.animation == null) {
            return;
        }

        if (this.pending_frame != null) {
            var frame = this.pending_frame;
            this.pending_frame = null;
            this.present_frame (frame);
            return;
        }

        /* 预取尚未完成：回调到达时会因 deadline 已到而立即显示。 */
        if (!this.frame_in_flight) {
            this.request_frame (this.frame_generation);
        }
    }

    private void stop_frame_timer () {
        if (this.frame_timer_id != 0) {
            GLib.Source.remove (this.frame_timer_id);
            this.frame_timer_id = 0;
        }
    }

    private void apply_paused (bool value) {
        if (this.paused_state == value) {
            return;
        }

        this.paused_state = value;
        debug ("Animation paused: %s", value.to_string ());

        if (value) {
            /* 只停定时器；在途请求与已预取帧保留。 */
            this.stop_frame_timer ();
            return;
        }

        if (this.animation == null) {
            return;
        }

        if (this.pending_frame == null && !this.frame_in_flight) {
            this.request_frame (this.frame_generation);
        }

        /* 按当前帧重新计时，不追赶错过的帧。 */
        this.frame_deadline_reached = false;
        this.arm_frame_timer (this.frame_delay_us);
    }

    /**
     * 绘制纹理。
     *
     * 纹理为 null 时不绘制任何内容，空状态提示由窗口负责。绘制变换顺序为
     * 先平移后缩放，使图像坐标 p 映射到 `p * zoom + centering + pan`。
     *
     * @param snapshot 当前帧的快照
     */
    public override void snapshot (Gtk.Snapshot snapshot) {
        Gdk.Texture? texture = this.current_texture;
        if (texture == null ||
            this.viewport_width <= 0 ||
            this.viewport_height <= 0) {
            return;
        }

        double offset_x = this.centering_offset_x (this.current_zoom) +
                          this.current_pan_x;
        double offset_y = this.centering_offset_y (this.current_zoom) +
                          this.current_pan_y;

        var clip_bounds = Graphene.Rect ();
        clip_bounds.init (0.0f, 0.0f,
                          (float) this.viewport_width,
                          (float) this.viewport_height);
        snapshot.push_clip (clip_bounds);

        var texture_bounds = Graphene.Rect ();
        texture_bounds.init (0.0f, 0.0f,
                             (float) texture.get_width (),
                             (float) texture.get_height ());

        snapshot.save ();
        snapshot.translate (Graphene.Point () {
            x = (float) offset_x,
            y = (float) offset_y
        });
        snapshot.scale ((float) this.current_zoom, (float) this.current_zoom);
        snapshot.append_texture (texture, texture_bounds);
        snapshot.restore ();

        snapshot.pop ();
    }

    /**
     * 报告画布的最小与自然尺寸。
     *
     * 画布完全由父容器分配空间，不根据纹理尺寸参与布局；本方法无副作用。
     *
     * @param orientation 查询方向
     * @param for_size 另一方向的可用尺寸
     * @param minimum 最小尺寸
     * @param natural 自然尺寸
     * @param minimum_baseline 最小基线
     * @param natural_baseline 自然基线
     */
    public override void measure (Gtk.Orientation orientation,
                                  int for_size,
                                  out int minimum,
                                  out int natural,
                                  out int minimum_baseline,
                                  out int natural_baseline) {
        minimum = 0;
        natural = 0;
        minimum_baseline = -1;
        natural_baseline = -1;
    }

    /**
     * 记录视口尺寸，并在 FIT 模式下重算缩放。
     *
     * 非 FIT 模式只重新钳制平移，不改变缩放值。
     *
     * @param width 分配宽度
     * @param height 分配高度
     * @param baseline 基线位置
     */
    public override void size_allocate (int width, int height, int baseline) {
        base.size_allocate (width, height, baseline);

        this.viewport_width = width;
        this.viewport_height = height;

        if (this.current_zoom_mode == ImageP.ZoomMode.FIT) {
            this.recompute_fit ();
        } else {
            this.clamp_pan ();
            this.queue_draw ();
        }
    }

    /**
     * 安装平移、捏合、滚轮与双击手势。
     */
    private void install_gestures () {
        var drag_gesture = new Gtk.GestureDrag ();
        drag_gesture.drag_begin.connect (this.on_drag_begin);
        drag_gesture.drag_update.connect (this.on_drag_update);
        this.add_controller (drag_gesture);

        this.pinch_gesture.begin.connect (this.on_pinch_begin);
        this.pinch_gesture.scale_changed.connect (this.on_pinch_changed);
        this.add_controller (this.pinch_gesture);

        var scroll_controller = new Gtk.EventControllerScroll (
            Gtk.EventControllerScrollFlags.VERTICAL);
        scroll_controller.scroll.connect (this.on_scroll);
        this.add_controller (scroll_controller);

        var motion_controller = new Gtk.EventControllerMotion ();
        motion_controller.motion.connect (this.on_pointer_motion);
        motion_controller.enter.connect (this.on_pointer_enter);
        motion_controller.leave.connect (this.on_pointer_leave);
        this.add_controller (motion_controller);

        var click_gesture = new Gtk.GestureClick ();
        click_gesture.pressed.connect (this.on_click_pressed);
        this.add_controller (click_gesture);
    }

    private void on_drag_begin (double start_x, double start_y) {
        this.drag_base_pan_x = this.current_pan_x;
        this.drag_base_pan_y = this.current_pan_y;
    }

    /**
     * 拖动时让图像内容跟随指针，并立即钳制到合法范围。
     */
    private void on_drag_update (double offset_x, double offset_y) {
        if (this.current_texture == null) {
            return;
        }

        this.current_pan_x = this.drag_base_pan_x + offset_x;
        this.current_pan_y = this.drag_base_pan_y + offset_y;
        this.clamp_pan ();
        this.queue_draw ();
    }

    private void on_pinch_begin (Gdk.EventSequence? sequence) {
        if (this.current_texture == null) {
            return;
        }

        this.current_zoom_mode = ImageP.ZoomMode.FREE;
        this.pinch_base_zoom = this.current_zoom;

        double center_x = 0.0;
        double center_y = 0.0;
        this.pinch_has_anchor =
            this.pinch_gesture.get_bounding_box_center (out center_x, out center_y);
        if (!this.pinch_has_anchor) {
            return;
        }

        double offset_x = this.centering_offset_x (this.current_zoom) +
                          this.current_pan_x;
        double offset_y = this.centering_offset_y (this.current_zoom) +
                          this.current_pan_y;
        this.pinch_anchor_x = (center_x - offset_x) / this.current_zoom;
        this.pinch_anchor_y = (center_y - offset_y) / this.current_zoom;
    }

    /**
     * 以手势中心为锚点连续缩放：手指中心移动时图像随之平移。
     */
    private void on_pinch_changed (double scale) {
        if (this.current_texture == null || !this.pinch_has_anchor) {
            return;
        }

        double center_x = 0.0;
        double center_y = 0.0;
        if (!this.pinch_gesture.get_bounding_box_center (out center_x, out center_y)) {
            return;
        }

        double new_zoom = ImageP.ImageView.clamp_zoom (this.pinch_base_zoom * scale,
                                                       this.current_zoom);
        this.current_pan_x = center_x - this.pinch_anchor_x * new_zoom -
                             this.centering_offset_x (new_zoom);
        this.current_pan_y = center_y - this.pinch_anchor_y * new_zoom -
                             this.centering_offset_y (new_zoom);
        this.commit_zoom (new_zoom);
    }

    /**
     * 滚轮每格按 1.2 倍步进，锚点为当前指针位置。
     */
    private bool on_scroll (double dx, double dy) {
        if (this.current_texture == null || dy == 0.0) {
            return false;
        }

        double anchor_x = this.has_pointer
            ? this.pointer_x
            : this.viewport_width / 2.0;
        double anchor_y = this.has_pointer
            ? this.pointer_y
            : this.viewport_height / 2.0;
        double factor = (dy < 0.0)
            ? ImageP.ImageView.ZOOM_STEP
            : 1.0 / ImageP.ImageView.ZOOM_STEP;

        this.set_zoom_at (this.current_zoom * factor, anchor_x, anchor_y);
        return true;
    }

    private void on_pointer_motion (double x, double y) {
        this.pointer_x = x;
        this.pointer_y = y;
        this.has_pointer = true;
    }

    private void on_pointer_enter (double x, double y) {
        this.on_pointer_motion (x, y);
    }

    private void on_pointer_leave () {
        this.has_pointer = false;
    }

    /**
     * 双击在 FIT 与 ORIGINAL 之间切换，ORIGINAL 以双击点为锚点。
     */
    private void on_click_pressed (int n_press, double x, double y) {
        if (n_press != 2 || this.current_texture == null) {
            return;
        }

        if (this.current_zoom_mode == ImageP.ZoomMode.FIT) {
            this.zoom_original_at (x, y);
        } else {
            this.set_zoom_mode_internal (ImageP.ZoomMode.FIT);
        }
    }

    /**
     * 切换模式并应用对应缩放；同一模式重复设置也会重算。
     */
    private void set_zoom_mode_internal (ImageP.ZoomMode mode) {
        this.current_zoom_mode = mode;

        switch (mode) {
        case ImageP.ZoomMode.FIT:
            this.recompute_fit ();
            break;
        case ImageP.ZoomMode.ORIGINAL:
            this.commit_zoom (1.0);
            break;
        case ImageP.ZoomMode.FREE:
            this.clamp_pan ();
            this.queue_draw ();
            break;
        }
    }

    /**
     * 按视口与纹理尺寸重算 FIT 缩放，并钳制平移。
     */
    private void recompute_fit () {
        if (this.current_texture == null ||
            this.viewport_width <= 0 ||
            this.viewport_height <= 0) {
            this.commit_zoom (1.0);
            return;
        }

        int image_width = this.current_texture.get_width ();
        int image_height = this.current_texture.get_height ();
        if (image_width <= 0 || image_height <= 0) {
            this.commit_zoom (1.0);
            return;
        }

        double width_ratio = (double) this.viewport_width / image_width;
        double height_ratio = (double) this.viewport_height / image_height;
        double fit_zoom = (width_ratio < height_ratio) ? width_ratio : height_ratio;

        if (!this.upscale_allowed && fit_zoom > 1.0) {
            fit_zoom = 1.0;
        }

        this.commit_zoom (fit_zoom);
    }

    /**
     * 以双击点为锚点进入 ORIGINAL（缩放 1.0）。
     */
    private void zoom_original_at (double x, double y) {
        double old_zoom = this.current_zoom;
        double old_offset_x = this.centering_offset_x (old_zoom) + this.current_pan_x;
        double old_offset_y = this.centering_offset_y (old_zoom) + this.current_pan_y;
        double anchor_image_x = (x - old_offset_x) / old_zoom;
        double anchor_image_y = (y - old_offset_y) / old_zoom;

        this.current_zoom_mode = ImageP.ZoomMode.ORIGINAL;
        this.current_pan_x = x - anchor_image_x -
                             this.centering_offset_x (1.0);
        this.current_pan_y = y - anchor_image_y -
                             this.centering_offset_y (1.0);
        this.commit_zoom (1.0);
    }

    /**
     * 应用缩放值：钳制、重钳平移、请求重绘，并在值实际变化时发一次信号。
     */
    private void commit_zoom (double zoom) {
        double clamped = ImageP.ImageView.clamp_zoom (zoom, this.current_zoom);
        bool changed = (clamped != this.current_zoom);

        this.current_zoom = clamped;
        this.clamp_pan ();
        this.queue_draw ();

        if (changed) {
            this.zoom_changed (clamped);
        }
    }

    /**
     * 把任意输入钳制到 [MIN_ZOOM, MAX_ZOOM]；NaN 保持当前值，±inf 取边界。
     */
    private static double clamp_zoom (double zoom, double fallback) {
        if (zoom.is_nan ()) {
            return fallback;
        }

        if (zoom > ImageP.ImageView.MAX_ZOOM) {
            return ImageP.ImageView.MAX_ZOOM;
        }

        if (zoom < ImageP.ImageView.MIN_ZOOM) {
            return ImageP.ImageView.MIN_ZOOM;
        }

        return zoom;
    }

    /**
     * 按当前缩放与视口尺寸钳制平移。
     *
     * 图像小于视口时该轴归零（居中）；否则平移量限制在
     * [-(scaled - viewport) / 2, +(scaled - viewport) / 2]，
     * 保证图像边缘不会被拖离视口。
     */
    private void clamp_pan () {
        if (this.current_texture == null ||
            this.viewport_width <= 0 ||
            this.viewport_height <= 0) {
            this.current_pan_x = 0.0;
            this.current_pan_y = 0.0;
            return;
        }

        double scaled_width = this.current_texture.get_width () * this.current_zoom;
        double scaled_height = this.current_texture.get_height () * this.current_zoom;

        this.current_pan_x = ImageP.ImageView.clamp_pan_axis (
            this.current_pan_x, scaled_width, this.viewport_width);
        this.current_pan_y = ImageP.ImageView.clamp_pan_axis (
            this.current_pan_y, scaled_height, this.viewport_height);
    }

    private static double clamp_pan_axis (double pan, double scaled, int viewport) {
        if (scaled <= (double) viewport) {
            return 0.0;
        }

        double limit = (scaled - (double) viewport) / 2.0;
        return pan.clamp (-limit, limit);
    }

    /**
     * 图像左上角相对视口原点的水平偏移（不含用户平移）。
     */
    private double centering_offset_x (double zoom) {
        if (this.current_texture == null) {
            return 0.0;
        }

        double scaled_width = this.current_texture.get_width () * zoom;
        return ((double) this.viewport_width - scaled_width) / 2.0;
    }

    /**
     * 图像左上角相对视口原点的垂直偏移（不含用户平移）。
     */
    private double centering_offset_y (double zoom) {
        if (this.current_texture == null) {
            return 0.0;
        }

        double scaled_height = this.current_texture.get_height () * zoom;
        return ((double) this.viewport_height - scaled_height) / 2.0;
    }
}

}