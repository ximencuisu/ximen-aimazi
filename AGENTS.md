# 西门爱码子 — 项目指令

## 项目概述

这是 **ximen-aimazi** 小说创作助手项目（v2.9.0），一个 Agent Skills 兼容的中文网络小说生成工具。
核心价值：从灵感到成稿的结构化创作流程，内置质量评分、作家技法参考、续写救援和编辑部式审稿。

## 会话恢复

**每次会话开始第一件事**：读取 `SESSION.md` 和 `追踪/CHAPTERS.md`，了解当前进度。
如果 `SESSION.md` 显示已有项目在进行中，从记录的"当前步骤"继续。

### 进度检测（续写场景）

如果 `SESSION.md` 为空或无法判断进度，按 `SKILL.md` 第 5 节“进度检测与前置门控”核对项目文件的实际内容，确定恢复位置。

### 前置依赖检查

从任意步骤恢复时，按 `SKILL.md` 第 5、6 节检查前置条件。缺失则提示补完，满足则继续。

## 关键工作流

1. **灵感** → 用户一句话方向，生成3套创意方案
2. **世界观** → 力量体系、社会结构、核心规则
3. **角色** → 主角+配角设定
4. **参数** → 交互式确认：平台/受众/篇幅/视角/角色结构/文风（A-F）；擦边默认关闭，用户主动要求时才询问
5. **同人资料** → 如为同人，先整理原著约束与专有名词
6. **大纲** → 三幕式结构 + 输出读取确认块（硬门控，DP6-0）
7. **细纲规划** → 先决定卷结构、批次划分、冻结规则和人工介入点 + 输出读取确认块（硬门控，DP7-0）
8. **生成细纲** → 按批次生成当前 3-8 章的详细规划 + 输出读取确认块（硬门控，DP8-0）
9. **逻辑审核与人工介入** → 审核当前批次，给出 2-4 个方案 + 自定义选项，等用户拍板后再冻结 / 返修 / 上游回改
10. **正文** → 读取 `memory/project_style.md`（新书/换卷时才调整） + 只对已冻结且已人工确认的细纲写正文 + 用户已主动启用时才载入擦边规范 + 输出读取确认块（硬门控，DP10-1）；写前用 `scripts/draft-gate-check.sh|.ps1` 机械核对 5 项前置
11. **一致性审核** → 对照 .learnings/ 真相档案；伏笔用 `scripts/foreshadow-audit.sh|.ps1` 先出未回收清单
12. **润色与评分** → 对照文风圣经做语言润色，再做7维度质量评分

**循环**：Phase 10-12 按章循环；本批写完回 Phase 8 出下一批，卷终章写完先做卷末检查（文风复盘 / 档案分层 / 卷摘要 / 伏笔盘点 / 节奏复盘），再回 Phase 7 规划下一卷。详见 SKILL.md 第 4 节「循环与卷末」。

## 可选增强模式

1. **作家技法参考** → 用户指定作者风格时，读取 `references/author-style-guide.md`
2. **半部小说续写** → 用户卡文或已有半部稿时，读取 `references/continuation-engine.md`
3. **编辑部流水线** → 用户想像工作室一样推进时，读取 `references/editorial-pipeline.md`
4. **深度审稿** → 关键章节或精修场景，读取 `references/advanced-audit.md`
5. **正文改稿（章节改进流水线）** → 对已写正文做系统性改进（插入场景/修复矛盾/补铺垫/拆分合并）时，五步流水线：审核定位→设计方案→重写正文→同步7类下游文件→独立终审验证。支持子代理时使用隔离 reviewer；不支持时按同一清单执行 solo 复验。读取 `references/downstream-sync-checklist.md` + `references/verification-checklist.md`

## 记忆文件（真相档案）

每次生成章节前后必须读写 `.learnings/` 目录：

