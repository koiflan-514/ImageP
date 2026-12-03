// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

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

    /** 首帧 delay_us > 0 且构建启用 glycin 时为 true。 */
    public bool is_animated {
        get { return this.result_is_animated; }
    }

    /** 动图帧流；静态图或无 glycin 构建时为 null。 */
    public ImageP.Animation? animation {
        get { return this.result_animation; }
    }

    private Gdk.Texture result_texture;
    private int result_width;
    private int result_height;
    private string result_format_name;
    private int64 result_file_size;
    private bool result_is_animated;
    private ImageP.Animation? result_animation;

    internal LoadResult (Gdk.Texture texture,
                         int width,
                         int height,
                         string format_name,
                         int64 file_size,
                         bool is_animated = false,
                         ImageP.Animation? animation = null) {
        this.result_texture = texture;
        this.result_width = width;
        this.result_height = height;
        this.result_format_name = format_name;
        this.result_file_size = file_size;
        this.result_is_animated = is_animated;
        this.result_animation = animation;
    }
}

/**
 * 异步图片加载器。
 *
 * 每个实例内部串行解码：同一时刻至多一个工作线程持有解码锁。新请求会取消
 * 旧请求并使其代号失效；旧解码即使完成也会被丢弃。工作线程只执行 gdk-pixbuf
 * 解码与文件信息读取，纹理创建在主线程完成。
 */
public class ImageLoader : GLib.Object {

    /** 流式解码每次从文件读取的字节数。 */
    private const size_t CHUNK_SIZE = 64 * 1024;

    /** 请求的源文件、取消状态与解码产物。 */
    private class Request : GLib.Object {
        /* 请求状态只由同一文件内的 ImageLoader 读写；嵌套类型不对外可见。 */
        internal uint generation;
        internal GLib.File file;
        internal GLib.Cancellable? caller_cancellable;
        internal GLib.Cancellable internal_cancellable;

        internal Gdk.Pixbuf? pixbuf;
        /* get_pixbuf() 返回 unowned 引用；loader 必须持有到纹理创建完成。 */
        internal Gdk.PixbufLoader? pixbuf_loader;
        internal string format_name;
        internal int width;
        internal int height;
        internal int64 file_size;
        internal string content_type;
        internal int error_code;
        internal string error_message;

#if HAVE_GLYCIN
        /* glycin 单遍加载产物；仅动画候选格式使用。 */
        internal Gly.Loader? gly_loader;
        internal Gly.Image? gly_image;
        internal Gly.Frame? first_frame;
        internal int64 first_delay_us;
#endif

        public Request (uint generation, GLib.File file,
                        GLib.Cancellable? caller_cancellable) {
            this.generation = generation;
            this.file = file;
            this.caller_cancellable = caller_cancellable;
            this.internal_cancellable = new GLib.Cancellable ();
            this.pixbuf = null;
            this.pixbuf_loader = null;
            this.format_name = "";
            this.width = 0;
            this.height = 0;
            this.file_size = 0;
            this.content_type = "";
            this.error_code = -1;
            this.error_message = "";
#if HAVE_GLYCIN
            this.gly_loader = null;
            this.gly_image = null;
            this.first_frame = null;
            this.first_delay_us = 0;
#endif
        }

        public bool is_cancelled () {
            if (this.internal_cancellable.is_cancelled ()) {
                return true;
            }

            return this.caller_cancellable != null
                && this.caller_cancellable.is_cancelled ();
        }

        public void fail (int code, string message) {
            this.error_code = code;
            this.error_message = message;
        }
    }

    private uint generation_counter = 0;
    private uint latest_generation = 0;
    private ImageP.ImageLoader.Request? active_request = null;
    private GLib.Thread<void*>? previous_thread = null;

    /**
     * 创建加载器。
     */
    public ImageLoader () {
        Object ();
    }

