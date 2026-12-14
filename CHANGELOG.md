# 更新记录

## 0.2.2 · 2026-12-14

- 保留 `src/readme(第3版).md`、`docs/(github)/readme.md`、`docs/a,github,doc.md` 等路径中的间距与大小写。行号筛选和 PR 增量检查使用相同规则。
- 保留独立的非 ASCII 后缀域名和双冒号标识符，例如 `github.中国`、`github.рф` 和 `github::actions`。普通括号内的正文仍能检查。

## 0.2.1 · 2026-12-13

- 修复正文中出现 `node.js`、`github_api`、`a/b` 或版本号时整句漏检的问题。保留名称内部拼写和边界不明的混排路径。
- `prose_blocks` 只统计含可检查字符的片段。仅剩标点的片段不再满足 `--require-prose`，严格导出会退出 2 且不生成文件。
- 区分损坏的补丁与无法映射到目标正文的行号，后者提示 `Cannot map diff lines`。

## 0.2.0 · 2026-12-12

- 严格解析目标补丁时拒绝超出声明行数的正文、损坏的后续块头和孤立的文件头。三个命令均在输出前报错，宽松库接口保持兼容。
- 保护正文中可识别的中英文混排路径、域名及复合标识符，避免插入空格或替换名称中的术语。相邻的普通正文仍可修复。
- 修复 `--changed-from` 在含独立 CR 的文档中可能选错历史段落的问题。遇到跨多个正文行的变更或越界新增行时拒绝处理。
- 文本模式的 `check` 在没有可检查正文时向 stderr 输出警告，保留退出码 `0`。JSON 模式继续在报告中给出原因。
- `fix --require-prose` 在零片段时退出 `2`，不创建输出文件。库新增 `fix_prose_with_coverage`，同时返回导出文本和本次检查结果。
- `format_diagnostics_json` 单独收到 `skipped_reason` 时也会保留该字段。

## 0.1.1 · 2026-12-11

- `check` 的 JSON 报告新增 `prose_blocks`，记录选定行内实际检查的正文片段数；为 `0` 时附带 `skipped_reason`（例如 `unclosed frontmatter`），可区分「检查过没问题」与「没有检查到正文」。退出码默认保持兼容。
- 新增 `--require-prose`：选定范围内没有可检查正文时，在标准错误流说明原因并退出 `2`。可与 `--require-target` 组合，让补丁路径未匹配和未检查到正文分别报错。
- 库新增 `check_prose_with_coverage`，返回带覆盖信息的 `ProseCheck`；`format_diagnostics_json` 接受可选的 `prose_blocks` 和 `skipped_reason`，与 CLI 报告字段保持一致。

## 0.1.0 · 2026-12-11

- 支持中文 Markdown 单行正文的中英文间距和术语大小写检查，可用团队词典覆盖内置拼写。纯文本 ATX 标题支持按需检查。
- 支持命令行和 JSON 报告。可按指定行号或 Git 补丁筛选检查范围，`--require-target` 会报告目标文件未匹配或补丁块不完整的错误。
- `diff` 生成带文件路径的零上下文补丁，可用 `git apply --unidiff-zero` 应用。`fix` 将结果导出到新文件，并保留原有行尾和受保护的 Markdown 内容。
- 修复扩展 B 区汉字旁的术语漏检。例如 `𠮷github` 现在一次修为 `𠮷 GitHub`，第二次执行时结果保持一致。
- 用法与支持范围见 [README](README.md)。
