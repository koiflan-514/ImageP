/* test-image-loader.vala
 *
 * Copyright (c) 2026 ImageP contributors
 *
 * SPDX-License-Identifier: MIT
 */

/**
 * 加载器实例可创建且支持格式列表非空。
 */
private void test_loader_created () {
    // TODO: 后续阶段替换为 TESTING.md 中 L1-LOAD-01…08 的完整用例。
    var loader = new ImageP.ImageLoader ();
    assert (loader != null);
    assert (ImageP.ImageLoader.supported_mime_types ().length > 0);
}

/**
 * 测试入口。
 *
 * @param args 进程命令行参数
 * @return GLib 测试退出码
 */
int main (string[] args) {
    GLib.Test.init (ref args);
    GLib.Test.add_func ("/image-loader/create", test_loader_created);
    return GLib.Test.run ();
}