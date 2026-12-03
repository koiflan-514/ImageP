// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

private class LoadOutcome : GLib.Object {
    public ImageP.LoadResult? result = null;
    public GLib.Error? error = null;
    public int callbacks = 0;
}

#if HAVE_GLYCIN
private class FrameOutcome : GLib.Object {
    public ImageP.Frame? frame = null;
    public GLib.Error? error = null;
}
#endif

private string make_tmp_dir (string tag) throws GLib.Error {
    return GLib.DirUtils.make_tmp ("imagep-" + tag + "-XXXXXX");
}

private void write_bytes_file (string directory, string name, string contents)
        throws GLib.Error {
    string path = GLib.Path.build_filename (directory, name);
    GLib.FileUtils.set_contents (path, contents);
}

private void write_png (string path, int width, int height) throws GLib.Error {
    var pixbuf = new Gdk.Pixbuf (Gdk.Colorspace.RGB, true, 8, width, height);
    pixbuf.fill (0x336699ff);
    pixbuf.save (path, "png");
}

#if HAVE_GLYCIN
/* 内嵌测试素材：ImageMagick 生成，2 帧/4x4/每帧 100ms；单帧；截断的 GIF。 */
private const string ANIM_TWO_FRAME_GIF =
    "R0lGODlhBAAEAPAAAP8AAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQAAAAAACwAAAAABAAEAAAC" +
    "BISPCQUAIfkEAAAAAAAsAAAAAAQABACAAAD/AAAAAgSEjwkFADs=";
private const string ANIM_SINGLE_FRAME_GIF =
    "R0lGODlhBAAEAPAAAACAAAAAACH5BAAAAAAALAAAAAAEAAQAAAIEhI8JBQA7";
private const string ANIM_BROKEN_GIF =
    "R0lGODlhBAAEAPAAAP8AAAAAACH/C05FVFNDQVBF";

private bool glycin_supports_gif () {
    foreach (unowned string mime in Gly.Loader.get_mime_types ()) {
        if (mime == "image/gif") {
            return true;
        }
    }

    return false;
}

private void write_base64_file (string directory, string name,
                                string encoded) throws GLib.Error {
    string path = GLib.Path.build_filename (directory, name);
    GLib.FileUtils.set_data (path, GLib.Base64.decode (encoded));
}

private FrameOutcome fetch_next_frame (ImageP.Animation animation) {
    var outcome = new FrameOutcome ();
    var loop = new GLib.MainLoop (null, false);
    uint timeout_id = GLib.Timeout.add_seconds (10, () => {
        loop.quit ();
        return false;
    });

    animation.next_frame.begin (null, (obj, res) => {
        try {
            outcome.frame = animation.next_frame.end (res);
        } catch (GLib.Error e) {
            outcome.error = e;
        }
        loop.quit ();
    });

    loop.run ();
    if (timeout_id != 0) {
        GLib.Source.remove (timeout_id);
    }

    return outcome;
}
#endif

private LoadOutcome perform_load (ImageP.ImageLoader loader,
                                  GLib.File file,
                                  GLib.Cancellable? cancellable) {
    var outcome = new LoadOutcome ();
    var loop = new GLib.MainLoop (null, false);
    uint timeout_id = GLib.Timeout.add_seconds (10, () => {
        loop.quit ();
        return false;
    });

    loader.load.begin (file, cancellable, (obj, res) => {
        outcome.callbacks++;
        try {
            outcome.result = loader.load.end (res);
        } catch (GLib.Error e) {
            outcome.error = e;
        }
        loop.quit ();
    });

    loop.run ();
    if (timeout_id != 0) {
        GLib.Source.remove (timeout_id);
    }

    return outcome;
}

private int loader_error_code (GLib.Error? error) {
    if (error == null) {
        return -1;
    }

    try {
        // 判空已证明非 null。
        throw (!) error;
    } catch (ImageP.LoaderError e) {
        return e.code;
    } catch (GLib.Error e) {
        return -1;
    }
}