    /**
     * 异步解码图片，并在主线程交付结果。
     *
     * 同步段只做取消检查与请求入队；格式探测、解码与文件大小读取在工作线程
     * 完成；纹理创建与结果交付在主线程完成。非取消类错误在内部统一归一化为
     * %ImageP.LoaderError；受 Vala async/GTask 机制影响，取消也可能以
     * %GLib.IOError.CANCELLED 到达调用方。
     *
     * @param file 待解码的图片文件
     * @param cancellable 请求的取消令牌
     * @return 解码纹理与原始元数据
     * @throws ImageP.LoaderError IO、格式、解码失败
     * @throws GLib.IOError 取消（Vala async 机制可能导致该形式）
     */
    public async ImageP.LoadResult load (GLib.File file,
                                         GLib.Cancellable? cancellable = null)
                                         throws ImageP.LoaderError {
        if (cancellable != null && cancellable.is_cancelled ()) {
            throw new ImageP.LoaderError.CANCELLED ("load cancelled before start");
        }

        if (this.active_request != null) {
            this.active_request.internal_cancellable.cancel ();
        }

        this.generation_counter++;
        var request = new ImageP.ImageLoader.Request (
            this.generation_counter, file, cancellable);
        this.active_request = request;
        this.latest_generation = request.generation;

        SourceFunc callback = this.load.callback;
        GLib.Thread<void*>? previous = this.previous_thread;
        var thread = new GLib.Thread<void*> ("image-loader", () => {
            // 等待上一请求的线程退出，保证同一实例至多一个解码线程。
            if (previous != null) {
                previous.join ();
            }

            this.decode_request (request);
            GLib.Idle.add (() => {
                callback ();
                return false;
            });
            return null;
        });
        this.previous_thread = thread;

        yield;

        if (this.active_request == request) {
            this.active_request = null;
        }

        if (request.is_cancelled () || request.generation != this.latest_generation) {
            throw new ImageP.LoaderError.CANCELLED ("load cancelled");
        }

        if (request.error_code >= 0) {
            if (request.error_code == ImageP.LoaderError.IO) {
                throw new ImageP.LoaderError.IO ("%s", request.error_message);
            }

            if (request.error_code == ImageP.LoaderError.UNSUPPORTED_FORMAT) {
                throw new ImageP.LoaderError.UNSUPPORTED_FORMAT ("%s", request.error_message);
            }

            if (request.error_code == ImageP.LoaderError.CANCELLED) {
                throw new ImageP.LoaderError.CANCELLED ("%s", request.error_message);
            }

            throw new ImageP.LoaderError.DECODE ("%s", request.error_message);
        }

#if HAVE_GLYCIN
        if (request.first_frame != null) {
            Gdk.Texture gly_texture =
                GlyGtk4.frame_get_texture (request.first_frame);
            bool is_animated = request.first_delay_us > 0;
            ImageP.Animation? animation = null;
            if (is_animated) {
                var gly_image = request.gly_image;
                var gly_loader = request.gly_loader;
                if (gly_image == null || gly_loader == null) {
                    throw new ImageP.LoaderError.DECODE (
                        "glycin animation handle missing after load");
                }

                animation = new ImageP.Animation (gly_image, gly_loader,
                                                  request.first_delay_us);
            }

            /* 纹理不再需要 Frame；Image/Loader 由 Animation 持有。 */
            request.first_frame = null;
            request.gly_image = null;
            request.gly_loader = null;

            if (request.is_cancelled () ||
                request.generation != this.latest_generation) {
                throw new ImageP.LoaderError.CANCELLED (
                    "load cancelled before delivery");
            }

            return new ImageP.LoadResult (gly_texture, request.width,
                                          request.height,
                                          request.format_name,
                                          request.file_size,
                                          is_animated, animation);
        }
#endif

        if (request.pixbuf == null) {
            throw new ImageP.LoaderError.DECODE ("decoder produced no pixels");
        }

        Gdk.Texture texture = ImageP.ImageLoader.texture_from_pixbuf (request.pixbuf);
        request.pixbuf = null;
        request.pixbuf_loader = null;

        if (request.is_cancelled () || request.generation != this.latest_generation) {
            throw new ImageP.LoaderError.CANCELLED ("load cancelled before delivery");
        }

        return new ImageP.LoadResult (texture, request.width, request.height,
                                      request.format_name, request.file_size);
    }

    /**
     * 取消当前在途请求。
     *
     * 无在途请求时为空操作。取消采用“结果丢弃”语义，不会阻塞主线程。
     */
    public void cancel () {
        if (this.active_request != null) {
            this.active_request.internal_cancellable.cancel ();
            this.active_request = null;
        }

        this.latest_generation = 0;
    }

    /**
     * 运行时格式探测。
     *
     * 扩展名或 MIME 与 Gdk.Pixbuf.get_formats() 的枚举结果匹配即视为受支持。
     *
     * @param file 待探测的文件
     * @return 是否受支持
     */
    public static bool is_supported (GLib.File file) {
        string? name = file.get_basename ();
        if (name == null) {
            return false;
        }

        if (ImageP.ImageLoader.is_supported_name (name)) {
            return true;
        }

        bool uncertain;
        string content_type = GLib.ContentType.guess (name, null, out uncertain);
        return ImageP.ImageLoader.is_supported_mime (content_type);
    }

