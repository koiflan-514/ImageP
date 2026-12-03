// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

namespace ImageP {

/**
 * gettext 域名，必须与 meson i18n.gettext() 的包名一致。
 */
public const string GETTEXT_PACKAGE = "imagep";

/**
 * 标记用户可见文案并返回当前 locale 的译文。
 *
 * 仅用于界面字符串；日志、debug 输出与面向开发者的错误细节保持英文且
 * 不经过此函数，避免翻译破坏诊断信息。无译文时 dgettext 原样返回 msgid。
 *
 * @param message 英文源文案（POT 中的 msgid）
 * @return 当前 locale 对应的译文
 */
public unowned string _ (string message) {
    return GLib.dgettext (GETTEXT_PACKAGE, message);
}

}