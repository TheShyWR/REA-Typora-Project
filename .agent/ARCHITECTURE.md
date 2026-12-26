# 模块与数据流

基于 v0.47.0 提交 `9f7e5b7`，文件附件更新至候选版 `dc03383`。下列函数名是定位入口，运行证据另查[验收记录](../docs/VALIDATION.md)。

## 应用、窗口与桥接

[构建脚本](../scripts/build-macos.sh)收集许可、运行 Vite、编译 AppKit 和 WebKit 原生壳，把生成的前端装入应用资源并临时签名。依赖以[锁文件](../package-lock.json)为准。调试源码时先辨别当前打开的包与其 Web 资源，编辑源码不会直接改变已解压的应用。

[DesktopApp](../native/DesktopApp.swift) 的 `create`、`menuAction`、`handleWindows` 协调标签、焦点和多窗操作。每个 [EditorWindow](../native/App.swift) 有独立文稿上下文。前端经 [main.js](../src/main.js) 的 `window.desktop` 请求原生操作，`userContentController` 核对主框架和消息结构，按方法分派。排查错窗时先核对命令落在哪个窗口，再查编辑选区。偏好经 [writing-settings](../src/writing-settings.js) 与 [WritingPreferences](../native/WritingPreferences.swift) 读写，文首元数据不改全局偏好。

## 打开、编辑、保存

1. [DocumentStore](../native/DocumentStore.swift) 的 `open` 保留原始 Data 基线，`decode` 去掉开头一个 UTF-8 BOM 再解码。原生 `document → opened → payload` 将正文及已保存文本交给 `load`。注意 [GAP-001](MEMORY_GAPS.md)。
2. `load` 区分原文、保存快照及排版文档，清理前一稿撤销历史。`protectionReason` 经 [markdownProtection](../src/safety.js) 检查特殊语法和解析再序列化结果。往返比较时，原文与序列化字符串各自移除至多一个末尾 LF，剩余内容须全等。正文相同时，末尾 0 个与 1 个 LF 可以相等，1 个与 2 个仍不等。此比较不裁剪保存内容。`richSource` 在文档等于原排版状态时直接返回原文。
3. `toggleSource` 与 [createSelectionMap](../src/mode-selection.js) 关联源码与 ProseMirror 位置。源码变化后重建排版文档并分隔历史。[sourceEndings](../src/source-endings.js) 单独记录被文本框归一化的行尾。组合输入和粘贴还需查 [editing-keys](../src/editing-keys.js)、[structuredPaste](../src/selection-clipboard.js) 与 [table-grid](../src/table-grid.js)。
4. **恢复草稿**　排版编辑和源码输入更新 `raw`。[refresh](../src/main.js) 用 `raw !== saved` 判断改动，仅在允许同步且未处于组合输入时上报 `dirty`。[原生窗口](../native/App.swift) 核实就绪状态和文稿上下文，未保存时调用 `checkpoint`，回到已保存内容时调用 `clearRecovery`。这条路径只维护恢复副本。
5. **保存原文件**　`saveDocument` 固定提交时的原文快照，回调后若又有编辑则重新同步。[DocumentStore.save](../native/DocumentStore.swift) 核对同文件基线，覆盖不同字节前记录历史，`saveBytes` 依基线补回 BOM 并处理 CRLF。落盘后清理草稿失败会给出警告。检查[文件监听](../native/FileWatcher.swift)不能代替保存时的复核。

## 附件、位置与批量写入

- **读取与复制**　[ImageAssets.resolve](../native/ImageAssets.swift) 校验当前文稿上下文并解析本地 URL。[imageTransferPlan](../src/image-transfer.js) 使用语法树收集图片、引用定义和规范尺寸标签。复杂 HTML 或文首配置可能阻止自动复制，见下条。[ImageTransfer.save](../native/ImageTransfer.swift) 排他创建并复验新文件与复用文件，之后保存正文。出错时只尝试移除标识和字节仍符合的本次新文件。能显示图片不能证明它允许被迁移。
- **文首配置与附件**　识别到图片来源且文首匹配 `---` 或 `+++` 标记时，复制计划报告限制。[跨目录另存](../native/App.swift) 若勾选复制本地图片，遇此问题会拒绝自动复制。移动时，[引用规划](../src/move-references.js) 提醒人工核对 YAML/TOML 路径。文首含 `typora-root-url` 且需改写相对目标时，拒绝推断路径。导出的标量白名单不会授予额外文件访问权。
- **独立附件管理**　[前端操作](../src/main.js)用 [planMoveReferences](../src/move-references.js) 的 attachment 模式识别当前稿引用。[LocalAttachment](../native/LocalAttachments.swift) 限定工作空间和文件类型，AttachmentChange 区分排他移动和重新关联。工作空间规划携带地址范围，原生复核区间外字节，记录文稿身份并通过原批次日志写入。移动预览和确认用 `checkAttachmentWindows` 读取其他窗口快照，按 imageBase 处理未首存副本。[checkAttachment](../native/WorkspaceMoveReferences.swift) 同时检查两端的间接引用。[批次日志](../native/WorkspaceBatchJournal.swift) 仅在正向写入和结束前调用 verifyForward，回滚仍独立核对文稿。见 [DEC-012 至 DEC-014](DECISIONS.md) 与[恢复说明](../docs/FILE_OPERATIONS.md)。
- **改名与移动**　[MoveReferencesBridge](../native/MoveReferencesBridge.swift) 对接 [planMoveReferences](../src/move-references.js)。先区分引用所在文档的位置变化和引用目标的位置变化，再按源码范围改写并重新解析。[WorkspaceMoveReferences](../native/WorkspaceMoveReferences.swift) 在位置提交前验证，之后应用修复。[DocumentRename.commit](../native/DocumentRename.swift) 与 `moveCurrentDocument` 各自处理失败。路径变更和正文回滚的界线见 [DEC-005](DECISIONS.md)。
- **两种搜索**　文内正则由 [Worker](../src/document-regex-worker.js) 调用 [regexMatches](../src/document-regex.js)，源码用文本框坐标，排版用 [documentRuns](../src/search.js)。主线程终止过期任务，超时为 1500 毫秒。[WorkspaceSearch](../native/WorkspaceSearch.swift) 用原生正则逐行查磁盘快照。[WorkspaceReplacement](../native/WorkspaceReplace.swift) 拒绝跳过或截断的预览，命中文件累计输入和替换输出各限 20 MiB。[WorkspaceBatchJournal](../native/WorkspaceBatchJournal.swift) 负责备份、逐项写入、逆序回滚及恢复。预检和回滚的身份条件见 [DEC-004](DECISIONS.md)。全部保存的窗口协调另走 `handleWindows`。

## 结构化内容与输出

[脚注和引用](../src/references.js)保存定义及引用关系。[扩展](../src/extensions.js)提取标题，[headingTargets](../src/document-links.js)分配片段，供目录和[导出](../src/export-document.js)使用。[isMathBlock](../src/fenced-code.js) 区分围栏代码和块公式。[预览](../src/diagram-preview.js)用 KaTeX 和 Mermaid，`waitForDiagrams` 完成后才进入 `createExport`。[exportMetadata](../src/front-matter.js) 仅读文首 YAML 的标量白名单。原生 [DocumentExport.swift](../native/DocumentExport.swift) 处理图片、转换和输出目标，Pandoc 依赖及格式范围见[文件操作说明](../docs/FILE_OPERATIONS.md)。