    /**
     * 受支持 MIME 列表，用于文件对话框过滤器与拖放校验。
     *
     * @return 去重后的受支持 MIME 类型数组
     */
    public static string[] supported_mime_types () {
        string[] result = {};
        var formats = Gdk.Pixbuf.get_formats ();
        foreach (unowned Gdk.PixbufFormat format in formats) {
            if (format.is_disabled ()) {
                continue;
            }

            foreach (unowned string candidate in format.get_mime_types ()) {
                if (candidate == "") {
                    continue;
                }

                if (!ImageP.ImageLoader.contains_mime (result, candidate)) {
                    result += candidate;
                }
            }
        }

#if HAVE_GLYCIN
        /* APNG 作为动画能力补充；系统 gdk-pixbuf 枚举通常不包含 image/apng。 */
        if (!ImageP.ImageLoader.contains_mime (result, "image/apng")) {
            result += "image/apng";
        }
#endif

        return result;
    }

    private void decode_request (ImageP.ImageLoader.Request request) {
        if (request.is_cancelled ()) {
            request.fail (ImageP.LoaderError.CANCELLED, "load cancelled");
            return;
        }

        string? path = request.file.get_path ();
        if (path == null) {
            request.fail (ImageP.LoaderError.IO, "file has no local path");
            return;
        }

        GLib.FileInfo info;
        try {
            info = request.file.query_info (
                "standard::size,standard::type,standard::content-type,access::can-read",
                GLib.FileQueryInfoFlags.NONE,
                request.internal_cancellable);
        } catch (GLib.Error e) {
            request.fail (this.map_io_code (e, request), e.message);
            return;
        }

        if (request.is_cancelled ()) {
            request.fail (ImageP.LoaderError.CANCELLED, "load cancelled");
            return;
        }

        if (info.get_file_type () != GLib.FileType.REGULAR) {
            request.fail (ImageP.LoaderError.IO, "not a regular file");
            return;
        }

        request.file_size = info.get_size ();
        string? content_type = info.get_content_type ();
        request.content_type = content_type != null ? content_type : "";

        if (!info.get_attribute_boolean ("access::can-read")) {
            request.fail (ImageP.LoaderError.IO, "file is not readable");
            return;
        }

#if HAVE_GLYCIN
        /*
         * 动画候选格式走 glycin 单遍加载：一次取得首帧与动画句柄。静态格式
         * （PNG/JPEG/TIFF 等）仍走下方 PixbufLoader 路径，行为与性能不变。
         */
        if (ImageP.ImageLoader.is_glycin_animation_candidate (request)) {
            this.decode_glycin (request);
            return;
        }
#endif

        GLib.FileInputStream input;
        try {
            input = request.file.read (request.internal_cancellable);
        } catch (GLib.Error e) {
            request.fail (this.map_io_code (e, request), e.message);
            return;
        }

        var loader = new Gdk.PixbufLoader ();

        this.decode_stream (request, loader, input);
        ImageP.ImageLoader.close_quietly (input);

        if (request.error_code >= 0) {
            return;
        }

        if (request.is_cancelled ()) {
            request.fail (ImageP.LoaderError.CANCELLED, "load cancelled");
            return;
        }

        unowned Gdk.Pixbuf? pixbuf = loader.get_pixbuf ();
        unowned Gdk.PixbufFormat? format = loader.get_format ();
        if (pixbuf == null || format == null) {
            request.fail (this.classify_unknown_format (request),
                          "unrecognised or damaged image data");
            return;
        }

        request.format_name = format.get_name ();
        request.width = pixbuf.get_width ();
        request.height = pixbuf.get_height ();
        /* get_pixbuf() 是 unowned，loader 须活到主线程完成纹理包装。 */
        request.pixbuf = pixbuf;
        request.pixbuf_loader = loader;
    }

#if HAVE_GLYCIN
    /**
     * glycin 单遍加载动画候选格式。
     *
     * 在工作线程同步完成：新建一次性 Loader → 首帧。产物（Image / Frame）
     * 交给主线程后再取得纹理并判定静态；本方法不向 glycin 传 cancellable，
     * 取消只在返回前后做逻辑丢弃。
     */
    private void decode_glycin (ImageP.ImageLoader.Request request) {
        var loader = new Gly.Loader (request.file);

        Gly.Image image;
        try {
            image = loader.load ();
        } catch (Gly.LoaderError e) {
            request.fail (ImageP.ImageLoader.map_glycin_code (e.code), e.message);
            return;
        } catch (GLib.Error e) {
            request.fail (ImageP.ImageLoader.map_glycin_generic_code (e),
                          e.message);
            return;
        }

        if (request.is_cancelled ()) {
            request.fail (ImageP.LoaderError.CANCELLED, "load cancelled");
            return;
        }

        Gly.Frame frame;
        try {
            frame = image.next_frame ();
        } catch (Gly.LoaderError e) {
            request.fail (ImageP.ImageLoader.map_glycin_code (e.code), e.message);
            return;
        } catch (GLib.Error e) {
            request.fail (ImageP.ImageLoader.map_glycin_generic_code (e),
                          e.message);
            return;
        }

        if (request.is_cancelled ()) {
            request.fail (ImageP.LoaderError.CANCELLED, "load cancelled");
            return;
        }

        request.gly_loader = loader;
        request.gly_image = image;
        request.first_frame = frame;
        request.first_delay_us = frame.get_delay ();
        request.width = (int) image.get_width ();
        request.height = (int) image.get_height ();
        request.format_name = ImageP.ImageLoader.short_format_name (
            image.get_mime_type ());
    }

