// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 ImageP contributors

#include <glib.h>

#ifdef __GLIBC__
#include <malloc.h>

/*
 * 固定 glibc 的 mmap 阈值为 4 MiB。
 *
 * 默认情况下 glibc 会依据最近释放的大块动态抬高 mmap 阈值，导致 24 MiB 级的
 * 像素缓冲释放后仍留在 malloc arena 中（free 不归还操作系统）。固定阈值后，
 * 大块像素缓冲的 free 会直接 munmap，连览多张 4K 图片时 RSS 不会持续累积。
 */
void imagep_tune_allocator (void) {
    mallopt (M_MMAP_THRESHOLD, 4 * 1024 * 1024);
}
#else
void imagep_tune_allocator (void) {
}
#endif