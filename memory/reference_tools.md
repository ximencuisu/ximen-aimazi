---
name: reference_tools
description: 项目工具脚本和自动化脚本的位置与用途
type: reference
---

# 工具脚本索引

| 脚本 | 位置 | 用途 | 平台 |
|------|------|------|------|
| `init-novel.sh` | `scripts/` | 初始化/重置独立小说工作区（提示词、SESSION、CHAPTERS、真相档案、大纲、追踪文件） | Linux/macOS |
| `init-novel.ps1` | `scripts/` | Windows 初始化核心逻辑 | Windows PowerShell |
| `init-novel.bat` | `scripts/` | Windows 启动入口（转调 `init-novel.ps1`） | Windows |
| `draft-gate-check.sh` | `scripts/` | 正文门控核对（Phase 10 前置）：大纲 / 批次冻结 / 硬逻辑关闭 / 当前章细纲 / Frozen_Canon 五项；退出码 0 可写 / 1 有门控未通过 / 2 用法错误 | Linux/macOS |
| `draft-gate-check.ps1` | `scripts/` | 同 `draft-gate-check.sh` 的 PowerShell 实现，判定顺序与退出码一致 | Windows PowerShell |
| `word-count.sh` | `scripts/` | 统计 `正文/第*.md`，兼容旧 `output/第*.md`，并生成 `output/字数统计.md` | Linux/macOS |
| `word-count.ps1` | `scripts/` | Windows 统计核心逻辑并生成报告 | Windows PowerShell |
| `word-count.bat` | `scripts/` | Windows 启动入口（转调 `word-count.ps1`） | Windows |
| `deslop-scan.sh` | `scripts/` | 去 AI 味表面层扫描：对单章正文做客观计数，生成 `output/去AI味扫描.md`；退出码 0 无超标 / 1 有超标 / 2 用法错误 | Linux/macOS（需 perl） |
| `deslop-scan.pl` | `scripts/` | `deslop-scan.sh` 调用的扫描引擎，不单独使用 | 任意（perl） |
| `deslop-scan.ps1` | `scripts/` | 同 `deslop-scan.sh` 的 PowerShell 实现，指标与退出码一致 | Windows PowerShell |
| `deslop-lexicon.txt` | `scripts/` | 两个实现共用的词表与阈值（改这里即同时生效，不要把词表复制进脚本） | 跨平台数据文件 |
| `foreshadow-audit.sh` | `scripts/` | 扫描 `追踪/伏笔.md`（缺失时回退 `.learnings/PLOT_SUSPENSE.md`），报告超期未回收伏笔 | Linux/macOS |
| `foreshadow-audit.ps1` | `scripts/` | 同 `foreshadow-audit.sh` 的 PowerShell 实现 | Windows PowerShell |
| `pave-chain-check.sh` | `scripts/` | 检查批次细纲的铺垫链三阶完整性与跨度 | Linux/macOS |
| `pave-chain-check.ps1` | `scripts/` | 同 `pave-chain-check.sh` 的 PowerShell 实现 | Windows PowerShell |
| `validate-skill.ps1` | `scripts/` | 校验 frontmatter / 版本号 / 单入口 / agents 元数据 / Markdown 引用断链 / 跨目录一致性 | Windows PowerShell |
| `validate-skill.sh` | `scripts/` | 同 `validate-skill.ps1` 的 bash 移植版（macOS/Linux），首次运行前执行 `chmod +x` | Linux/macOS |
| `push-to-github.bat` | 根目录 | 已废弃的发布提示脚本；提交与推送请手动执行 | Windows |

---
