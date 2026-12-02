/* image-view.vala
 *
 * Copyright (c) 2026 ImageP contributors
 *
 * SPDX-License-Identifier: MIT
 */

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
 * v0.1 开发第一阶段只提供可编译骨架：公开属性与方法已按契约定义，绘制与
 * 手势状态机由后续阶段实现。
 */
public class ImageView : Gtk.Widget {

    /** 缩放下限，与 SPEC FR-05 一致。 */
    public const double MIN_ZOOM = 0.05;

    /** 缩放上限，与 SPEC FR-05 一致。 */
    public const double MAX_ZOOM = 32.0;

    private Gdk.Texture? current_texture = null;
    private double current_zoom = 1.0;
    private ImageP.ZoomMode current_zoom_mode = ImageP.ZoomMode.FIT;
    private bool upscale_allowed = false;
    private double current_pan_x = 0.0;
    private double current_pan_y = 0.0;
    private int viewport_width = 0;
    private int viewport_height = 0;

    /** 当前纹理；null 表示空状态。 */
    public Gdk.Texture? texture {
        get { return this.current_texture; }
        set {
            this.current_texture = value;
            this.queue_draw ();
        }
    }

    /** 当前缩放值；写入时钳制到 [0.05, 32.0]。 */
    public double zoom {
        get { return this.current_zoom; }
        set { this.set_zoom_internal (value); }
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

    /** 水平平移偏移；骨架阶段恒为 0。 */
    public double pan_x {
        get { return this.current_pan_x; }
    }

    /** 垂直平移偏移；骨架阶段恒为 0。 */
    public double pan_y {
        get { return this.current_pan_y; }
    }

    /** 缩放实际变化后发出；参数为钳制后的最终值。 */
    public signal void zoom_changed (double zoom);

    /**
     * 创建空画布。
     */
    public ImageView () {
        Object (hexpand: true, vexpand: true);
    }

    /**
     * 以视口中心为锚点放大 1.2 倍。
     */
    public void zoom_in () {
        this.zoom_at_center (this.current_zoom * 1.2);
    }

    /**
     * 以视口中心为锚点缩小 1 / 1.2 倍。
     */
    public void zoom_out () {
        this.zoom_at_center (this.current_zoom / 1.2);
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
     * 骨架阶段锚点不参与计算，仅切换为 FREE 模式并钳制缩放值。
     *
     * @param zoom 期望缩放值
     * @param x 锚点视口横坐标
     * @param y 锚点视口纵坐标
     */
    public void set_zoom_at (double zoom, double x, double y) {
        // TODO: 以 (x, y) 为锚点修正 pan，保持锚点下的图像坐标不动。
        this.current_zoom_mode = ImageP.ZoomMode.FREE;
        this.set_zoom_internal (zoom);
    }

    /**
     * 绘制纹理。
     *
     * 骨架阶段不绘制任何内容，缩放与平移变换由后续阶段实现。
     *
     * @param snapshot 当前帧的快照
     */
    public override void snapshot (Gtk.Snapshot snapshot) {
        if (this.current_texture == null) {
            return;
        }

        // TODO: 按 zoom 与 pan 计算 Gsk.Transform 后绘制 Gdk.Texture。
    }

    /**
     * 报告画布的自然尺寸。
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
        }
    }

    private void zoom_at_center (double zoom) {
        this.current_zoom_mode = ImageP.ZoomMode.FREE;
        this.set_zoom_internal (zoom);
    }

    private void set_zoom_mode_internal (ImageP.ZoomMode mode) {
        if (this.current_zoom_mode == mode) {
            if (mode == ImageP.ZoomMode.FIT) {
                this.recompute_fit ();
            }

            return;
        }

        this.current_zoom_mode = mode;

        switch (mode) {
        case ImageP.ZoomMode.FIT:
            this.recompute_fit ();
            break;
        case ImageP.ZoomMode.ORIGINAL:
            this.set_zoom_internal (1.0);
            break;
        case ImageP.ZoomMode.FREE:
            break;
        }
    }

    private void recompute_fit () {
        if (this.current_texture == null ||
            this.viewport_width <= 0 ||
            this.viewport_height <= 0) {
            this.set_zoom_internal (1.0);
            return;
        }

        int image_width = this.current_texture.get_width ();
        int image_height = this.current_texture.get_height ();
        if (image_width <= 0 || image_height <= 0) {
            this.set_zoom_internal (1.0);
            return;
        }

        double width_ratio = (double) this.viewport_width / image_width;
        double height_ratio = (double) this.viewport_height / image_height;
        double fit_zoom = (width_ratio < height_ratio) ? width_ratio : height_ratio;

        if (!this.upscale_allowed && fit_zoom > 1.0) {
            fit_zoom = 1.0;
        }

        this.set_zoom_internal (fit_zoom);
    }

    private void set_zoom_internal (double zoom) {
        double clamped = zoom.clamp (ImageP.ImageView.MIN_ZOOM,
                                     ImageP.ImageView.MAX_ZOOM);
        if (clamped == this.current_zoom) {
            return;
        }

        this.current_zoom = clamped;
        this.queue_draw ();
        this.zoom_changed (clamped);
    }
}

}