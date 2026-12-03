// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

/**
 * 记录列表信号次数，避免测试闭包触发信号连接的 C 函数指针告警。
 */
private class ListSignalRecorder : GLib.Object {
    public int changed_count = 0;
    public int current_count = 0;
    public int last_index = -2;

    public void on_changed () {
        this.changed_count++;
    }

    public void on_current_changed (int index) {
        this.current_count++;
        this.last_index = index;
    }
}

private string make_tmp_dir (string tag) throws GLib.Error {
    return GLib.DirUtils.make_tmp ("imagep-" + tag + "-XXXXXX");
}

private void write_text_file (string directory, string name, string contents)
        throws GLib.Error {
    string path = GLib.Path.build_filename (directory, name);
    GLib.FileUtils.set_contents (path, contents);
}

private string name_at (ImageP.ImageList list, int index) {
    GLib.File? file = list.file_at (index);
    if (file == null) {
        return "";
    }

    return file.get_basename () ?? "";
}

private bool open_list (ImageP.ImageList list, GLib.File file) throws GLib.Error {
    bool opened = false;
    GLib.Error? failure = null;
    var loop = new GLib.MainLoop (null, false);
    uint timeout_id = GLib.Timeout.add_seconds (10, () => {
        loop.quit ();
        return false;
    });

    list.open.begin (file, null, (obj, res) => {
        try {
            opened = list.open.end (res);
        } catch (GLib.Error e) {
            failure = e;
        }
        loop.quit ();
    });

    loop.run ();
    if (timeout_id != 0) {
        GLib.Source.remove (timeout_id);
    }

    if (failure != null) {
        // 判空已证明非 null。
        throw (!) failure;
    }

    return opened;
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
 * L1-LIST-01：数字段按数值比较，列表顺序为 IMG1、img2、img10。
 */
private void test_natural_sort () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list01");
        write_text_file (directory, "img2.png", "x");
        write_text_file (directory, "img10.png", "x");
        write_text_file (directory, "IMG1.png", "x");

        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "img2.png"));
        var list = new ImageP.ImageList ();
        var recorder = new ListSignalRecorder ();
        list.changed.connect (recorder.on_changed);
        list.current_changed.connect (recorder.on_current_changed);

        GLib.assert_true (open_list (list, target));
        GLib.assert_cmpint (list.count, GLib.CompareOperator.EQ, 3);
        GLib.assert_cmpint (list.current_index, GLib.CompareOperator.EQ, 1);
        GLib.assert_cmpstr (name_at (list, 0), GLib.CompareOperator.EQ, "IMG1.png");
        GLib.assert_cmpstr (name_at (list, 1), GLib.CompareOperator.EQ, "img2.png");
        GLib.assert_cmpstr (name_at (list, 2), GLib.CompareOperator.EQ, "img10.png");
        GLib.assert_true (list.current_file != null && list.current_file.equal (target));
        GLib.assert_cmpint (recorder.changed_count, GLib.CompareOperator.EQ, 1);
        GLib.assert_cmpint (recorder.current_count, GLib.CompareOperator.EQ, 1);
        GLib.assert_cmpint (recorder.last_index, GLib.CompareOperator.EQ, 1);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LIST-02：大小写不影响排序结果。
 */
private void test_case_insensitive () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list02");
        write_text_file (directory, "IMG1.PNG", "x");
        write_text_file (directory, "img2.png", "x");
        write_text_file (directory, "Img10.PNG", "x");

        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "img2.png"));
        var list = new ImageP.ImageList ();
        GLib.assert_true (open_list (list, target));

        GLib.assert_cmpint (list.count, GLib.CompareOperator.EQ, 3);
        GLib.assert_cmpstr (name_at (list, 0), GLib.CompareOperator.EQ, "IMG1.PNG");
        GLib.assert_cmpstr (name_at (list, 1), GLib.CompareOperator.EQ, "img2.png");
        GLib.assert_cmpstr (name_at (list, 2), GLib.CompareOperator.EQ, "Img10.PNG");

        GLib.assert_cmpint (
            ImageP.ImageList.compare_names ("IMG1.PNG", "img2.png"),
            GLib.CompareOperator.LT, 0);
        GLib.assert_cmpint (
            ImageP.ImageList.compare_names ("Img10.PNG", "img2.png"),
            GLib.CompareOperator.GT, 0);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LIST-03：自然部分相等时按原始名称字节序稳定排列。
 */
