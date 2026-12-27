# moonprose

[![MoonBit CI](https://github.com/Waysyou/moonprose/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Waysyou/moonprose/actions/workflows/ci.yml)
[![Mooncakes 0.2.5](https://img.shields.io/badge/Mooncakes-0.2.5-6750A4)](https://mooncakes.io/docs/Waysyou/moonprose@0.2.5)
[![MIT License](https://img.shields.io/badge/license-MIT-287D60)](LICENSE)

**检查中文 Markdown 的间距和术语大小写，按需只处理 PR 改动的行。** moonprose 用 MoonBit 解析 Markdown，定位正文后直接修改原文片段。可以先看补丁，再导出新文件，原稿保留。

```diff
-用github发布3份文档。命令是 `git status`。
+用 GitHub 发布 3 份文档。命令是 `git status`。
```

上例补了四个空格，把 `github` 改为 `GitHub`，行内命令保持原样。默认只检查顶层单行正文，跳过列表、表格、引用和代码块。[查看完整范围](#当前支持范围)

[快速开始](#快速开始) · [PR 增量评审](#pr-增量评审) · [GitHub Actions](#github-actions) · [CLI 参数](#cli) · [MoonBit 库示例](README.mbt.md) · [更新记录](CHANGELOG.md)

## 快速开始

### 从 Mooncakes 安装

安装 [MoonBit 工具链](https://docs.moonbitlang.com/zh-cn/latest/tutorial/tour.html) 后，在一个空目录中运行。下面的命令将程序装到当前目录的 `bin/` 下。

```sh
moon install Waysyou/moonprose/cmd/main@0.2.5 --bin ./bin
```

用 Bash 或 Git Bash 创建示例文件。也可以直接将这句话保存为 UTF-8 的 `demo.md`。

```bash
printf '%s\n' '用github发布3份文档。命令是 `git status`。' > demo.md
```

命令名是 `main`。Windows PowerShell 用户将 `./bin/main` 换成 `.\bin\main.exe`。逐行执行，第一次检查会报告 5 个问题并退出 `1`。

```sh
./bin/main check demo.md
./bin/main diff demo.md
./bin/main fix demo.md fixed.md
./bin/main check fixed.md --json --require-prose
```

最后一条命令应退出 `0`，报告中 `status` 为 `clean`，`issue_count` 为 `0`，`prose_blocks` 为 `1`。再次导出时请换一个文件名，`fix` 拒绝覆盖已有文件。

### 从源码运行

在仓库根目录直接运行自带示例。下文的 CLI 参考以 0.2.5 为准。

```sh
moon update
moon run cmd/main -- check examples/terminology.md
moon run cmd/main -- diff examples/terminology.md
```

| 没有可检查正文时 | 0.1.1 | 0.2.5 |
| --- | --- | --- |
| `check` 默认文本输出 | 无提示，退出 `0` | 向标准错误流写入警告，退出 `0` |
| `check --json` | 返回 `prose_blocks: 0` 和跳过原因 | 同左 |
| `check --require-prose` | 说明原因并退出 `2` | 同左 |
| `fix --require-prose` | 不支持此选项 | 说明原因并退出 `2`，不创建文件 |

## PR 增量评审

全文件检查会把历史正文的问题也列出来。传入 `--changed-from`，评审范围就收窄到本次 PR 新增或修改的顶层单行正文。以下是 `examples/pr_demo.md` 的导出对比。[示例文件](examples/pr_demo.md)

```sh
moon run cmd/main -- diff examples/pr_demo.md --changed-from examples/pr_demo.diff --require-target
```

| PR 中的位置 | 修复前 | 导出后 |
| --- | --- | --- |
| 改动的正文（第 14 行） | 在github上查看3个检查项。 | 在 GitHub 上查看 3 个检查项。 |
| 未改动的历史正文（第 10 行） | 历史任务用github归档了12份旧报告。 | 原样保留 |
| 改动的围栏代码（第 19 行） | `echo "github产物2份"` | 原样保留 |

`check` 和 `diff` 只读，`fix` 在目标目录完成临时写入后才将文件移到指定路径，拒绝覆盖已有路径。目标文件的 hunk 头或正文不合法，或补丁截断导致行数不足时，三个命令都报错退出 `2`。程序还会拒绝超出声明行数的增删行、上下文行和损坏的后续块头。CI 会收到失败退出码，`fix` 不会创建输出文件。

## GitHub Actions

把下面的工作流保存到使用方仓库的 `.github/workflows/prose.yml`。当 PR 涉及根目录的 `README.md` 时，它只检查该文件新增或修改的正文。示例使用 Mooncakes 0.2.5，检查结果以 JSON 写入任务日志，不改动仓库。

```yaml
name: Check README prose
on:
  pull_request:
    paths: ['README.md']
permissions:
  contents: read
jobs:
  prose:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803 # v6
        with:
          fetch-depth: 0
          persist-credentials: false
      - uses: moonbit-community/setup-moonbit@04293a8a813bfd4b6c2fce22701b52ae1050d100
      - name: Check changed lines
        env:
          BASE_SHA: ${{ github.event.pull_request.base.sha }}
        run: |
          moon install Waysyou/moonprose/cmd/main@0.2.5 --bin "$RUNNER_TEMP/moonprose"
          git diff --no-color --no-renames -U0 "$BASE_SHA" HEAD -- README.md > "$RUNNER_TEMP/readme.diff"
          cli="$RUNNER_TEMP/moonprose/main"
          if [ -f "$cli.exe" ]; then cli="$cli.exe"; fi
          "$cli" check README.md --json --require-target \
            --changed-from "$RUNNER_TEMP/readme.diff"
```

工作流比较 PR 的目标分支提交和 GitHub 检出的合并结果。发现排版问题时退出 `1`。目标文件被删除、补丁无法匹配或读取失败时，任务也会失败。仅删除部分行或只改代码块时，允许零片段并在 JSON 中说明原因。若团队要求每次都检查到正文，给最后一条命令加上 `--require-prose`。

## 验证结果

| 验证方式 | 结果 |
| --- | --- |
| [真实文档抽样](docs/validation.md) | 6 个开源项目的 16 份文档，共 6,664 行。检查了 1,582 个正文片段，在 2 份文档中提出 8 处空格建议。 |
| [模拟 PR](docs/validation.md#只改-pr-新增的正文) | 在每份文档副本末尾追加相同的测试内容。16 次共检出 80 条预设问题，历史段落与六类受保护内容均未改动。 |
| [命令行基准](docs/benchmarks.md) | Windows 11、Ryzen 7 7735H 上，`f7581ef` 检查 5 MiB 合成文档并输出 JSON，五次运行的中位耗时约 236 毫秒。 |

## 当前支持范围

默认检查和修复 UTF-8 Markdown 中**顶层单行正文段落的直接纯文本**。间距规则在相邻汉字与 ASCII 英文字母或数字之间插入一个空格。目前覆盖基本区、扩展 A 和 B、兼容表意文字区，以及 `〇`、`々`。其他汉字区段、假名、韩文、全角数字和带重音的拉丁字母不触发此规则。术语规则只处理正文中可确认边界的 GitHub、MoonBit、JavaScript、TypeScript 和 macOS，保留域名、文件路径与复合标识符中的拼写。

默认跳过标题。表格单元格、列表项（含嵌套列表）、引用块和多行折行段落均跳过。YAML / TOML frontmatter、围栏和缩进代码块、行内代码、链接及图片内容保持原样。含 `$`、`<`、反斜杠或竖线而可能混有数学公式、HTML、转义或表格语法的段落也会整段跳过。首部疑似 frontmatter 且没有闭合时，扫描会跳过整份文件。

正文中的 `打开node.js文档并用github发布` 会修成 `打开 node.js 文档并用 GitHub 发布`。两侧有汉字的 `github_api`、`a/b` 等名称可在外侧补空格，名称内部保持原样。版本号如 `2.0` 也能与相邻汉字分开。

路径里的括号和逗号可能属于文件名。例如 `路径参考 src/readme(第3版).md 。` 中的数字紧贴汉字也会保留。普通正文 `说明（第3版）` 则修成 `说明（第 3 版）`。独立出现的 `docs/(github)/readme.md`、`docs/a,github,doc.md`、`github.中国`、`github.рф` 和 `github::actions` 保持原有拼写。

混排名称有时无法仅靠字符判断边界。例如 `字段github_id` 可能是完整字段名，`docs/第2章/说明.md` 中的数字也是路径的一部分。遇到这类情况，程序保守跳过该段连续文字，空白或常见标点外的正文仍会检查。这种判断可能漏检，也可能把混排标识符误认成正文。需逐字保留的名称、路径请用反引号包裹。

非 ASCII 域名应与正文分隔。像 `用github.结束` 这样的连续文本仍按正文和句点处理。若路径本身含空格，或域名与中文之间没有分隔，请使用反引号。受保护的名称可能不计入 `prose_blocks`。

公式的保护取决于 Markdown 分块。单行含美元符号的段落、解析器识别出的数学块会跳过。使用扩展定界符并夹有空行时，内部文字可能被解析为独立正文。需要完整保留的源码示例可使用围栏代码块。

英文逗号或分号后紧跟另一条路径时，例如 `docs/a.md,docs/资料【第2版】.md`，两条路径都会受到保护。若文件名本身含有容易被当成说明的后缀，请用反引号包裹整个路径。

文件名后的独立说明仍会检查。例如 `docs/README.md（用github发3份）` 会修成 `docs/README.md（用 GitHub 发 3 份）`。文件名中的 `docs/资料【第2版】.md` 保持原样。TOML 多行字符串中的独立 `+++` 行不提前结束元数据。

HTML 的处理取决于 Markdown 分块。`<details>` 内由空行隔开的独立 Markdown 正文仍会检查，折叠标签本身保持原样。嵌套在 HTML 块中的 `<code>`、`<pre>` 及 HTML 注释即使跨越空行也会跳过。结束标签允许包含空白，如 `</pre >`。属性引号内的 `<pre>` 不会开启保护。

`fix` 复制原文的其余片段，保留原有行尾，包括 CRLF 和混合行尾。`diff` 输出零上下文统一差异。

## CLI

从仓库根目录运行原生 CLI。三个子命令均支持按全文件或选定行处理。

```text
moon run cmd/main -- check FILE.md [--lines SPEC | --changed-from DIFF_FILE [--require-target]] [--dict FILE] [--headings] [--require-prose] [--format text|json | --json]
moon run cmd/main -- diff FILE.md [--lines SPEC | --changed-from DIFF_FILE [--require-target]] [--dict FILE]
moon run cmd/main -- fix FILE.md NEW_FILE.md [--lines SPEC | --changed-from DIFF_FILE [--require-target]] [--dict FILE] [--require-prose]
```

| 参数 | 行为 |
| --- | --- |
| `--lines SPEC` | 选择从 1 开始的行号和闭区间，例如 `1,3-5`。最多选择 100 万个不同的行号。 |
| `--changed-from DIFF_FILE` | 从 UTF-8 统一 diff 中匹配目标文件，只选择新侧 `+` 行，包括替换后的行。全文仍参与 Markdown 解析。 |
| `--require-target` | 和 `--changed-from` 一起用，要求补丁的新侧文件头匹配目标路径，且该文件至少有一个完整 hunk。空补丁、路径不匹配或目标补丁块不完整时退出 `2`。 |
| `--require-prose` | 用于 `check` 和 `fix`。选定范围内没有可检查的正文片段时，说明原因并退出 `2`，`fix` 不创建输出文件。 |
| `--dict FILE` | UTF-8 团队术语词典，每行写一个期望拼法，例如 `OpenAI` 或 `NodeJS`。可用空行和以 `#` 开头的注释。 |
| `--headings` | 仅用于 `check`。额外报告顶层单行纯文本 ATX 标题（`#` 到 `######`）的排版问题，可与词典和行过滤一起用。 |
| `--format text\|json` | 仅用于 `check`，默认为 `text`，每个问题输出一行。输入与行过滤参数均有效时，JSON 模式输出一个报告对象。 |
| `--json` | 等同于 `--format json`。仅用于 `check`。 |

词典条目须以 ASCII 字母开头，只包含 ASCII 字母和数字。匹配时忽略英文字母大小写，团队词典对同一术语优先于内置规则。词典中大小写不同的重复条目会报错。词典可与行过滤参数一起使用，正文扫描的保护规则仍然适用。

标题改动可能改变 Markdown 锚点。`--headings` 只报告问题，供评审人员核对链接后处理。带链接、代码、强调等行内结构的标题，以及用下一行的 `===` 或 `---` 标记的 Setext 标题，继续跳过。

两种行过滤参数互斥。`--format` 和 `--json` 合计最多指定一次。`--changed-from` 应使用与 diff 新侧对应的文件内容和相对路径。可用 `git diff -U0` 生成统一 diff。默认模式下，补丁未包含目标路径，或匹配的 hunk 均有效且没有新增或修改行时，`check` 报告 0 个问题，`diff` 无输出，`fix` 原样导出。

如果 CI 明确要求检查某个改动过的文件，可添加 `--require-target`。匹配到目标文件但只删除其中的行时，仍按零条变更行处理。

使用 `--changed-from` 时，`check`、`diff` 和 `fix` 会逐行比对补丁中的新增文字与当前文件相同行号的内容。LF 和 CRLF 视为相同，空格、制表符、大小写和 BOM 都参与比较。发现不一致时，命令会指出 Git 行号，退出 `2`，不输出报告或补丁，也不创建导出文件。请根据当前文件重新生成差异后再试。

这项校验仅核对新增行。若同一行号恰好仍是相同文字，或仅上下文发生变化，就无法判断补丁是否过期。只接收补丁和路径的库函数仍只解析行号。

程序按 Git 的 LF 行号定位补丁，再换算成正文行号。若选中的 Git 行内有独立 CR，跨越多个正文行，或新增行超出文件范围，三个命令均退出 `2`，`fix` 不导出文件。此时可核对原文后用 `--lines` 指定正文行号。正文行号将 CRLF、LF 和独立 CR 各算作一次换行。

### 怎样判断实际检查了正文

如果选定范围内没有可检查的正文，默认文本模式的 `check` 会在标准错误流（stderr）输出 `Warning: No prose checked`、文件路径和跳过原因，退出码仍为 `0`。`check --json` 把原因写入 JSON，避免重复警告。默认 `fix` 仍会原样导出。

如果 CI 要求至少检查一个片段，请加 `--require-prose`。它按 `--lines` 或 `--changed-from` 筛选后的范围判断。只删行的补丁也可能没有可检查片段。可同时加 `--require-target`，以便在补丁路径没匹配时看到明确的错误。

```sh
moon run cmd/main -- check examples/pr_demo.md --changed-from examples/pr_demo.diff --require-target --require-prose
moon run cmd/main -- fix examples/pr_demo.md reviewed.md --changed-from examples/pr_demo.diff --require-target --require-prose
```

**至少一个片段不代表全文覆盖。** 例如文档包含一段合规正文和一个有拼写问题的列表项，严格检查仍会通过，导出时列表保持原样。只选择该列表项时，严格检查和严格导出都会退出 `2`。正文已合规时，严格导出会正常创建内容相同的新文件。

在 Git 仓库根目录生成和应用补丁。选择当前目录下的文件，补丁头会记录相对路径，支持中文和空格。下面用 Bash 或 Git Bash 运行，先验证再应用。

```bash
moon run cmd/main -- diff examples/spacing.md > spacing.patch
git apply --check --unidiff-zero spacing.patch
git apply --unidiff-zero spacing.patch
```

补丁按生成时的文件内容和行号应用。遇到空输出代表没有改动。当前目录外的文件或含 `..` 路径段的输入仍可预览差异，需要应用时请从仓库根目录传入规范的相对路径。

| 退出码 | 含义 |
| --- | --- |
| `0` | `check` 在检查范围内没有发现问题（默认模式允许零片段），或 `diff` / `fix` 成功。 |
| `1` | `check` 发现问题，适用于 text 和 JSON 模式。 |
| `2` | 用法错误、非法行号范围、目标文件的 hunk 损坏或截断、严格模式未匹配到完整的目标补丁块、`--require-prose` 未检查到正文、读取或写入文件失败，或 `fix` 拒绝覆盖已有路径。 |

CLI 的 JSON 报告含 `file`、`status`、`issue_count`、`issues` 和 `prose_blocks`。`prose_blocks` 是选定行内实际检查的文本片段数。片段中需要有受支持的汉字、ASCII 字母或数字，同一段落可以含多个片段。该值为 `0` 时，报告额外给出 `skipped_reason`，例如 `unclosed frontmatter`。排除受保护名称后只剩标点等无可检查字符的内容时，会报告 `no supported letters or digits outside protected names`。默认模式下，`clean` 和退出码 `0` 表示没有报告问题，请结合 `prose_blocks` 判断是否实际检查到了正文。

每条问题含 `rule`（`cjk-spacing` 或 `terminology`）、`line`、`column`、`start`、`end`、`message` 和 `replacement`。`line` 和 `column` 从 1 开始，列号按 UTF-16 单元计数。`start` 和 `end` 是原文中从 0 开始的半开区间 `[start, end)`，也按 UTF-16 单元计数。插入空格时两者相等。没有问题时，`issue_count` 为 `0`、`issues` 为 `[]`。有问题时，`status` 为 `issues`。退出码 `2` 的文本错误写入标准错误流（stderr），标准输出（stdout）为空。

## 本地复现

以下命令已在 `moon 0.1.20261218` 和 `moonc v1.0.0-rc3+59b6157b9` 下验证通过。在仓库根目录执行，第一条命令会列出本机的工具链版本。

```sh
moon version --all
moon update
moon info
moon fmt --check
moon check --deny-warn
moon build --debug --target native
moon test
```

<details>
<summary>用 Bash 或 Windows Git Bash 核对三个示例的退出码和导出结果</summary>

临时输出在 Git 忽略的 `_build/_tmp` 下。

```bash
expect_status() {
  local expected=$1 actual=0
  shift
  "$@" || actual=$?
  if [ "$actual" -ne "$expected" ]; then
    printf 'Expected exit %s, got %s\n' "$expected" "$actual" >&2
    return 1
  fi
}

cli="$PWD/_build/native/debug/build/cmd/main/main"
if [ -f "$cli.exe" ]; then cli="$cli.exe"; fi
mkdir -p _build/_tmp
tmp=$(mktemp -d "$PWD/_build/_tmp/moonprose-demo.XXXXXX")
patch_file="$PWD/examples/pr_demo.diff"

expect_status 1 "$cli" check examples/spacing.md --lines 1
expect_status 1 "$cli" check examples/terminology.md --json
expect_status 1 "$cli" check examples/pr_demo.md --changed-from "$patch_file" --format json
"$cli" diff examples/pr_demo.md --changed-from "$patch_file"

mkdir -p "$tmp/examples"
"$cli" fix examples/pr_demo.md "$tmp/examples/pr_demo.md" --changed-from "$patch_file"
(cd "$tmp" && expect_status 2 "$cli" check examples/pr_demo.md --changed-from "$patch_file" --json)
"$cli" check "$tmp/examples/pr_demo.md" --lines 14,16 --require-prose --json
expect_status 2 "$cli" fix examples/pr_demo.md "$tmp/examples/pr_demo.md" --changed-from "$patch_file"
```

PR 示例在第 14、16 行报告 10 个问题。导出后，原补丁中的新增文字与新文件不再一致，继续使用它会退出 `2`。这个示例只调整间距和大小写，行号保持不变，使用 `--lines 14,16` 复查导出文件时应得到 `clean`。

</details>

## 许可证与署名

| 项目或直接依赖 | 许可证和用途 |
| --- | --- |
| moonprose | MIT，见 [LICENSE](LICENSE)。 |
| `mizchi/markdown@0.8.4` | mizchi，MIT。解析 Markdown 和定位原文片段。[Mooncakes 发布页](https://mooncakes.io/docs/mizchi/markdown@0.8.4) |
| `moonbitlang/x@0.5.5` | MoonBit，Apache-2.0。CLI 文件读写和进程退出。[Mooncakes 发布页](https://mooncakes.io/docs/moonbitlang/x@0.5.5) |
| `moonbitlang/async@0.22.5` | MoonBit，Apache-2.0。CLI 独占创建临时文件，并以禁止覆盖的方式提交导出结果。[Mooncakes 发布页](https://mooncakes.io/docs/moonbitlang/async@0.22.5) |

## 开发与验证

| 入口 | 内容 |
| --- | --- |
| [根目录的库包](moon.pkg) | [扫描 Markdown 正文](scanner.mbt)、[检查间距](spacing.mbt)与[术语](terminology.mbt)、[生成最小修复](fixer.mbt)。测试与源码放在对应的 MoonBit 包中。 |
| [`cmd/main/`](cmd/main/) | 命令行入口、参数处理和文件导出。 |
| [`examples/`](examples/) | 间距、术语和 PR 增量评审的可运行示例。 |
| [CI 工作流](.github/workflows/ci.yml) | Linux 和 Windows 都运行格式检查、编译检查、接口核对和原生测试。Linux 还运行 CLI 端到端验收。 |
| [真实文档验证](docs/validation.md) · [性能基准](docs/benchmarks.md) | 复现 16 份中文文档的原文检查和模拟 PR，测量不同文件大小下的命令行耗时。 |

本项目为 MoonBit 十二月黑客松作品。人工设定功能边界和验收标准，AI 辅助编写代码、测试与文档。
