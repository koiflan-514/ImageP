/* image-list.vala
 *
 * Copyright (c) 2026 ImageP contributors
 *
 * SPDX-License-Identifier: MIT
 */

namespace ImageP {

/**
 * 单个目录内图片的有序列表。
 *
 * v0.1 开发第一阶段只提供可编译骨架：属性保持空列表不变量，目录枚举、
 * 过滤、自然排序与循环导航由后续阶段实现。
 */
public class ImageList : GLib.Object {

    /** 当前索引；空列表为 -1。 */
    public int current_index { get; private set; default = -1; }

    /** 列表长度；空列表为 0。 */
    public int count { get; private set; default = 0; }

    /** 当前文件；空列表为 null。 */
    public GLib.File? current_file { get; private set; default = null; }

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
     * 骨架阶段列表恒为空，因此总是返回 null。
     *
     * @param index 从 0 开始的索引
     * @return 对应文件；越界时返回 null
     */
    public GLib.File? file_at (int index) {
        return null;
    }

    /**
     * 异步枚举文件所在目录，过滤、排序并定位到该文件。
     *
     * 骨架阶段不做枚举，固定返回 false。
     *
     * @param file 当前文件
     * @param cancellable 请求的取消令牌
     * @return 列表是否非空
     * @throws GLib.IOError 目录不可读时（后续阶段实现）
     */
    public async bool open (GLib.File file,
                            GLib.Cancellable? cancellable = null)
                            throws GLib.Error {
        // TODO: 使用 enumerate_children_async 构建列表并定位当前文件。
        return false;
    }

    /**
     * 前进到下一张图片，末尾时回到第一张。
     *
     * 骨架阶段为空操作。
     *
     * @return 索引是否发生变化
     */
    public bool next () {
        return false;
    }

    /**
     * 后退到上一张图片，首张时回到最后一张。
     *
     * 骨架阶段为空操作。
     *
     * @return 索引是否发生变化
     */
    public bool previous () {
        return false;
    }

    /**
     * 判断文件名是否属于受支持的图片。
     *
     * 骨架阶段始终返回 false。
     *
     * @param filename 文件名
     * @return 是否受支持
     */
    public static bool is_supported_name (string filename) {
        return false;
    }

    /**
     * 判断文件是否属于受支持的图片。
     *
     * 骨架阶段始终返回 false。
     *
     * @param file 待判断的文件
     * @return 是否受支持
     */
    public static bool is_supported_file (GLib.File file) {
        return false;
    }

    /**
     * 自然排序比较器。
     *
     * 骨架阶段退化为字节序比较；数字感知与大小写折叠由后续阶段实现。
     *
     * @param a 左文件名
     * @param b 右文件名
     * @return a < b 为负，相等为 0，a > b 为正
     */
    public static int compare_names (string a, string b) {
        return GLib.strcmp (a, b);
    }
}

}