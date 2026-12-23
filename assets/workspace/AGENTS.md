# 小说项目协作指令

每次会话开始先读取 `SESSION.md` 和 `追踪/CHAPTERS.md`。初始化的目录、空表和示例行不代表已完成。续写先核对 CP1–CP3。进度不明确时按已存在的设定、大纲、冻结清单和正文文件恢复，不重新开书。

## 单一真相源

- 流程进度：`SESSION.md`
- 章节索引：`追踪/CHAPTERS.md`
- 伏笔状态：`追踪/伏笔.md`
- 世界观事实：`.learnings/STORY_BIBLE.md`
- 角色当前状态：`.learnings/CHARACTERS.md`
- 文风：`memory/project_style.md`

`.learnings/PLOT_SUSPENSE.md` 只记录关键情节并引用伏笔 ID，不复制伏笔状态。`memory/project_status.md` 只是兼容指针。

正文只写入 `正文/`。没有已冻结细纲和人工确认时，不生成正文。

仅查进度或问题时保持只读。写章前在技能目录运行 `scripts/draft-gate-check.ps1` 或 `scripts/draft-gate-check.sh`，显式指定本书工作区和目标章号。核对实际冻结版本、硬逻辑结论和人工裁决。按实际章节索引和未完成事项更新 `SESSION.md`。
