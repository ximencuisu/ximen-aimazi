---
name: reference_templates
description: 模板与参考库完整索引：每个 references/ 文件的用途与加载时机
type: reference
---

# 模板与参考库索引

> SKILL.md 第 1 节从这里定位资源。**本表覆盖 `references/` 下的全部文件**；
> 新增参考文件必须同时登记到这里，否则 `scripts/validate-skill.*` 的可达性检查会报错。
> 阶段路由以 SKILL.md 第 6 节为准，本表只回答"有什么、什么时候读"。

## 模板文件

| 模板文件 | 位置 | 用途 | 调用时机 |
|----------|------|------|----------|
| `STYLE-TEMPLATE.md` | `assets/` | 文风预设库（6种预设+自定义，含F对比学习） | 建立 `memory/project_style.md` 时引用 |
| `EDGE-TEMPLATE.md` | `assets/` | 擦边描写规范（5种风格+自定义） | 擦边等级非"无"时载入 |
| `CHAPTER-TEMPLATE.md` | `assets/` | 男频章节模板，含写作前参考调用清单与文风圣经检查 | 生成正文时套用 |
| `CHAPTER-TEMPLATE.female.md` | `assets/` | 女频（言情）章节模板，含女频参考调用清单与文风圣经检查 | 女频小说时使用 |
| `PROMPT-TEMPLATE.md` | `assets/` | 提示词模板（完整版+快速版） | 生成创作提示词时 |
| `LEARNINGS-TEMPLATE.md` | `assets/` | 记忆文件模板 | 初始化新 `.learnings` 文件时 |
| `OUTPUT-EXAMPLES.md` | `assets/` | 各 Phase 产物范例 | 不确定产物形态时对照 |
| `STYLE-CONTRAST-TEMPLATE.md` | `assets/` | 文风 F 对比样本模板 | 文风 F 收集样本时 |
| `workspace/` | `assets/` | 项目级工作区模板（`.learnings` / `SESSION.md` / `memory/` / `设定/` / `大纲/` / `追踪/`） | `init-novel` 初始化或 `--clean` 重置时 |

## 全流程与交互

| 文件 | 何时加载 |
|------|----------|
| `workflow-interaction.md` | 创作流程启动时；23 个决策点的模板、选项设计与衔接话术 |
| `interactive-prompts.md` | 需要具体提问措辞时；各决策点的提示词模板 |
| `artifact-protocols.md` | Phase 10/12 写入产物与记忆文件时的格式协议 |
| `prompt-guide.md` | Phase 1 灵感生成，完善用户给的一句话方向 |

## Phase 1–2：立项与世界观

| 文件 | 何时加载 |
|------|----------|
| `genre-frameworks-unified.md` | Phase 1/2 题材定位；只读目标题材小节（超大文件，按行号区间跳读） |
| `market-methodology.md` | 市场定位、卖点设计、情绪缺口分析 |
| `creative-strategy.md` | 创作策略、题材选择、开篇设计的方法论 |
| `platform-guide.md` | Phase 1/4 平台适配（起点/番茄/晋江等规则差异） |
| `faction-design.md` | Phase 2 世界观、Phase 3 角色，涉及多势力冲突时 |

## Phase 3：角色

| 文件 | 何时加载 |
|------|----------|
| `character-design.md` | Phase 3 角色塑造（超大文件，按需读小节） |
| `villain-archetypes.md` | Phase 3 反派设计，7 种反派类型 |
| `female-genre-guide.md` | 女频题材：题材框架 + 角色设计 + 开头设计 |

## Phase 4：参数、文风与题材风格

| 文件 | 何时加载 |
|------|----------|
| `style-index.md` | 题材风格总索引，先读这里再挑下面的模块 |
| `author-style-guide.md` | 用户指定作家技法参考时（最多 1 主 1 辅） |
| `style-contrast-analysis.md` | 文风 F：从原文/修改文两段样本提取规则 |
| `style-fantasy.md` | 奇幻/玄幻/仙侠；金手指设计 |
| `style-combat.md` | 玄幻/修仙/武侠/高武；打斗与智斗场景 |
| `style-romance.md` | 言情/甜宠/后宫/虐恋；爱情线设计 |
| `style-suspense.md` | 悬疑/惊悚/推理/恐怖 |
| `style-upgrade.md` | 升级流/爽文/无敌流/装逼打脸 |
| `style-reality.md` | 都市/现实/世情/新媒体/战神赘婿 |
| `style-cinematic.md` | 需要提升画面感、设计场景切换 |
| `style-niche.md` | 轻小说/沙雕/赛博朋克/盘点/模拟/直播 |
| `writing-basics.md` | 基础写作能力、白描、视角选择 |
| `writing-craft.md` | 文笔质量、控水、环境交互 |

