// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

namespace ImageP {

/**
 * 单个目录内图片的有序列表。
 *
 * 列表范围是当前文件的直接父目录。条目按“普通文件 → 非隐藏 → 受支持格式”
 * 过滤，并以数字感知、大小写不敏感的自然顺序排列。格式支持范围以
 * Gdk.Pixbuf.get_formats() 的运行时枚举结果为准；构建启用 glycin 时，另叠加
 * 具备动画解码能力、但 gdk-pixbuf 未枚举的格式（参考环境为 APNG）。
 */
public class ImageList : GLib.Object {

    /** 枚举目录时请求的属性集合。 */
    private const string ENUMERATION_ATTRIBUTES =
        "standard::name,standard::type,standard::size,standard::content-type";

    /** 当前索引；空列表为 -1。 */
    public int current_index { get; private set; default = -1; }

    /** 列表长度；空列表为 0。 */
    public int count { get; private set; default = 0; }

    /** 当前文件；空列表为 null。 */
    public GLib.File? current_file { get; private set; default = null; }

    private GLib.GenericArray<GLib.File> files = new GLib.GenericArray<GLib.File> ();

    /** 列表内容（重新枚举）变化时发出。 */
    public signal void changed ();

    /** 当前索引变化时发出；参数为新索引（空列表为 -1）。 */
    public signal void current_changed (int index);

    /**
     * 创建一个空列表。
     */
    public ImageList () {
    }

    /**
     * 按索引取文件。
     *
     * @param index 从 0 开始的索引
     * @return 对应文件；越界时返回 null
     */
    public GLib.File? file_at (int index) {
        if (index < 0 || index >= this.files.length) {
            return null;
        }

        return this.files.get (index);
    }

    /**
     * 异步枚举文件所在目录，过滤、排序并定位到该文件。
     *
     * 目录不可读时降级为只包含当前文件的列表；若当前文件不存在或不是普通
     * 文件，则结果为空列表。取消时抛出 %GLib.IOError.CANCELLED。
     *
     * @param file 当前文件
     * @param cancellable 请求的取消令牌
     * @return 列表是否非空
     * @throws GLib.IOError 仅取消时抛出
     */
    public async bool open (GLib.File file,
                            GLib.Cancellable? cancellable = null)
                            throws GLib.Error {
        if (cancellable != null && cancellable.is_cancelled ()) {
            throw new GLib.IOError.CANCELLED ("directory enumeration cancelled");
        }

        GLib.File directory = file.get_parent () ?? file;
        var entries = new GLib.GenericArray<GLib.File> ();
        GLib.FileEnumerator? enumerator = null;

        try {
            enumerator = yield directory.enumerate_children_async (
                ImageP.ImageList.ENUMERATION_ATTRIBUTES,
                GLib.FileQueryInfoFlags.NONE,
                GLib.Priority.DEFAULT,
                cancellable);
        } catch (GLib.IOError e) {
            if (e is GLib.IOError.CANCELLED) {
                throw e;
            }

            debug ("Cannot enumerate %s: %s", directory.get_parse_name (), e.message);
            enumerator = null;
        }

        bool was_cancelled = false;
        if (enumerator != null) {
            while (true) {
                GLib.List<GLib.FileInfo>? infos = null;
                try {
                    infos = yield enumerator.next_files_async (
                        256, GLib.Priority.DEFAULT, cancellable);
                } catch (GLib.IOError e) {
                    if (e is GLib.IOError.CANCELLED) {
                        was_cancelled = true;
                    } else {
                        debug ("Cannot read directory entries of %s: %s",
                               directory.get_parse_name (), e.message);
                    }
                    break;
                }

                if (infos == null) {
                    break;
                }

                foreach (GLib.FileInfo info in infos) {
                    this.append_entry (entries, directory, info);
                }
            }

            yield this.close_enumerator (enumerator);
        }

        if (was_cancelled) {
            throw new GLib.IOError.CANCELLED ("directory enumeration cancelled");
        }

        if (cancellable != null && cancellable.is_cancelled ()) {
            throw new GLib.IOError.CANCELLED ("directory enumeration cancelled");
        }

        int target_index = ImageP.ImageList.find_file (entries, file);
        if (target_index < 0) {
            bool is_regular = yield this.is_regular_file (file, cancellable);
            if (is_regular) {
                entries.add (file);
                target_index = entries.length - 1;
            }
        }

        if (target_index >= 0) {
            entries.sort_values (ImageP.ImageList.compare_files);
            target_index = ImageP.ImageList.find_file (entries, file);
            if (target_index < 0) {
                // 排序不应改变成员身份；若仍找不到，清空以维持列表不变量。
                entries = new GLib.GenericArray<GLib.File> ();
            }
        } else {
            entries = new GLib.GenericArray<GLib.File> ();
        }

        if (cancellable != null && cancellable.is_cancelled ()) {
            throw new GLib.IOError.CANCELLED ("directory enumeration cancelled");
        }

        int previous_index = this.current_index;
        this.files = entries;
        this.count = entries.length;

        if (target_index >= 0) {
            this.current_index = target_index;
            this.current_file = entries.get (target_index);
        } else {
            this.current_index = -1;
            this.current_file = null;
        }

        this.changed ();
        if (this.current_index != previous_index) {
            this.current_changed (this.current_index);
        }

        return this.count > 0;
    }

