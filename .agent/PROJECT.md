<!-- project-memory-schema: 1 -->
# REA Markdown 项目入口

独立实现 macOS 本地 Markdown 编辑器。用户可在即时排版与源码间切换，保留原文、附件和恢复能力。体验基准、构建和操作授权见[项目规则](../AGENTS.md)。

当前正式基线为 [v0.47.0（49）](history/0.47.0-baseline.md)。[本地版本](../package.json)为 0.48.0（[构建 50](../native/Info.plist)），已完成首轮审计修订和本地复验，待第二轮独立审计，未发布。自动发布授权暂停至所有者重新明确授权。新会话先读[长期约束](CONSTRAINTS.md)与[最近交接](HANDOFF.md)，对照 Git 和发布回执后按任务选读。

| 要回答的问题 | 查阅位置 |
|---|---|
| 做到哪一步，接下来做什么 | [当前评分汇总](../docs/PROGRESS.md)和[开放差异及后续批次](../docs/ROADMAP.md)分别维护。历史分数仅用于回看 |
| 用户可用哪些功能，如何验收 | [使用入口](../README.md) · [需求与验收索引](REQUIREMENTS.md) · [验证入口与按版结果](../docs/VALIDATION.md) |
| 改动牵涉哪些模块，哪些边界容易误读 | [架构与数据流](ARCHITECTURE.md) · [技术决策](DECISIONS.md) · [问题定位](KNOWN_ISSUES.md) · [证据缺口](MEMORY_GAPS.md) |
| 哪一版改变了什么，如何确认发布 | [产品变更](../CHANGELOG.md) · [版本和制品](../docs/VERSIONS.md) · [发布与重试](../docs/RELEASING.md) |
| 何时变更了记忆 | [记忆沿革](history/CHANGES.md) |

评分、计划、验收和产品变更各由上表所列原文维护。交接只保存当前差异，快照冻结当版事实。评估目录不参与日常加载。
