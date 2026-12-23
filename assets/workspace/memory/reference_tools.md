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
| `draft-gate-check.sh` / `.ps1` | `scripts/` | 正文门控核对（Phase 10 前置）：大纲 / 唯一冻结批次与许可 / 硬逻辑与人工介入 / 匹配版本的本章条目 / Frozen_Canon 五项；退出码 0 文件检查通过 / 1 未通过 / 2 用法错误 | Linux/macOS + Windows |
| `word-count.sh` | `scripts/` | 统计 `正文/第*.md`，兼容旧 `output/第*.md`，并生成 `output/字数统计.md` | Linux/macOS |
| `word-count.ps1` | `scripts/` | Windows 统计核心逻辑并生成报告 | Windows PowerShell |
| `word-count.bat` | `scripts/` | Windows 启动入口（转调 `word-count.ps1`） | Windows |
| `foreshadow-audit.sh` / `.ps1` | `scripts/` | 扫描 `追踪/伏笔.md`，报告超期未回收伏笔 | Linux/macOS + Windows |
| `pave-chain-check.sh` / `.ps1` | `scripts/` | 检查批次细纲的铺垫链三阶完整性与跨度 | Linux/macOS + Windows |

---
