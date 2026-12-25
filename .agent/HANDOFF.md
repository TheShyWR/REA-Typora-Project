# 最近交接 · 2026-12-25

**授权边界（持续有效）**　项目所有者本轮明确暂停 AGENTS.md 和发布文档的自动发布授权，直至再次明确授权。仅在 `feature/0.48-file-attachments` 开发、验证、本地打包、分阶段提交并推送此分支。完成后创建以 main 为目标的 PR 并停止，等待外部独立审计和所有者确认。禁止直接提交或推送 main、合并、创建或推送正式标签、运行 release:github 或 queue-release.py、推送 release-input、创建或发布 Release。不得把候选版记为已发布。

**现场**　已同步 main `7167c5b`，从该提交新建上述分支。正式基线仍为 [v0.47.0（49）](history/0.47.0-baseline.md)。0.48.0 文件与附件开发启动，未发布。按 [路线图](../docs/ROADMAP.md) 与 [文件操作](../docs/FILE_OPERATIONS.md) 核对差距。仓外持久证据沿用[验证入口](../docs/VALIDATION.md)下的 outputs/0.48.0-validation/。

**验收门槛**　原文字节与编码、附件安全、历史、撤销及恢复、外部修改冲突检测全部为 P0，贯穿每一阶段。保留原件、草稿及失败证据，移动与正文恢复分开核对。须用 Computer Use 对照本机 Typora 并实测最终包，执行 0.47 全套回归及 [GAP-001](MEMORY_GAPS.md) 专项，证据不足保持开放。

**进度**　附件管理见 `3426c20` 和 [DEC-012](DECISIONS.md)。0.48.0（50）已补原图片提交前复核及目标误关联防护。仓外 check-final.log 对应本地解压包，full-TCFhTevS/ 内 200 项 JS、历史浏览器和原生回归、11 组结构化检查、41 个本版原生断言通过。实机已验单 BOM 和同名拒写，见 bom-ui.txt。下一步继续 Final/ 合成工作空间的移动、取消、冲突、恢复和重开实测，再更新评分文档和创建 PR。未发布。
