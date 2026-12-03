// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

namespace ImageP {

/**
 * 动图的一帧。
 *
 * 纹理由 glycin 的只读共享内存零拷贝取得，在 %Frame 释放后仍然有效；调用方
 * 只需保留纹理，不必持有本对象。
 */
public class Frame : GLib.Object {

    /** 帧纹理；非 null。 */
    public Gdk.Texture texture {
        get { return this.frame_texture; }
    }

    /** glycin 原始延迟（微秒）；0 表示静态，不会作为 Animation 播放。 */
    public int64 delay_us {
        get { return this.frame_delay_us; }
    }

    private Gdk.Texture frame_texture;
    private int64 frame_delay_us;

    internal Frame (Gdk.Texture texture, int64 delay_us) {
        this.frame_texture = texture;
        this.frame_delay_us = delay_us;
    }
}

/**
 * glycin 帧流。
 *
 * 由 %ImageLoader 在 glycin 路径创建；公开签名不暴露 glycin 类型。帧解码在
 * glycin 内部完成，同一实例必须由调用方严格串行请求。
 *
 * 硬性约束（见 docs/ARCHITECTURE.md 4.7）：
 * - 绝不把可取消的 %GLib.Cancellable 传给 glycin：取消一次会永久毒化
 *   %Gly.Image，后续帧请求全部失败；参数只用于逻辑取消检查点。
 * - 同一 %Gly.Image 至多一个在途帧请求；并发请求会使 glycin panic/abort。
 * - %Gly.Loader 只能 load 一次；每次打开都新建，不复用。
 * - glycin 的 next_frame() 在末帧后自动回到首帧，没有结束信号；本类因此
 *   不提供完成信号，调用方持续请求直到停止调度。
 */
public class Animation : GLib.Object {

    /** 首帧延迟（微秒）；由 ImageLoader 判定为正数后才创建本对象。 */
    internal int64 initial_delay_us {
        get { return this.first_delay_us; }
    }

    private int64 first_delay_us;

#if HAVE_GLYCIN
    /* 保持 Image 与一次性 Loader 存活；帧纹理本身不依赖它们。 */
    private Gly.Image image;
    private Gly.Loader loader;

    internal Animation (Gly.Image image, Gly.Loader loader,
                        int64 initial_delay_us) {
        this.image = image;
        this.loader = loader;
        this.first_delay_us = initial_delay_us;
    }
#else
    internal Animation () {
        this.first_delay_us = 0;
    }
#endif

    /**
     * 取下一帧。
     *
     * 不向 glycin 传递 @cancellable。若检查点发现调用方已取消，则丢弃本次
     * 结果并抛 %ImageP.LoaderError.CANCELLED；glycin 请求本身不受影响。
     *
     * @param cancellable 仅用于逻辑取消检查
     * @return 下一帧的纹理与延迟
     * @throws ImageP.LoaderError 解码失败、格式不支持或 IO 错误
     */
    public async ImageP.Frame next_frame (GLib.Cancellable? cancellable = null)
                                           throws ImageP.LoaderError {
#if HAVE_GLYCIN
        if (cancellable != null && cancellable.is_cancelled ()) {
            throw new ImageP.LoaderError.CANCELLED (
                "animation frame request cancelled before start");
        }

        Gly.Frame frame;
        try {
            /* 必须传 null：取消 glycin 帧请求会永久毒化该 Image。 */
            frame = yield this.image.next_frame_async (null);
        } catch (Gly.LoaderError e) {
            throw ImageP.Animation.map_loader_error (e);
        } catch (GLib.Error e) {
            throw ImageP.Animation.map_generic_error (e);
        }

        if (cancellable != null && cancellable.is_cancelled ()) {
            throw new ImageP.LoaderError.CANCELLED (
                "animation frame request cancelled before delivery");
        }

        /* 零拷贝；frame 可在此后释放，纹理仍然有效。 */
        Gdk.Texture texture = GlyGtk4.frame_get_texture (frame);
        return new ImageP.Frame (texture, frame.get_delay ());
#else
        throw new ImageP.LoaderError.DECODE (
            "animation support is not built (glycin unavailable)");
#endif
    }

#if HAVE_GLYCIN
    private static ImageP.LoaderError map_loader_error (Gly.LoaderError error) {
        switch (error.code) {
        case Gly.LoaderError.UNKNOWN_IMAGE_FORMAT:
            return new ImageP.LoaderError.UNSUPPORTED_FORMAT (error.message);
        case Gly.LoaderError.FAILED:
        case Gly.LoaderError.NO_MORE_FRAMES:
        default:
            return new ImageP.LoaderError.DECODE (error.message);
        }
    }

    private static ImageP.LoaderError map_generic_error (GLib.Error error) {
        /* Animation 从不向 glycin 传 cancellable，因此取消只在检查点发生。 */
        return new ImageP.LoaderError.IO (error.message);
    }
#endif
}

}