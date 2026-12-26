# 技术决策与替代关系

截至 0.48.0 候选版。已确认表示能从版本差异、明确规则或验收追溯该选择。理由只写有依据的工程约束，无法证实的动机见[缺口](MEMORY_GAPS.md)。提交可用 `git show <短提交> -- <路径>` 回查。历史记录与本轮实测范围分别见[版本验收](../docs/VALIDATION.md)。

## DEC-001 · 已确认 · 原文优先

0.2 的可靠性目标收录在 `69a5b67` 的 README 和[产品变更](../CHANGELOG.md)。排版序列化可能改写未编辑内容，因此保留字节基线，不能往返时留在源码模式。扩展白名单须保持此条件。见 [markdownProtection](../src/safety.js)、[DocumentStore.save](../native/DocumentStore.swift) 和[验收](../docs/VALIDATION.md)中 0.30 外部改写案例。

## DEC-002 · 已确认 · 依语法树区分图片与普通地址

0.11 的 `9eb1cd5` 引入[图片迁移计划](../src/image-transfer.js)，0.26 的 `ee954f1` 扩展尺寸图片。代码例子和普通链接可能包含相同字面地址，复制前须识别节点及引用定义。[附件提交](../native/ImageTransfer.swift)复查复用和新建目标。见 0.11、0.26 的碰撞及回滚验收。

## DEC-003 · 已替代 · 跨文件替换中断后保留先前写入

0.26 起预检并逐文件保存历史，失败报告已写路径，依靠历史手动恢复。见 `git show 02cab5c^:native/WorkspaceReplace.swift` 的 `apply` 和 0.26 [变更](../CHANGELOG.md)。中断后未自动复原的限制由 DEC-004 处理。这个替代关系只适用于工作空间批次。

## DEC-004 · 已确认 · 工作空间用持久日志恢复

0.34 的 `02cab5c` 替代 DEC-003。为使进程退出后仍能区分本批写入与外部改写，[批次日志](../native/WorkspaceBatchJournal.swift)保存原字节、写入意图与文件身份。失败或重启时逆序恢复，无法安全判定就保留现场。[0.34 验收](../docs/VALIDATION.md)记录了旧夹具副本的预期变更、进程终止及同内容换文件案例。断电与网络卷仍未覆盖。

- **预检**　[普通替换条目](../native/WorkspaceReplace.swift) 的 `identity` 默认为空。写入前核对目标路径及原字节，`verify` 只在条目提供预期身份时才比较身份。同目录改名的引用修复条目会携带预览身份。普通替换预检不能据此保证检出同字节换文件。
- **恢复**　写入前将待发布文件身份记入日志。对已进入 `.armed` 的条目逆序处理，磁盘摘要已等于原文时跳过回写。否则必须同时匹配本批输出摘要和身份（设备、inode、创建时间），再核占用、备份和回写前状态。无法确认时保留当前文件并报告。

## DEC-005 · 已确认 · 路径提交和正文修复分步

0.35 的 `0bf8c32` 及 0.42 的 `ff72115` 分步提交位置和引用修复。先验证引用计划，位置变更后按实际路径复核。失败保留实际位置并报告。见 [DocumentRename.commit](../native/DocumentRename.swift)、[工作空间引用](../native/WorkspaceMoveReferences.swift)、[0.35 只读目录验收](../docs/VALIDATION.md)。

- **跨目录移动单篇文稿**　[DocumentStore.move](../native/DocumentStore.swift) 排他保存目标时已写入本稿的出站引用改写。本稿从入站修复批次排除。[moveCurrentDocument](../native/App.swift) 仅在确认旧源已移除后才应用其他文稿的入站修复，否则保留其原引用。
- **同目录改名**　自链接可纳入修复批次。DEC-004 仅恢复入日志的改写，不能借此撤销移动或重置已单独保存的目标正文。中断后先查待恢复批次，再分别核对新旧位置、目标正文、其他文稿、附件和历史。

## DEC-006 · 已确认 · 源码撤销独立追踪行尾