private void assert_loader_error (LoadOutcome outcome, int code) {
    GLib.assert_cmpint (outcome.callbacks, GLib.CompareOperator.EQ, 1);
    GLib.assert_true (outcome.result == null);
    GLib.assert_cmpint (loader_error_code (outcome.error),
                        GLib.CompareOperator.EQ, code);
}

private bool is_cancellation_error (GLib.Error? error) {
    if (error == null) {
        return false;
    }

    return error is ImageP.LoaderError.CANCELLED
        || error is GLib.IOError.CANCELLED;
}

private void assert_cancelled_error (LoadOutcome outcome,
                                     GLib.Cancellable cancellable) {
    GLib.assert_cmpint (outcome.callbacks, GLib.CompareOperator.EQ, 1);
    GLib.assert_true (outcome.result == null);
    GLib.assert_true (is_cancellation_error (outcome.error));
    // 加载器不得为保留错误域而清除调用方令牌的取消状态。
    GLib.assert_true (cancellable.is_cancelled ());
}

private unowned ImageP.LoadResult require_result (LoadOutcome outcome) {
    GLib.assert_true (outcome.error == null);
    GLib.assert_true (outcome.result != null);
    // 上面的断言已保证非 null。
    return (!) outcome.result;
}

private void remove_tree (string path) {
    try {
        var directory = GLib.Dir.open (path, 0);
        unowned string? name;
        while ((name = directory.read_name ()) != null) {
            string child = GLib.Path.build_filename (path, name);
            if (GLib.FileUtils.test (child, GLib.FileTest.IS_DIR)) {
                remove_tree (child);
            } else {
                GLib.FileUtils.unlink (child);
            }
        }
    } catch (GLib.FileError e) {
        GLib.debug ("Cannot clean up %s: %s", path, e.message);
    }

    GLib.DirUtils.remove (path);
}

/**
 * L1-LOAD-01：不存在的文件映射为 LoaderError.IO。
 */
private void test_missing_file () {
    string directory = "";
    try {
        directory = make_tmp_dir ("load01");
        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "missing.png"));

        var loader = new ImageP.ImageLoader ();
        LoadOutcome outcome = perform_load (loader, target, null);
        assert_loader_error (outcome, ImageP.LoaderError.IO);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LOAD-02：不受支持的扩展名映射为 LoaderError.UNSUPPORTED_FORMAT。
 */
private void test_unsupported_format () {
    string directory = "";
    try {
        directory = make_tmp_dir ("load02");
        write_bytes_file (directory, "note.txt", "plain text, not an image");
        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "note.txt"));

        GLib.assert_false (ImageP.ImageLoader.is_supported (target));

        var loader = new ImageP.ImageLoader ();
        LoadOutcome outcome = perform_load (loader, target, null);
        assert_loader_error (outcome, ImageP.LoaderError.UNSUPPORTED_FORMAT);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LOAD-03：伪造扩展名的损坏数据映射为 LoaderError.DECODE。
 */
private void test_corrupt_png () {
    string directory = "";
    try {
        directory = make_tmp_dir ("load03");
        write_bytes_file (directory, "broken.png",
                          "this is definitely not a PNG file, just random bytes 1234567890");
        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "broken.png"));

        var loader = new ImageP.ImageLoader ();
        LoadOutcome outcome = perform_load (loader, target, null);
        assert_loader_error (outcome, ImageP.LoaderError.DECODE);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LOAD-04：空文件映射为 LoaderError.DECODE。
 */
private void test_empty_png () {
    string directory = "";
    try {
        directory = make_tmp_dir ("load04");
        write_bytes_file (directory, "empty.png", "");
        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "empty.png"));

        var loader = new ImageP.ImageLoader ();
        LoadOutcome outcome = perform_load (loader, target, null);
        assert_loader_error (outcome, ImageP.LoaderError.DECODE);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LOAD-05：加载前已取消的请求抛取消错误且不发布纹理。
 *
 * 受 Vala async/GTask 机制影响，取消错误域可能是 LoaderError 或 IOError。
 */