## Phase 6–7：大纲与细纲规划

| 文件 | 何时加载 |
|------|----------|
| `outline-structure.md` | Phase 6 大纲结构方法论（超大文件，按需读小节） |
| `outline-eight-lines.md` | Phase 6 八线管理 |
| `outline-conflict-design.md` | Phase 6 矛盾与爽点设计 |
| `plot-structures.md` | Phase 6，10 种经典爽文情节结构 |
| `advanced-plot-techniques.md` | Phase 6/7/8 高级技法；只按本书结构读相关小节 |
| `long-form-sustainability.md` | Phase 6，200+ 章节奏管理与世界观扩展 |
| `emotional-arc-design.md` | Phase 6/8 情感弧线设计 |
| `reversal-toolkit.md` | Phase 6/8 反转设计 |
| `chapter-outline.md` | Phase 7/8 细纲分批、迭代返修、人工介入与逻辑审核 |
| `timeline-and-naming.md` | Phase 7/8 时间线与命名规范；卷末检查点 |
| `narrative-units.md` | Phase 7/8 按需；戏剧单元与情绪模块的提炼层级 |

## Phase 8/10：钩子、开篇与场景

| 文件 | 何时加载 |
|------|----------|
| `hook-opening.md` | Phase 6/8/10 章首钩子、开篇切入点与定调 |
| `hook-ending.md` | Phase 6/8/10 章尾钩子、悬念编排与期待管理（超大文件，按需读小节） |
| `opening-design.md` | Phase 10 首章必遵；开局三大基点与题材开头数据库 |
| `dialogue-mastery.md` | Phase 10 对话场景；潜台词、议程、人物语言差异化 |
| `pacing-guide.md` | Phase 6/8/10 爽点密度、情绪曲线与时间节奏 |

## Phase 9/11：审核

| 文件 | 何时加载 |
|------|----------|
| `quality-checklist.md` | Phase 9/11 逻辑与一致性审核清单 |
| `advanced-audit.md` | Phase 11/12 深度审稿：长线结构、角色弧线、伏笔债务、商业风险 |

## Phase 12：润色、评分与去 AI 味

| 文件 | 何时加载 |
|------|----------|
| `quality-check.md` | Phase 11/12 评分：题材 profile 权重、等级门槛、改进触发条件 |
| `anti-ai-overview.md` | 去 AI 味总入口：三层路由、四种操作、校准三原则、免检清单 |
| `anti-ai-architecture.md` | 第 1 层叙事架构，Phase 6/7/8 与续写 CP1 |
| `anti-ai-discourse.md` | 第 2 层话语流，Phase 8/10 |
| `anti-ai-writing.md` | 第 3 层表面文字，Phase 10/12；禁语表与三遍法 |
| `anti-ai-rubric.md` | 六组诊断量表，一次一组，每条必须引原文 |
| `anti-ai-model-fingerprints.md` | 已知起草模型时的额外校正 |
| `anti-ai-detection.md` | 兼容入口，旧引用重定向到 `anti-ai-overview.md` |
| `banned-words.md` | 兼容入口，完整禁语表在 `anti-ai-writing.md` 附录 B |

## 续写（Continuation_Mode）

| 文件 | 何时加载 |
|------|----------|
| `continuation-overview.md` | 续写入口：CP1–CP3 准备阶段规范 |
| `continuation-engine.md` | 反向解析、卡点诊断与续写方案 |
| `continuation-interaction.md` | 续写决策点交互模板 |
| `style-fingerprint-guide.md` | 风格指纹比对与漂移控制，Phase 11/12 |

## 改稿与增强模式

| 文件 | 何时加载 |
|------|----------|
| `editorial-pipeline.md` | 用户要求"编辑部流水线""像工作室一样推进"时 |
| `downstream-sync-checklist.md` | 改稿五步法 Step 4：7 类下游文件同步规则 |
| `verification-checklist.md` | 改稿五步法 Step 5：终审验证 10 项标准 |

---