0.45 的 `28de209` 在 [sourceEndings](../src/source-endings.js) 说明文本框统一为 LF，原生撤销还会合并多次操作。因此按行数变化保存分隔符历史，避开组合输入预编辑。见[重复行与混合换行验收](../docs/VALIDATION.md)及[支持边界](../docs/EXTENSIONS.md)。

## DEC-007 · 已替代 · 导出等待模块内全部图表任务

`git show afbd74f:src/diagram-preview.js` 可见共享任务集合和页面级错误检查。它没有校验等待前后文稿是否相同。0.47 由 DEC-008 替代。旧实现不能证明最初选用集合的动机。

## DEC-008 · 已确认 · 导出绑定当前文稿

0.47 的 `9f7e5b7` 替代 DEC-007。[waitForDiagrams](../src/diagram-preview.js) 按预览节点找任务，在等待后拒绝已换稿或失败的预览，防止输出与当前内容不符。[导出](../src/export-document.js)遇公式解析错误也中止，留给用户修正。见 [0.47 多图切换和错误恢复验收](../docs/VALIDATION.md)。

## DEC-009 · 已确认 · 区分公式与 LaTeX 围栏

`afbd74f` 中序列化检查语言和 `meta`，[预览](../src/diagram-preview.js)与[导出](../src/export-document.js)的旧实现只看语言，可能把显式围栏当公式。Crepe 将双美元块表示为没有围栏的 LaTeX 代码。0.47 的 `9f7e5b7` 使预览、序列化和导出共用 [isMathBlock](../src/fenced-code.js)。须同时满足 `language.toLowerCase() === 'latex' && !fenced && !meta`。以布尔标志 `fenced` 区分显式围栏，`fence` 字符串有默认值，不能用其存在与否判断。见 [0.47 问题复现与回归](../docs/VALIDATION.md)。

## DEC-010 · 已确认 · 发布校验改按发布及附件 ID

`v0.29.1` 的校验按标签下载。后续提交 `db3e7e0` 改用发布 ID 枚举并按附件 ID 下载，以核实草稿和公开制品，名称集合或字节摘要不符就停止。见 [verify](../scripts/publish-release.py)、[发布中断后续做](../docs/RELEASING.md)和[已发布快照](history/0.47.0-baseline.md)。此修订晚于 0.29.1 标签。

## DEC-011 · 已确认 · 导出只读文稿级标量

0.47 的 `9f7e5b7` 在 [exportMetadata](../src/front-matter.js) 中明确不展开别名或反写 YAML。仅取标题、作者、描述和语言，避免文稿配置改变偏好与文件访问范围。超限或解析异常时跳过。见[结构化文稿边界](../docs/EXTENSIONS.md)和 0.47 [输出验收](../docs/VALIDATION.md)。

## DEC-012 · 已确认 · 附件移动与重新关联分开预览

0.48 候选版。本机 Typora 1.9.4 的图片移动提示原路径失效，见仓外 typora.txt。为保留共享附件及显式处理丢失文件，[本地附件](../native/LocalAttachments.swift)要求先选择工作空间，区分排他移动和指向已有目标的重新关联，不按文件名猜测、不删除旧附件。按 DEC-002 使用解析位置，普通下载链接也可显式选为附件。沿用 DEC-004、DEC-005，引用批次只恢复正文。原生检查和解压包实测已覆盖移动后写入中断、回滚与重新关联，完整验收见[验证入口](../docs/VALIDATION.md)。

## DEC-013 · 已确认 · 附件移动查实时依赖，正向校验与恢复分离

首轮独立审计后，在 `8489f88` 复现后台标签和副本的引用未进入磁盘规划，以及两种操作在目标变化后仍报成功。沿用 DEC-012。移动预览和确认均核查其他窗口的实时引用及其图片基准，最终核查暂时禁止输入，结束释放，不自动保存。只改正文的重新关联保留原件，仍按受影响文稿检查占用。每稿发布前核对目标身份与状态，日志结束前再验摘要。回滚只受文稿占用、身份与字节条件约束，避免附件变化使恢复失效。专项及实机范围见[验收记录](../docs/VALIDATION.md)。
