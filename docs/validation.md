# 中文 Markdown 文档验证

2026 年 12 月 13 日，用 0.2.1 的原生构建和 [Mooncakes 0.2.0](https://mooncakes.io/docs/Waysyou/moonprose@0.2.0) 对照同一批文档。两个版本给出的 8 条建议及位置一致。0.2.0 计入 1,703 个片段。0.2.1 排除仅有标点等没有可检查字符的片段，净减少 121 个。所有修改都只发生在临时副本中。[旧版清单](https://github.com/Waysyou/moonprose/blob/v0.2.0/scripts/samples.json) 保留了原先的计数。

## 原文里改了什么

在 6 个仓库的 16 份文档中，moonprose 检查了 1,582 个含可检查字符的正文片段。只有 2 份文档产生修改，共插入 8 个空格。其余 14 份的导出文件与输入逐字节相同。

| 来源 | 文档数 | 检查片段 | 间距建议 |
| --- | ---: | ---: | ---: |
| [Vue 中文文档](https://github.com/vuejs-translations/docs-zh-cn) | 3 | 221 | 0 |
| [React 中文文档](https://github.com/reactjs/zh-hans.react.dev) | 3 | 187 | 0 |
| [Rust 中文书](https://github.com/rust-lang-cn/book-cn) | 3 | 456 | 0 |
| [MoonBit 文档](https://github.com/moonbitlang/moonbit-docs) | 3 | 19 | 0 |
| [vue-element-admin 中文 README](https://github.com/PanJiaChen/vue-element-admin) | 1 | 20 | 0 |
| [《ECMAScript 6 入门》](https://github.com/ruanyf/es6tutorial) | 3 | 679 | 8 |

逐条核对后，8 个插入位置都符合本工具的间距规则。[intro.md 第 230 行](https://github.com/ruanyf/es6tutorial/blob/d27a751258f25cb4d27de70161d3bcd7fe19251e/docs/intro.md#L230) 的两处在 `generator` 两侧。[array.md 第 670、684 行](https://github.com/ruanyf/es6tutorial/blob/d27a751258f25cb4d27de70161d3bcd7fe19251e/docs/array.md#L670-L684) 的四处在数字两侧，[第 823、833 行](https://github.com/ruanyf/es6tutorial/blob/d27a751258f25cb4d27de70161d3bcd7fe19251e/docs/array.md#L823-L833) 的两处在数字前。是否采纳由各项目的排版约定决定。

脚本按 UTF-16 偏移独立重建每份导出文本，核对原件、行尾、重复修复和重新检查的结果。非空补丁经 `git apply --unidiff-zero` 应用后，文件与 `fix` 导出逐字节一致。另用 markdown-it-py 的 CommonMark 模式启用表格，比较标记结构、代码、链接文字与属性等。该比较没有运行各站点的 Vue 或 MDX 渲染器。

## 只改 PR 新增的正文

每次把一份原文加入临时 Git 仓库的暂存区，在末尾追加同一句正文，并在列表、引用、围栏代码、行内代码、链接和表格中放入类似文字。脚本用 `git diff -U0` 生成变更，再用 `--changed-from` 和 `--require-target` 限定范围。

```diff
-本次用github发布3份文档。
+本次用 GitHub 发布 3 份文档。
```

16 次都只在新增正文上报告 4 处间距和 1 处术语问题，共 80 条预设诊断。原文历史内容和六类受保护内容均保持原样，包括原文中已有的间距问题。

样本按用途选取，未逐句标注原文漏报。片段数不能换算成全文覆盖率。模拟实验重复使用同一句话，结果仅验证上述情境，不能据此推算实际准确率。

## 复现

从仓库根目录运行。需要 Git、MoonBit、Python 3.10 或以上。建议在虚拟环境中安装仅供结构比对的 Python 依赖。脚本默认使用本地原生 release 构建，可在脚本名后传入其他可执行文件的路径。

```sh
moon update
moon build --release --target native
python -m pip install markdown-it-py==4.0.0
python scripts/validate.py
```

[脚本](../scripts/validate.py) 按[样本清单](../scripts/samples.json)中的提交号和路径读取公开原文。直连失败时会尝试本机可用的 GitHub CLI。每份文档都验证 SHA-256，内容不符或检查失败时以非零状态退出。离线运行可追加 `--samples DIR`，目录中按清单的 `id` 存放原始字节，例如 `vue1.md`，不要转换行尾。

```text
sample lines blocks suggestions simulated_PR
...
total 6664 1582 8 80
```

最后两列分别统计原文建议和模拟变更诊断。性能数据与测量方法见[命令行性能基准](benchmarks.md)。