private void test_stable_tie_break () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list03");
        write_text_file (directory, "A.png", "x");
        write_text_file (directory, "a.png", "x");

        GLib.assert_cmpint (
            ImageP.ImageList.compare_names ("A.png", "a.png"),
            GLib.CompareOperator.LT, 0);
        GLib.assert_cmpint (
            ImageP.ImageList.compare_names ("a.png", "A.png"),
            GLib.CompareOperator.GT, 0);

        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "a.png"));
        var list = new ImageP.ImageList ();
        GLib.assert_true (open_list (list, target));

        GLib.assert_cmpint (list.count, GLib.CompareOperator.EQ, 2);
        GLib.assert_cmpstr (name_at (list, 0), GLib.CompareOperator.EQ, "A.png");
        GLib.assert_cmpstr (name_at (list, 1), GLib.CompareOperator.EQ, "a.png");
        GLib.assert_cmpint (list.current_index, GLib.CompareOperator.EQ, 1);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LIST-04：过滤非图片扩展名。
 */
private void test_filter_non_images () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list04");
        write_text_file (directory, "a.png", "x");
        write_text_file (directory, "b.txt", "x");
        write_text_file (directory, "c.pdf", "x");

        GLib.assert_true (ImageP.ImageList.is_supported_name ("a.png"));
        GLib.assert_false (ImageP.ImageList.is_supported_name ("b.txt"));
        GLib.assert_false (ImageP.ImageList.is_supported_name ("c.pdf"));

        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "a.png"));
        var list = new ImageP.ImageList ();
        GLib.assert_true (open_list (list, target));

        GLib.assert_cmpint (list.count, GLib.CompareOperator.EQ, 1);
        GLib.assert_cmpstr (name_at (list, 0), GLib.CompareOperator.EQ, "a.png");
        GLib.assert_true (list.file_at (1) == null);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LIST-05：隐藏文件不进入列表。
 */
private void test_filter_hidden () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list05");
        write_text_file (directory, "a.png", "x");
        write_text_file (directory, ".secret.png", "x");

        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "a.png"));
        var list = new ImageP.ImageList ();
        GLib.assert_true (open_list (list, target));

        GLib.assert_cmpint (list.count, GLib.CompareOperator.EQ, 1);
        GLib.assert_cmpstr (name_at (list, 0), GLib.CompareOperator.EQ, "a.png");
        GLib.assert_true (list.file_at (1) == null);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LIST-06：子目录不进入列表。
 */
private void test_filter_directories () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list06");
        write_text_file (directory, "a.png", "x");
        GLib.DirUtils.create (GLib.Path.build_filename (directory, "sub"), 511);

        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "a.png"));
        var list = new ImageP.ImageList ();
        GLib.assert_true (open_list (list, target));

        GLib.assert_cmpint (list.count, GLib.CompareOperator.EQ, 1);
        GLib.assert_cmpstr (name_at (list, 0), GLib.CompareOperator.EQ, "a.png");
        GLib.assert_true (list.file_at (1) == null);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LIST-07：空目录保持空列表不变量。
 */