    /**
     * 判断文件是否应走 glycin 单遍加载。
     *
     * 以内容类型为主、扩展名为兜底，仅覆盖实测具备动画能力的格式
     * （GIF / WebP / AVIF / JXL / APNG）。静态 PNG/JPEG 等不会进入此路径。
     */
    private static bool is_glycin_animation_candidate (
            ImageP.ImageLoader.Request request) {
        string content_type = request.content_type.casefold ();
        if (content_type == "image/gif" ||
            content_type == "image/webp" ||
            content_type == "image/avif" ||
            content_type == "image/jxl" ||
            content_type == "image/apng") {
            return true;
        }

        string? name = request.file.get_basename ();
        if (name == null) {
            return false;
        }

        string? extension = ImageP.ImageLoader.extension_of (name);
        if (extension == null) {
            return false;
        }

        string folded = extension.casefold ();
        return folded == "gif" || folded == "webp" || folded == "avif" ||
               folded == "jxl" || folded == "apng";
    }

    private static int map_glycin_code (int code) {
        if (code == Gly.LoaderError.UNKNOWN_IMAGE_FORMAT) {
            return ImageP.LoaderError.UNSUPPORTED_FORMAT;
        }

        return ImageP.LoaderError.DECODE;
    }

    private static int map_glycin_generic_code (GLib.Error error) {
        if (error is GLib.IOError) {
            return ImageP.LoaderError.IO;
        }

        return ImageP.LoaderError.DECODE;
    }

    /** 把 glycin MIME 转为状态条使用的短格式名，如 image/gif → gif。 */
    private static string short_format_name (string mime_type) {
        string name = mime_type;
        if (name.has_prefix ("image/")) {
            name = name.substring (6);
        }

        int plus = name.index_of_char ('+');
        if (plus > 0) {
            name = name.substring (0, plus);
        }

        if (name.has_prefix ("x-")) {
            name = name.substring (2);
        }

        return name;
    }
#endif

    /**
     * 流式解码全部文件内容到 loader。
     *
     * 所有错误都写入 request，不向调用方抛出；每 64 KiB 检查一次取消，
     * 命中后立即返回，不等待剩余数据。
     */
    private void decode_stream (ImageP.ImageLoader.Request request,
                                Gdk.PixbufLoader loader,
                                GLib.InputStream input) {
        while (true) {
            if (request.is_cancelled ()) {
                request.fail (ImageP.LoaderError.CANCELLED, "load cancelled");
                return;
            }

            GLib.Bytes? chunk = null;
            try {
                chunk = input.read_bytes (ImageP.ImageLoader.CHUNK_SIZE,
                                          request.internal_cancellable);
            } catch (GLib.Error e) {
                request.fail (this.map_io_code (e, request), e.message);
                return;
            }

            if (chunk == null || chunk.get_size () == 0) {
                break;
            }

            try {
                loader.write_bytes ((!) chunk);
            } catch (GLib.Error e) {
                request.fail (this.map_stream_code (e, request), e.message);
                return;
            }
        }

        if (request.is_cancelled ()) {
            request.fail (ImageP.LoaderError.CANCELLED, "load cancelled");
            return;
        }

        try {
            loader.close ();
        } catch (GLib.Error e) {
            request.fail (this.map_stream_code (e, request), e.message);
        }
    }

