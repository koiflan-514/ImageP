# 贡献指南

感谢你为 ImageP 做出贡献。

## 行为准则

参与者应当保持**尊重、专业、聚焦技术**：欢迎不同经验与观点，禁止人身攻击、
骚扰、歧视或与项目无关的争论。

---

## 1. 功能冻结与范围控制

ImageP v0.1 **处于功能冻结状态**。范围以 [docs/SPEC.md](docs/SPEC.md) 为唯一
依据：

- **新增功能**必须先修改 `docs/SPEC.md`（补充需求编号、验收标准与范围说明），
  在 issue 中讨论并取得维护者同意后，才能开始实现。**禁止**在 PR 中直接加入
  未列入 SPEC 的功能。
- Bug 修复、文档、测试、性能优化与不改变行为的重构可以直接提交。
- SPEC 的“范围外”条目（编辑、幻灯片、缩略图墙、插件等）不得因实现便利
  而顺带引入。i18n 已列入 SPEC FR-16，新增/修改 UI 文案须同步翻译。
- 快捷键、依赖下限、平台约束（Wayland-only）等权威决策不得擅自更改。

目的：防止范围蔓延，保证 v0.1 按验收标准收敛。

---

## 2. 开发流程

1. **Fork 仓库并创建分支**。建议分支名前缀：
   - `feat/<简短描述>`
   - `fix/<简短描述>`
   - `docs/<简短描述>`
   - `test/<简短描述>`
   - `refactor/<简短描述>`
2. **阅读规范**：[docs/CODING_STYLE.md](docs/CODING_STYLE.md)、
   [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)、[docs/SPEC.md](docs/SPEC.md)。
3. **编码**：遵循 4 空格缩进、100 列上限、K&R 大括号、命名与成员顺序、
   `this.` 前缀、显式命名空间、Valadoc、错误处理与线程规则。
4. **本地构建与单元测试**：

   ```bash
   meson setup build
   ninja -C build
   meson test -C build
   ```

5. **人工检查**：在真实 Wayland 会话中执行
   [docs/TESTING.md](docs/TESTING.md) 中与改动相关的 L2 项；涉及性能的改动还需
   运行 L3。
6. **提交**：使用 Conventional Commits（见第 3 节），保持提交聚焦、可审查。
7. **发起 PR**：描述改动、关联 issue、粘贴测试结果与人工检查记录（见第 4 节）。

开发环境、依赖安装、调试与安装命令见 [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)。

---

## 3. 提交信息规范

提交信息**必须**遵循 [Conventional Commits](https://www.conventionalcommits.org/zh-hans/v1.0.0/)：

```text
<type>(<scope>): <subject>

<body>

<footer>
```

### 3.1 允许的 type

| type | 用途 |
| --- | --- |
| `feat` | 新功能（必须已获 SPEC 批准） |
| `fix` | 缺陷修复 |
| `docs` | 仅文档变更 |
| `style` | 格式、空白、命名等不改变行为的调整 |
| `refactor` | 不改变外部行为的重构 |
| `test` | 新增或修改测试 |
| `chore` | 构建、依赖、工具、杂项维护 |

### 3.2 规则

- `subject` 使用祈使语气、简洁明确，不以句号结尾；建议不超过 72 个字符。
- `scope` 可选，建议使用模块名：`app`、`window`、`view`、`loader`、`list`、
  `build`、`docs`、`test`。
- 一个提交只做一件事；不要混入无关格式化。
- 破坏性变更必须在 footer 写 `BREAKING CHANGE: <说明>`；v0.1 冻结期内原则上
  不允许破坏性变更。
- 不要提交生成物（`build/`、`.gresource`、缓存等）。

### 3.3 示例

```text
feat(list): add natural sort for numeric file names
```

```text
fix(loader): cancel in-flight decode when switching images

Keep the previous texture visible until the replacement is ready, and do not
show a toast for LoaderError.CANCELLED.

Closes #42
```

```text
docs(testing): document 4K open-to-display measurement
```

```text
test(list): cover circular navigation boundaries
```

```text
refactor(view): extract zoom anchor calculation
```

```text
chore(build): require gtk4 >= 4.12
```

```text
style(window): normalize spacing to project rules
```

---

## 4. PR 检查清单

在 PR 描述中逐项确认：

- [ ] 改动范围与 `docs/SPEC.md` 一致；新功能已先修改 SPEC 并获得同意。
- [ ] 代码遵循 [docs/CODING_STYLE.md](docs/CODING_STYLE.md)。
- [ ] `ninja -C build` 成功，且没有新增编译警告。
- [ ] `meson test -C build` 全部通过。
- [ ] 在真实 Wayland 会话中执行了相关 L2 人工检查项，并附结果。
- [ ] 涉及性能的改动附 L3 测量数据，指标未回退。
- [ ] 新增/修改的公开符号有 Valadoc，首行摘要带句号。
- [ ] 没有引入 libgee、Blueprint、`.ui` 模板或范围外依赖。
- [ ] 没有空 `catch`；IO/解码错误有 Toast 或日志。
- [ ] 工作线程没有触碰 GTK；`Gdk.Texture` 在主线程创建。
- [ ] 未使用已弃用的 GTK/libadwaita API。
- [ ] 提交信息符合 Conventional Commits。
- [ ] 用户可见的变更已更新 `CHANGELOG.md` 的 `[Unreleased]` 段。
- [ ] 文档/注释为简体中文；UI 文案为英文 msgid 且经 `_()` 包裹，`po/zh_CN.po` 已同步并通过 `msgfmt` 校验。
- [ ] 未提交构建产物、缓存或编辑器临时文件。

维护者合并前应确认：CI/本地测试通过、无未解决的设计分歧、变更可回滚。

---

## 5. 报告 Issue

请先搜索现有 issue，避免重复。报告必须包含：

1. **环境**
   - 发行版与版本、内核版本；
   - 会话类型（`echo $XDG_SESSION_TYPE`）与合成器（niri 等）；
   - ImageP 版本/提交；
   - `valac --version`、`pkg-config --modversion gtk4`、
     `pkg-config --modversion libadwaita-1`、`pkg-config --modversion glib-2.0`；
   - 是否使用 HiDPI、缩放比例。
2. **复现步骤**：从启动命令开始，逐步、可重复；注明使用的图片类型/尺寸/大小。
3. **期望行为**与实际行为。
4. **日志**：

   ```bash
   G_MESSAGES_DEBUG=all ./build/src/imagep <文件> 2> imagep.log
   ```

   崩溃时附 backtrace（如可获得）：

   ```bash
   gdb --args ./build/src/imagep <文件>
   ```

5. **附加信息**：截图/录屏、是否可公开的样本文件、最近是否更换会话或升级
   GTK/libadwaita。

安全或隐私问题请勿公开敏感文件内容；可先用同类型生成的样本复现。

---

## 6. 代码审查与沟通

- 审查聚焦正确性、可维护性、Wayland 约束、线程安全与性能。
- 对事不对人；提出问题时说明原因与可操作的修改建议。
- 作者应及时响应 review；超过合理时间无活动的 PR 可能被关闭，但可随时重开。
- 大型改动请先开 issue 讨论设计，避免一次性提交难以审查的 PR。

---

## 7. 许可证

本项目以 `GPL-3.0-or-later`（GNU 通用公共许可证第 3 版或任何更新版本）
发布，详见 [LICENSE](LICENSE)。提交贡献即表示你同意将贡献按同一许可证
授权。

再次感谢你的贡献。