private void test_empty_directory () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list07");
        string empty_dir = GLib.Path.build_filename (directory, "empty");
        GLib.DirUtils.create (empty_dir, 511);

        GLib.File target = GLib.File.new_for_path (empty_dir);
        var list = new ImageP.ImageList ();
        var recorder = new ListSignalRecorder ();
        list.changed.connect (recorder.on_changed);

        GLib.assert_false (open_list (list, target));
        GLib.assert_cmpint (list.count, GLib.CompareOperator.EQ, 0);
        GLib.assert_cmpint (list.current_index, GLib.CompareOperator.EQ, -1);
        GLib.assert_true (list.current_file == null);
        GLib.assert_true (list.file_at (0) == null);
        GLib.assert_cmpint (recorder.changed_count, GLib.CompareOperator.EQ, 1);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LIST-08：单文件列表不导航。
 */
private void test_single_file () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list08");
        write_text_file (directory, "only.png", "x");

        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "only.png"));
        var list = new ImageP.ImageList ();
        GLib.assert_true (open_list (list, target));
        GLib.assert_cmpint (list.count, GLib.CompareOperator.EQ, 1);
        GLib.assert_cmpint (list.current_index, GLib.CompareOperator.EQ, 0);

        var recorder = new ListSignalRecorder ();
        list.current_changed.connect (recorder.on_current_changed);

        GLib.assert_false (list.next ());
        GLib.assert_cmpint (list.current_index, GLib.CompareOperator.EQ, 0);
        GLib.assert_false (list.previous ());
        GLib.assert_cmpint (list.current_index, GLib.CompareOperator.EQ, 0);
        GLib.assert_cmpint (recorder.current_count, GLib.CompareOperator.EQ, 0);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LIST-09：末张前进循环到首张。
 */
private void test_wrap_forward () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list09");
        write_text_file (directory, "a1.png", "x");
        write_text_file (directory, "a2.png", "x");
        write_text_file (directory, "a3.png", "x");

        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "a3.png"));
        var list = new ImageP.ImageList ();
        GLib.assert_true (open_list (list, target));
        GLib.assert_cmpint (list.current_index, GLib.CompareOperator.EQ, 2);

        var recorder = new ListSignalRecorder ();
        list.current_changed.connect (recorder.on_current_changed);

        GLib.assert_true (list.next ());
        GLib.assert_cmpint (list.current_index, GLib.CompareOperator.EQ, 0);
        GLib.assert_cmpstr (name_at (list, list.current_index),
                            GLib.CompareOperator.EQ, "a1.png");
        GLib.assert_cmpint (recorder.current_count, GLib.CompareOperator.EQ, 1);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LIST-10：首张后退循环到末张。
 */
private void test_wrap_backward () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list10");
        write_text_file (directory, "a1.png", "x");
        write_text_file (directory, "a2.png", "x");
        write_text_file (directory, "a3.png", "x");

        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "a1.png"));
        var list = new ImageP.ImageList ();
        GLib.assert_true (open_list (list, target));
        GLib.assert_cmpint (list.current_index, GLib.CompareOperator.EQ, 0);

        var recorder = new ListSignalRecorder ();
        list.current_changed.connect (recorder.on_current_changed);

        GLib.assert_true (list.previous ());
        GLib.assert_cmpint (list.current_index, GLib.CompareOperator.EQ, 2);
        GLib.assert_cmpstr (name_at (list, list.current_index),
                            GLib.CompareOperator.EQ, "a3.png");
        GLib.assert_cmpint (recorder.current_count, GLib.CompareOperator.EQ, 1);
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LIST-11：被过滤掉的当前文件仍被插入并定位。
 */
private void test_insert_filtered_current () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list11");
        write_text_file (directory, "a.png", "x");
        write_text_file (directory, "b.png", "x");
        write_text_file (directory, "note.txt", "x");

        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "note.txt"));
        var list = new ImageP.ImageList ();
        GLib.assert_true (open_list (list, target));

        GLib.assert_cmpint (list.count, GLib.CompareOperator.EQ, 3);
        GLib.assert_cmpint (list.current_index, GLib.CompareOperator.EQ, 2);
        GLib.assert_true (list.current_file != null
                          && list.current_file.equal (target));
        GLib.assert_cmpstr (name_at (list, 0), GLib.CompareOperator.EQ, "a.png");
        GLib.assert_cmpstr (name_at (list, 1), GLib.CompareOperator.EQ, "b.png");
        GLib.assert_cmpstr (name_at (list, 2), GLib.CompareOperator.EQ, "note.txt");
    } catch (GLib.Error e) {
        GLib.assert_no_error (e);
    } finally {
        if (directory != "") {
            remove_tree (directory);
        }
    }
}