| 文件 | 用途 | 写入时机 |
|------|------|----------|
| `STORY_BIBLE.md` | 世界观核心设定 | 新设定时 / 大纲修改后同步 |
| `CHARACTERS.md` | 角色档案+状态（活跃/休眠/归档分层） | 新角色出场或已有角色状态变化时 / 大纲修改后同步 |
| `LOCATIONS.md` | 地点档案（当前/历史分层） | 新地点出现时 |
| `PLOT_SUSPENSE.md` | 关键情节档案；只引用伏笔 ID，不维护伏笔状态 | 正文生成后必写 / 大纲/细纲修改后同步 |
| `RESOURCES.md` | 资源账本（持有/已消耗分层） | 物品/金钱变化时 |
| `SUBPLOTS.md` | 子剧情板（活跃/休眠/归档分层） | 子剧情激活/休眠时 |
| `EMOTIONS.md` | 情感弧线（活跃/冷处理/已完结分层） | 角色情感发展时 |
| `ERRORS.md` | 错误日志 | 润色评分低于出稿门槛时 |
| `memory/project_style.md` | 项目级文风圣经 | 开书定调/换卷微调 |
| `追踪/CHAPTERS.md` | 章节索引 | 正文生成后必写 |
| `追踪/伏笔.md` | 伏笔状态唯一真相源 | 伏笔新增、推进、回收时必写 |

**写章节前必读**：以上所有文件的活跃部分，并读取 `追踪/伏笔.md`，确保生存/地理/伏笔/去重检查通过。
**长篇分层策略**：活跃（近10-20章）必读，休眠/归档按需查阅。

## 配置参考

- 文风预设库：`assets/STYLE-TEMPLATE.md`（6种预设+自定义，含F对比学习）
- 项目级文风圣经：`memory/project_style.md`（整本书长期有效，卷级微调）
- 擦边配置：`assets/EDGE-TEMPLATE.md`（5种风格+自定义）
- 章节模板：`assets/CHAPTER-TEMPLATE.md` + `assets/CHAPTER-TEMPLATE.female.md`
- 作家技法参考：`references/author-style-guide.md`
- 卡文救援：`references/continuation-engine.md`
- 编辑部流水线：`references/editorial-pipeline.md`
- 质量评分：`references/quality-check.md`
- 深度审稿：`references/advanced-audit.md`
- 情节结构：`references/plot-structures.md`（10种经典套路）
- 题材风格索引：`references/style-index.md`
- 女频综合指南：`references/female-genre-guide.md`（题材框架+角色设计+开头设计）
- 平台适配指南：`references/platform-guide.md`
- 写作基础技巧：`references/writing-basics.md`
- 文笔与写作工艺：`references/writing-craft.md`
- 商业网文方法论：`references/market-methodology.md`
- 创作策略与方法论：`references/creative-strategy.md`
- 节奏控制指南：`references/pacing-guide.md`（爽点密度+情绪曲线+时间节奏）
- 反派原型指南：`references/villain-archetypes.md`（7种反派类型+设计模式）
- 长篇可持续性：`references/long-form-sustainability.md`（200+章节奏管理+世界观扩展）
- 改稿下游同步：`references/downstream-sync-checklist.md`（7类文件更新规则+格式模板）
- 改稿终审验证：`references/verification-checklist.md`（10项检查标准+Grep策略）

`memory/reference_templates.md` 是参考库的完整索引（SKILL.md 第 1 节即从这里定位资源）：`references/` 下的每个文件都在那张表里按 Phase 分组登记，新增参考文件必须同时登记，否则 `scripts/validate-skill.*` 的可达性检查会报错。上面这份只是常用摘录。

脚本索引见 `memory/reference_tools.md`，含正文门控脚本 `scripts/draft-gate-check.sh` / `.ps1`。

## 输出规范

- 大纲 → `大纲/大纲.md`
- 细纲 → `大纲/细纲.md` + `大纲/细纲迭代记录.md` + `大纲/细纲干预决策.md` + `大纲/细纲冻结清单.md`
- 批次草稿 → `大纲/批次细纲/第XXX-YYY章_vN.md`
- 章节 → `正文/第XXX章_章名.md`
- 创作参数 → `设定/创作参数.md`
- 题材定位 → `设定/题材定位.md`（Phase 1 产物）
- 立项分析 → `设定/立项单.md`（可选，编辑部流水线模式）
- 续写诊断 → `设定/续写诊断.md`（可选）
- 续写方案 → `设定/续写方案.md`（可选）
- 深度审稿 → `设定/审稿报告.md`（可选）
- 返修说明 → `设定/返修记录.md`（可选）
- 章节索引 → `追踪/CHAPTERS.md`（每章生成后更新）
- 卷摘要 → `追踪/卷摘要.md`（卷末检查时写入）
- 会话状态 → `SESSION.md`（本仓库没有配置任何 hook，进度必须由本次会话在收尾时显式写回；写回前先核对 `追踪/CHAPTERS.md` 的实际章节数）