    private static void close_quietly (GLib.InputStream stream) {
        /* 读端关闭失败只影响 IO 资源，不影响已完成的解码结果。 */
        try {
            stream.close (null);
        } catch (GLib.Error e) {
            /* 忽略读端关闭失败。 */
        }
    }

    private int map_io_code (GLib.Error cause, ImageP.ImageLoader.Request request) {
        if (request.is_cancelled () || cause is GLib.IOError.CANCELLED) {
            return ImageP.LoaderError.CANCELLED;
        }

        return ImageP.LoaderError.IO;
    }

    private int map_stream_code (GLib.Error cause,
                                 ImageP.ImageLoader.Request request) {
        if (request.is_cancelled () || cause is GLib.IOError.CANCELLED) {
            return ImageP.LoaderError.CANCELLED;
        }

        if (cause is GLib.IOError) {
            return ImageP.LoaderError.IO;
        }

        /*
         * PixbufLoader 对“格式不认识”与“数据损坏”都会报错；沿用原契约的
         * 判定方式：扩展名/MIME 受支持时视为损坏，否则视为不支持的格式。
         */
        return ImageP.ImageLoader.is_supported (request.file)
            ? ImageP.LoaderError.DECODE
            : ImageP.LoaderError.UNSUPPORTED_FORMAT;
    }

    private int classify_unknown_format (ImageP.ImageLoader.Request request) {
        return ImageP.ImageLoader.is_supported (request.file)
            ? ImageP.LoaderError.DECODE
            : ImageP.LoaderError.UNSUPPORTED_FORMAT;
    }

    /**
     * 把像素包装为纹理，必须在主线程调用。
     *
     * Gdk.Texture.for_pixbuf() 自 GTK 4.20 起被弃用，这里使用等价的
     * Gdk.MemoryTexture 构造以避免弃用警告。
     */
    private static Gdk.Texture texture_from_pixbuf (Gdk.Pixbuf pixbuf) {
        Gdk.MemoryFormat format = pixbuf.get_has_alpha ()
            ? Gdk.MemoryFormat.R8G8B8A8
            : Gdk.MemoryFormat.R8G8B8;
        unowned uint8[] pixels = pixbuf.get_pixels_with_length ();
        /*
         * new_with_owner 让 GBytes 直接引用 Pixbuf 的像素并持有 pixbuf 引用，
         * 避免把约 24 MiB 的 4K 像素缓冲再复制一份；GBytes 存活期间像素不会
         * 悬空，纹理仍只在主线程创建。
         */
        var bytes = GLib.Bytes.new_with_owner (pixels, pixbuf);
        return new Gdk.MemoryTexture (pixbuf.get_width (), pixbuf.get_height (),
                                      format, bytes, pixbuf.get_rowstride ());
    }

    private static bool is_supported_name (string name) {
        string? extension = ImageP.ImageLoader.extension_of (name);
        if (extension == null) {
            return false;
        }

        string folded = extension.casefold ();
#if HAVE_GLYCIN
        if (folded == "apng") {
            return true;
        }
#endif

        var formats = Gdk.Pixbuf.get_formats ();
        foreach (unowned Gdk.PixbufFormat format in formats) {
            if (format.is_disabled ()) {
                continue;
            }

            foreach (unowned string candidate in format.get_extensions ()) {
                if (candidate.casefold () == folded) {
                    return true;
                }
            }
        }

        return false;
    }

    private static bool is_supported_mime (string content_type) {
        if (content_type == "") {
            return false;
        }

        string folded = content_type.casefold ();
#if HAVE_GLYCIN
        if (folded == "image/apng") {
            return true;
        }
#endif

        var formats = Gdk.Pixbuf.get_formats ();
        foreach (unowned Gdk.PixbufFormat format in formats) {
            if (format.is_disabled ()) {
                continue;
            }

            foreach (unowned string candidate in format.get_mime_types ()) {
                if (candidate.casefold () == folded) {
                    return true;
                }
            }
        }

        return false;
    }

    private static bool contains_mime (string[] mime_types, string candidate) {
        foreach (unowned string existing in mime_types) {
            if (existing == candidate) {
                return true;
            }
        }

        return false;
    }

    private static string? extension_of (string filename) {
        for (int i = filename.length - 1; i >= 0; i--) {
            if (filename[i] != '.') {
                continue;
            }

            if (i == filename.length - 1) {
                return null;
            }

            return filename.substring (i + 1);
        }

        return null;
    }
}

}