/**
 * L1-LIST-12：枚举完成后新增文件不会进入列表。
 */
private void test_no_directory_monitoring () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list12");
        write_text_file (directory, "a.png", "x");

        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "a.png"));
        var list = new ImageP.ImageList ();
        GLib.assert_true (open_list (list, target));
        GLib.assert_cmpint (list.count, GLib.CompareOperator.EQ, 1);

        write_text_file (directory, "c.png", "x");

        GLib.assert_cmpint (list.count, GLib.CompareOperator.EQ, 1);
        GLib.assert_true (list.file_at (1) == null);
        GLib.assert_false (list.next ());
        GLib.assert_cmpstr (name_at (list, list.current_index),
                            GLib.CompareOperator.EQ, "a.png");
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
 * L1-LIST-13：启用 glycin 时，gdk-pixbuf 未枚举的 .apng 也进入列表。
 *
 * 该用例只在 `-Dglycin=enabled/auto` 且依赖可用时编译并注册；无 glycin
 * 构建保持原有过滤行为（.apng 不被接受）。
 */
private void test_apng_supported_with_glycin () {
    string directory = "";
    try {
        directory = make_tmp_dir ("list13");
        write_text_file (directory, "a.png", "x");
        write_text_file (directory, "b.APNG", "x");

        GLib.assert_true (ImageP.ImageList.is_supported_name ("b.apng"));
        GLib.assert_true (ImageP.ImageList.is_supported_name ("b.APNG"));
        GLib.assert_true (ImageP.ImageList.is_supported_file (
            GLib.File.new_for_path (
                GLib.Path.build_filename (directory, "b.APNG"))));

        GLib.File target = GLib.File.new_for_path (
            GLib.Path.build_filename (directory, "a.png"));
        var list = new ImageP.ImageList ();
        GLib.assert_true (open_list (list, target));

        GLib.assert_cmpint (list.count, GLib.CompareOperator.EQ, 2);
        GLib.assert_cmpstr (name_at (list, 0), GLib.CompareOperator.EQ, "a.png");
        GLib.assert_cmpstr (name_at (list, 1), GLib.CompareOperator.EQ, "b.APNG");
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
    GLib.Test.add_func ("/image-list/L1-LIST-01", test_natural_sort);
    GLib.Test.add_func ("/image-list/L1-LIST-02", test_case_insensitive);
    GLib.Test.add_func ("/image-list/L1-LIST-03", test_stable_tie_break);
    GLib.Test.add_func ("/image-list/L1-LIST-04", test_filter_non_images);
    GLib.Test.add_func ("/image-list/L1-LIST-05", test_filter_hidden);
    GLib.Test.add_func ("/image-list/L1-LIST-06", test_filter_directories);
    GLib.Test.add_func ("/image-list/L1-LIST-07", test_empty_directory);
    GLib.Test.add_func ("/image-list/L1-LIST-08", test_single_file);
    GLib.Test.add_func ("/image-list/L1-LIST-09", test_wrap_forward);
    GLib.Test.add_func ("/image-list/L1-LIST-10", test_wrap_backward);
    GLib.Test.add_func ("/image-list/L1-LIST-11", test_insert_filtered_current);
    GLib.Test.add_func ("/image-list/L1-LIST-12", test_no_directory_monitoring);
#if HAVE_GLYCIN
    GLib.Test.add_func ("/image-list/L1-LIST-13", test_apng_supported_with_glycin);
#endif
    return GLib.Test.run ();
}
