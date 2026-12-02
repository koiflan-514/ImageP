/* image-loader.vala
 *
 * Copyright (c) 2026 ImageP contributors
 *
 * SPDX-License-Identifier: MIT
 */

namespace ImageP {

/**
 * 图片加载错误的统一错误域。
 */
public errordomain LoaderError {
    /** 文件不存在、无权限或读取失败。 */
    IO,
    /** 扩展名或 MIME 不在受支持集合内。 */
    UNSUPPORTED_FORMAT,
    /** 解码器拒绝或数据损坏。 */
    DECODE,
    /** 调用方取消；不得向用户提示。 */
    CANCELLED
}

/**
 * 一次成功解码的结果。
 *
 * 只持有 %Gdk.Texture 与原始元数据，不持有 %Gdk.Pixbuf。
 */
public class LoadResult : GLib.Object {

    /** 解码后的纹理。 */
    public Gdk.Texture texture {
        get { return this.result_texture; }
    }

    /** 原始像素宽。 */
    public int width {
        get { return this.result_width; }
    }

    /** 原始像素高。 */
    public int height {
        get { return this.result_height; }
    }

    /** 格式名，如 "jpeg"、"png"。 */
    public string format_name {
        get { return this.result_format_name; }
    }

    /** 文件字节数。 */
    public int64 file_size {
        get { return this.result_file_size; }
    }

    private Gdk.Texture result_texture;
    private int result_width;
    private int result_height;
    private string result_format_name;
    private int64 result_file_size;

    internal LoadResult (Gdk.Texture texture,
                         int width,
                         int height,
                         string format_name,
                         int64 file_size) {
        this.result_texture = texture;
        this.result_width = width;
        this.result_height = height;
        this.result_format_name = format_name;
        this.result_file_size = file_size;
    }
}

/**
 * 异步图片加载器。
 *
 * v0.1 开发第一阶段只提供可编译骨架：公开签名已按契约定义，解码、
 * 取消与元数据读取由后续阶段实现。
 */
public class ImageLoader : GLib.Object {

    /**
     * 创建加载器。
     */
    public ImageLoader () {
        Object ();
    }

    /**
     * 异步解码图片，并在主线程交付结果。
     *
     * 骨架阶段固定抛出 %ImageP.LoaderError.DECODE。
     *
     * @param file 待解码的图片文件
     * @param cancellable 请求的取消令牌
     * @return 解码纹理与原始元数据
     * @throws ImageP.LoaderError 解码尚未实现
     */
    public async ImageP.LoadResult load (GLib.File file,
                                         GLib.Cancellable? cancellable = null)
                                         throws ImageP.LoaderError {
        if (cancellable != null && cancellable.is_cancelled ()) {
            throw new ImageP.LoaderError.CANCELLED ("load cancelled");
        }

        // TODO: 工作线程探测格式并解码，主线程创建 Gdk.Texture。
        throw new ImageP.LoaderError.DECODE ("not implemented");
    }

    /**
     * 取消当前在途请求。
     *
     * 骨架阶段没有在途请求，因此为空操作。
     */
    public void cancel () {
        // TODO: 取消在途解码并标记请求代号失效。
    }

    /**
     * 运行时格式探测。
     *
     * 骨架阶段始终返回 false；后续阶段委托 Gdk.Pixbuf.get_formats()。
     *
     * @param file 待探测的文件
     * @return 是否受支持
     */
    public static bool is_supported (GLib.File file) {
        return false;
    }

    /**
     * 受支持 MIME 列表，用于文件对话框过滤器与拖放校验。
     *
     * @return 受支持的 MIME 类型数组
     */
    public static string[] supported_mime_types () {
        return {
            "image/png",
            "image/jpeg",
            "image/gif",
            "image/bmp",
            "image/webp",
            "image/tiff",
            "image/x-icon",
            "image/vnd.microsoft.icon",
        };
    }
}

}