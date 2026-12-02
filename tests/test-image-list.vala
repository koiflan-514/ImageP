/* test-image-list.vala
 *
 * Copyright (c) 2026 ImageP contributors
 *
 * SPDX-License-Identifier: MIT
 */

/**
 * 空列表的不变量：count == 0、current_index == -1、current_file == null。
 */
private void test_empty_list () {
    // TODO: 后续阶段替换为 TESTING.md 中 L1-LIST-01…12 的完整用例。
    var list = new ImageP.ImageList ();
    assert (list.count == 0);
    assert (list.current_index == -1);
    assert (list.current_file == null);
}

/**
 * 测试入口。
 *
 * @param args 进程命令行参数
 * @return GLib 测试退出码
 */
int main (string[] args) {
    GLib.Test.init (ref args);
    GLib.Test.add_func ("/image-list/empty", test_empty_list);
    return GLib.Test.run ();
}