# REA Markdown 项目规则

## 定位与技术栈
- 独立实现本机 macOS Typora 1.9.4 / 7260 的编辑体验；不复制专有源码、不绕过授权。
- Swift / AppKit / WKWebView 原生壳，Milkdown / ProseMirror 前端，Vite 构建；依赖版本以 package-lock.json 为准。

## 构建与验证
- Node >= 22.12.0；在仓库根运行 `npm run build:mac`，本地打包运行 `npm run package:mac`。
- 仓库没有 `npm test`；当前外部验证入口见 docs/VALIDATION.md。
- 测试样例、原版分析和失败证据放在仓库外 `/Users/anonymouswr/Documents/Codex/2026-10-23/bang-q-w`，按版本及时保存到持久验收目录，尤其在暂停或切换会话之前。保留独立证据，禁止提交回源码或随意删除。
- 实机使用当前已发现的 Computer Use 接口；不能因旧工具名缺失就断言不可用。核对最终 app 完整路径，区分自动化、替身测试与真实交互。

## 目录与保护边界
- `src/`：编辑与源码保护；`native/`：桥接、保存、附件和文件操作；`scripts/`：构建；`docs/`：现役说明及历史验收。
- 保留原文、BOM/换行及冲突检测；不能通过放宽保护或忽略失败换取表面支持。
- 多文件部分成功必须列明已完成路径与恢复方式，不承诺未实现的整批原子性。
- 修改限定需求范围，先说明假设和可验证标准，保留已有工作；新发现问题明确报告。

## 当前状态与下一步
- 新会话先核对当前分支、工作区改动、最新发布标签和发布回执。正常接续从 `main` 开始。历史检查点和暂停说明只用于追溯，若有独有改动先核对归属。
- 按需读取下列文档的当前汇总、下一批和验证入口，历史章节按问题回查。先补基础功能，体验优化按路线图后置。
- 当前本地版本由 package.json / native/Info.plist 确定；评分只以 docs/PROGRESS.md 的当前汇总为准。
- 下一批和开放差异只以 docs/ROADMAP.md 为准；细节见 docs/EXTENSIONS.md、docs/FILE_OPERATIONS.md。
- 按完整批次持续实施、测试、修复和本地交付，不在每个小功能后停下；沿用用户选择的模型与思考强度。
- 所有者自 2026-11-29 起持续授权：每个版本开发、审查、测试和最终包验收完成后，直接提交本版本源码与说明，执行 npm run release:github，通过 GitHub Actions 发布 ZIP 及 SHA-256，跟进至回下载字节校验成功。常规版本无需逐次询问。失败保留证据，具体流程见 docs/RELEASING.md。
- 独立验证证据与旧交付包保留；记忆、全局配置、清场和提交按当前会话授权执行。