private void test_cancelled_before_load () {
    string directory = "";
    try {
        directory = make_tmp_dir ("load05");
        string path = GLib.Path.build_filename (directory, "valid.png");
        write_png (path, 32, 24);
        GLib.File target = GLib.File.new_for_path (path);

        var loader = new ImageP.ImageLoader ();
        var cancellable = new GLib.Cancellable ();
        cancellable.cancel ();

        LoadOutcome outcome = perform_load (loader, target, cancellable);
        assert_cancelled_error (outcome, cancellable);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LOAD-06：正常解码返回纹理与原始尺寸。
 */
private void test_decode_dimensions () {
    string directory = "";
    try {
        directory = make_tmp_dir ("load06");
        string path = GLib.Path.build_filename (directory, "valid.png");
        write_png (path, 64, 48);
        GLib.File target = GLib.File.new_for_path (path);

        GLib.assert_true (ImageP.ImageLoader.is_supported (target));

        var loader = new ImageP.ImageLoader ();
        LoadOutcome outcome = perform_load (loader, target, null);

        ImageP.LoadResult result = require_result (outcome);
        GLib.assert_cmpint (outcome.callbacks, GLib.CompareOperator.EQ, 1);
        GLib.assert_true (result.texture != null);
        GLib.assert_cmpint (result.width, GLib.CompareOperator.EQ, 64);
        GLib.assert_cmpint (result.height, GLib.CompareOperator.EQ, 48);
        GLib.assert_cmpstr (result.format_name, GLib.CompareOperator.EQ, "png");
        GLib.assert_cmpint ((int) result.file_size,
                            GLib.CompareOperator.GT, 0);
        GLib.assert_cmpint (result.texture.get_width (),
                            GLib.CompareOperator.EQ, 64);
        GLib.assert_cmpint (result.texture.get_height (),
                            GLib.CompareOperator.EQ, 48);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LOAD-07：取消不误报，且调用方令牌保持取消状态。
 */
private void test_cancel_not_misreported () {
    string directory = "";
    try {
        directory = make_tmp_dir ("load07");
        string path = GLib.Path.build_filename (directory, "valid.png");
        write_png (path, 16, 16);
        GLib.File target = GLib.File.new_for_path (path);

        var loader = new ImageP.ImageLoader ();
        var cancellable = new GLib.Cancellable ();
        cancellable.cancel ();

        LoadOutcome outcome = perform_load (loader, target, cancellable);
        assert_cancelled_error (outcome, cancellable);
        GLib.assert_false (outcome.error is ImageP.LoaderError.IO);
        GLib.assert_false (outcome.error is ImageP.LoaderError.DECODE);
        GLib.assert_false (outcome.error is ImageP.LoaderError.UNSUPPORTED_FORMAT);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LOAD-08：连续加载同一文件两次均成功且回调不重复。
 */
private void test_repeated_load () {
    string directory = "";
    try {
        directory = make_tmp_dir ("load08");
        string path = GLib.Path.build_filename (directory, "valid.png");
        write_png (path, 24, 12);
        GLib.File target = GLib.File.new_for_path (path);

        var loader = new ImageP.ImageLoader ();
        LoadOutcome first = perform_load (loader, target, null);
        ImageP.LoadResult first_result = require_result (first);
        GLib.assert_cmpint (first.callbacks, GLib.CompareOperator.EQ, 1);
        GLib.assert_cmpint (first_result.width, GLib.CompareOperator.EQ, 24);
        GLib.assert_cmpint (first_result.height, GLib.CompareOperator.EQ, 12);

        LoadOutcome second = perform_load (loader, target, null);
        ImageP.LoadResult second_result = require_result (second);
        GLib.assert_cmpint (second.callbacks, GLib.CompareOperator.EQ, 1);
        GLib.assert_cmpint (second_result.width, GLib.CompareOperator.EQ, 24);
        GLib.assert_cmpint (second_result.height, GLib.CompareOperator.EQ, 12);
        GLib.assert_cmpstr (second_result.format_name,
                            GLib.CompareOperator.EQ, "png");
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

#if HAVE_GLYCIN
/**
 * L1-ANIM-01：双帧 GIF 走 glycin 单遍加载，首帧 delay > 0，次帧纹理非空。
 */
private void test_animated_gif () {
    string directory = "";
    try {
        directory = make_tmp_dir ("anim01");
        write_base64_file (directory, "two.gif", ANIM_TWO_FRAME_GIF);
        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "two.gif"));

        var loader = new ImageP.ImageLoader ();
        LoadOutcome outcome = perform_load (loader, target, null);
        ImageP.LoadResult result = require_result (outcome);

        GLib.assert_true (result.is_animated);
        GLib.assert_true (result.animation != null);
        GLib.assert_cmpint (result.texture.get_width (),
                            GLib.CompareOperator.EQ, 4);
        GLib.assert_cmpint (result.texture.get_height (),
                            GLib.CompareOperator.EQ, 4);

        FrameOutcome frame = fetch_next_frame ((!) result.animation);
        GLib.assert_true (frame.error == null);
        GLib.assert_true (frame.frame != null);
        GLib.assert_true (((!) frame.frame).texture != null);
        GLib.assert_true (((!) frame.frame).delay_us > 0);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-ANIM-02：单帧 GIF 按静态图处理（delay == 0），不创建 Animation。
 */
private void test_single_frame_gif () {
    string directory = "";
    try {
        directory = make_tmp_dir ("anim02");
        write_base64_file (directory, "one.gif", ANIM_SINGLE_FRAME_GIF);
        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "one.gif"));

        var loader = new ImageP.ImageLoader ();
        LoadOutcome outcome = perform_load (loader, target, null);
        ImageP.LoadResult result = require_result (outcome);

        GLib.assert_false (result.is_animated);
        GLib.assert_true (result.animation == null);
        GLib.assert_cmpint (result.texture.get_width (),
                            GLib.CompareOperator.EQ, 4);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-ANIM-03：损坏 GIF 归一化为 LoaderError.DECODE。
 */
private void test_broken_gif () {
    string directory = "";
    try {
        directory = make_tmp_dir ("anim03");
        write_base64_file (directory, "broken.gif", ANIM_BROKEN_GIF);
        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "broken.gif"));

        var loader = new ImageP.ImageLoader ();
        LoadOutcome outcome = perform_load (loader, target, null);
        assert_loader_error (outcome, ImageP.LoaderError.DECODE);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}
#endif

/**
 * 测试入口。
 *
 * @param args 进程命令行参数
 * @return GLib 测试退出码
 */
int main (string[] args) {
    GLib.Test.init (ref args);
    GLib.Test.add_func ("/image-loader/L1-LOAD-01", test_missing_file);
    GLib.Test.add_func ("/image-loader/L1-LOAD-02", test_unsupported_format);
    GLib.Test.add_func ("/image-loader/L1-LOAD-03", test_corrupt_png);
    GLib.Test.add_func ("/image-loader/L1-LOAD-04", test_empty_png);
    GLib.Test.add_func ("/image-loader/L1-LOAD-05", test_cancelled_before_load);
    GLib.Test.add_func ("/image-loader/L1-LOAD-06", test_decode_dimensions);
    GLib.Test.add_func ("/image-loader/L1-LOAD-07", test_cancel_not_misreported);
    GLib.Test.add_func ("/image-loader/L1-LOAD-08", test_repeated_load);
#if HAVE_GLYCIN
    if (glycin_supports_gif ()) {
        GLib.Test.add_func ("/image-loader/L1-ANIM-01", test_animated_gif);
        GLib.Test.add_func ("/image-loader/L1-ANIM-02", test_single_frame_gif);
        GLib.Test.add_func ("/image-loader/L1-ANIM-03", test_broken_gif);
    }
#endif
    return GLib.Test.run ();
}