    /**
     * 前进到下一张图片，末尾时回到第一张。
     *
     * @return 索引是否发生变化；空列表或单文件返回 false
     */
    public bool next () {
        if (this.count <= 1) {
            return false;
        }

        int index = this.current_index < 0
            ? 0
            : (this.current_index + 1) % this.count;
        this.select_index (index);
        return true;
    }

    /**
     * 后退到上一张图片，首张时回到最后一张。
     *
     * @return 索引是否发生变化；空列表或单文件返回 false
     */
    public bool previous () {
        if (this.count <= 1) {
            return false;
        }

        int index = this.current_index <= 0
            ? this.count - 1
            : (this.current_index - 1) % this.count;
        this.select_index (index);
        return true;
    }

    /**
     * 判断文件名是否属于受支持的图片。
     *
     * 只依据扩展名，并对照 Gdk.Pixbuf.get_formats() 的运行时枚举结果。
     *
     * @param filename 文件名
     * @return 是否受支持
     */
    public static bool is_supported_name (string filename) {
        string? extension = ImageP.ImageList.extension_of (filename);
        if (extension == null) {
            return false;
        }

        string folded = extension.casefold ();
#if HAVE_GLYCIN
        if (ImageP.ImageList.is_glycin_animation_extension (folded)) {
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

    /**
     * 判断文件是否属于受支持的图片。
     *
     * 先检查扩展名，再比对由文件名推测出的 MIME 类型。
     *
     * @param file 待判断的文件
     * @return 是否受支持
     */
    public static bool is_supported_file (GLib.File file) {
        string? name = file.get_basename ();
        if (name == null) {
            return false;
        }

        if (ImageP.ImageList.is_supported_name (name)) {
            return true;
        }

        bool uncertain;
        string content_type = GLib.ContentType.guess (name, null, out uncertain);
        return ImageP.ImageList.is_supported_mime (content_type);
    }

    /**
     * 自然排序比较器。
     *
     * 连续数字段按数值比较；其余字符按 casefold 后比较。自然部分相等时
     * 回退到原始文件名的字节序，保证排序稳定。
     *
     * @param a 左文件名
     * @param b 右文件名
     * @return a < b 为负，相等为 0，a > b 为正
     */
    public static int compare_names (string a, string b) {
        int index_a = 0;
        int index_b = 0;

        while (index_a < a.length && index_b < b.length) {
            bool digit_a = ImageP.ImageList.is_ascii_digit (a[index_a]);
            bool digit_b = ImageP.ImageList.is_ascii_digit (b[index_b]);

            if (digit_a && digit_b) {
                int end_a = index_a;
                while (end_a < a.length && ImageP.ImageList.is_ascii_digit (a[end_a])) {
                    end_a++;
                }

                int end_b = index_b;
                while (end_b < b.length && ImageP.ImageList.is_ascii_digit (b[end_b])) {
                    end_b++;
                }

                int comparison = ImageP.ImageList.compare_digit_runs (
                    a, index_a, end_a, b, index_b, end_b);
                if (comparison != 0) {
                    return comparison;
                }

                index_a = end_a;
                index_b = end_b;
            } else {
                int next_a = index_a;
                unichar char_a;
                a.get_next_char (ref next_a, out char_a);

                int next_b = index_b;
                unichar char_b;
                b.get_next_char (ref next_b, out char_b);

                string folded_a = char_a.to_string ().casefold ();
                string folded_b = char_b.to_string ().casefold ();
                int comparison = GLib.strcmp (folded_a, folded_b);
                if (comparison != 0) {
                    return comparison;
                }

                index_a = next_a;
                index_b = next_b;
            }
        }

        if (index_a < a.length) {
            return 1;
        }

        if (index_b < b.length) {
            return -1;
        }

        return GLib.strcmp (a, b);
    }

    private void select_index (int index) {
        this.current_index = index;
        this.current_file = this.files.get (index);
        this.current_changed (index);
    }

    private void append_entry (GLib.GenericArray<GLib.File> entries,
                               GLib.File directory,
                               GLib.FileInfo info) {
        string? name = info.get_name ();
        if (name == null || name == "") {
            return;
        }

        if (info.get_file_type () != GLib.FileType.REGULAR) {
            return;
        }

        if (name.has_prefix (".")) {
            return;
        }

        if (!ImageP.ImageList.is_supported_name (name)) {
            string? content_type = info.get_content_type ();
            if (content_type == null || !ImageP.ImageList.is_supported_mime (content_type)) {
                return;
            }
        }

        entries.add (directory.get_child (name));
    }

    private async void close_enumerator (GLib.FileEnumerator enumerator) {
        try {
            yield enumerator.close_async (GLib.Priority.DEFAULT, null);
        } catch (GLib.Error e) {
            debug ("Cannot close directory enumerator: %s", e.message);
        }
    }

    private async bool is_regular_file (GLib.File file, GLib.Cancellable? cancellable) {
        try {
            GLib.FileInfo info = yield file.query_info_async (
                "standard::type",
                GLib.FileQueryInfoFlags.NONE,
                GLib.Priority.DEFAULT,
                cancellable);
            return info.get_file_type () == GLib.FileType.REGULAR;
        } catch (GLib.Error e) {
            if (e is GLib.IOError.CANCELLED) {
                // 调用方在取消后不会再使用结果，交由后续检查统一处理。
                return false;
            }

            debug ("Cannot stat %s: %s", file.get_parse_name (), e.message);
            return false;
        }
    }

    private static int compare_files (GLib.File a, GLib.File b) {
        string name_a = a.get_basename () ?? "";
        string name_b = b.get_basename () ?? "";
        return ImageP.ImageList.compare_names (name_a, name_b);
    }

    private static int find_file (GLib.GenericArray<GLib.File> entries, GLib.File file) {
        for (int i = 0; i < entries.length; i++) {
            if (entries.get (i).equal (file)) {
                return i;
            }
        }

        return -1;
    }

    private static bool is_supported_mime (string content_type) {
        if (content_type == "") {
            return false;
        }

        string folded = content_type.casefold ();
#if HAVE_GLYCIN
        if (ImageP.ImageList.is_glycin_animation_mime (folded)) {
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

#if HAVE_GLYCIN
    /**
     * glycin 动画加载路径覆盖的扩展名。
     *
     * `ImageLoader` 把 GIF / WebP / AVIF / JXL / APNG 交给 `Gly.Loader`；其中
     * 前四种通常也由 gdk-pixbuf 枚举，参考环境缺失的只有 `apng`。这里全部
     * 列出，保证在 gdk-pixbuf 未提供对应静态 loader 的系统上目录浏览仍与
     * 解码路径一致。无 glycin 构建不进入本函数。
     */
    private static bool is_glycin_animation_extension (string folded) {
        return folded == "gif" || folded == "webp" || folded == "avif" ||
               folded == "jxl" || folded == "apng";
    }

    /** 与 %is_glycin_animation_extension 对应的 MIME 集合。 */
    private static bool is_glycin_animation_mime (string folded) {
        return folded == "image/gif" || folded == "image/webp" ||
               folded == "image/avif" || folded == "image/jxl" ||
               folded == "image/apng";
    }
#endif

    private static bool is_ascii_digit (char character) {
        return character >= '0' && character <= '9';
    }

    private static int compare_digit_runs (string a, int start_a, int end_a,
                                           string b, int start_b, int end_b) {
        int first_a = start_a;
        while (first_a < end_a && a[first_a] == '0') {
            first_a++;
        }

        int first_b = start_b;
        while (first_b < end_b && b[first_b] == '0') {
            first_b++;
        }

        int length_a = end_a - first_a;
        int length_b = end_b - first_b;
        if (length_a != length_b) {
            return length_a < length_b ? -1 : 1;
        }

        for (int i = 0; i < length_a; i++) {
            if (a[first_a + i] != b[first_b + i]) {
                return a[first_a + i] < b[first_b + i] ? -1 : 1;
            }
        }

        return 0;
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
