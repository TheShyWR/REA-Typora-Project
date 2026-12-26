# 版本、源码与下载

以本机 macOS Typora 1.9.4 / 7260 为功能基准。最新正式版本为 0.47.0，采用 REA Markdown 青蓝折带 R 图标。下表链接对应 GitHub Release；每个安装包均有同名 SHA-256 校验文件。

**0.48.0（50）本地候选版**　[PR #3](https://github.com/TheShyWR/REA-Typora-Project/pull/3) 首轮修订，待第二轮独立审计，未发布。产品提交 `dc03383`，Apple Silicon 包 `REA-Markdown-0.48.0-macos-arm64.zip` 共 5,173,054 字节，SHA-256 为 `e6b34160b462f87815c9a71a111135f09f0fee5b4533dea88f07137e6153a9bc`。本机临时签名，未公证。留存于[验收目录](VALIDATION.md)的 audit-1/。

同名的审计前包（产品提交 `6eb26b7`）保留在版本验收目录根部 `0.48.0-validation/`，共 5,155,894 字节，SHA-256 为 `9f0961584bcbe81c15913a1758bc4d0627c2d5d17830321579a639ecfd283067`。旧首包另存于 candidate-1/。下表仅列正式发布。

0.5.0、0.11.0、0.13.0、0.14.0 沿用此前已发布的原始附件。补发的历史安装包在原始已验收包上替换图标与对应资源说明并重新 ad-hoc 签名，保留应用版本和功能。已核对原包校验值、重新解压与签名、其余资源及去签名后的可执行文件字节。公开包的新旧哈希列于下表。

| 版本 | 开发内容 | 源码依据 | 安装包与校验 |
|---|---|---|---|
| 0.1.0 | 本机可运行原型 | 功能合并于 0.5.0 工程快照 | 未找到可独立核实的原始安装包 |
| 0.2.0 | 文档可靠性 | 功能合并于 0.5.0 工程快照 | 未找到可独立核实的原始安装包 |
| 0.3.0 | 原版编辑行为对照 | 功能合并于 0.5.0 工程快照 | 未找到可独立核实的原始安装包 |
| 0.4.0 | 本地图片和附件 | 功能合并于 0.5.0 工程快照 | 未找到可独立核实的原始安装包 |
| 0.5.0 | 图片剪贴板与发布整理 | 既有发布标签 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.5.0/REA-Markdown-0.5.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.5.0/REA-Markdown-0.5.0-macos-arm64.zip.sha256) |
| 0.6.0 | 目录树与当前文档定位 | 原始功能合并于 0.8.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.6.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.6.0-macos-arm64.zip.sha256) |
| 0.7.0 | 当前文档搜索与替换 | 原始功能合并于 0.8.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.7.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.7.0-macos-arm64.zip.sha256) |
| 0.8.0 | 文件监听与当前文件重命名 | 已有版本提交，补发标签含本次换标 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.8.0/REA-Markdown-0.8.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.8.0/REA-Markdown-0.8.0-macos-arm64.zip.sha256) |
| 0.9.0 | 工作空间跨文件搜索 | 原始功能合并于 0.11.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.9.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.9.0-macos-arm64.zip.sha256) |
| 0.10.0 | 写作设置与排版打字机 | 原始功能合并于 0.11.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.10.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.10.0-macos-arm64.zip.sha256) |
| 0.11.0 | 跨目录另存为的相对图片复制 | 既有发布标签 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.11.0/REA-Markdown-0.11.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.11.0/REA-Markdown-0.11.0-macos-arm64.zip.sha256) |
| 0.12.0 | YAML Front Matter 文本编辑 | 原始功能合并于 0.13.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.12.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.12.0-macos-arm64.zip.sha256) |
| 0.13.0 | 工作空间新建文档与文件夹 | 既有发布标签 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.13.0/REA-Markdown-0.13.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.13.0/REA-Markdown-0.13.0-macos-arm64.zip.sha256) |
| 0.14.0 | 最近打开的文档 | 既有发布标签 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.14.0/REA-Markdown-0.14.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.14.0/REA-Markdown-0.14.0-macos-arm64.zip.sha256) |
| 0.15.0 | 当前文档全词查找与替换 | 原始功能合并于 0.23.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.15.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.15.0-macos-arm64.zip.sha256) |
| 0.16.0 | 分页 PDF 与系统打印 | 原始功能合并于 0.23.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.16.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.16.0-macos-arm64.zip.sha256) |
| 0.17.0 | 长表格打印与 PDF 分页 | 原始功能合并于 0.23.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.17.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.17.0-macos-arm64.zip.sha256) |
| 0.18.0 | 文档大纲定位 | 原始功能合并于 0.23.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.18.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.18.0-macos-arm64.zip.sha256) |
| 0.19.0 | 源码打字机模式 | 原始功能合并于 0.23.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.19.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.19.0-macos-arm64.zip.sha256) |
| 0.20.0 | 跳转到源码行 | 原始功能合并于 0.23.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.20.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.20.0-macos-arm64.zip.sha256) |
| 0.21.0 | 工作空间恢复与关闭 | 原始功能合并于 0.23.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.21.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.21.0-macos-arm64.zip.sha256) |
| 0.22.0 | 目录展开状态恢复 | 原始功能合并于 0.23.0；仅归档独立构建 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.22.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/archive-historical-builds-20261129/REA-Markdown-0.22.0-macos-arm64.zip.sha256) |
| 0.23.0 | 上次文档恢复 | 已有版本提交，补发标签含本次换标 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.23.0/REA-Markdown-0.23.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.23.0/REA-Markdown-0.23.0-macos-arm64.zip.sha256) |
| 0.24.0 | 核心编辑一致性批次 | 已有版本提交，补发标签含本次换标 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.24.0/REA-Markdown-0.24.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.24.0/REA-Markdown-0.24.0-macos-arm64.zip.sha256) |
| 0.25.0 | 常用扩展语法 | 已有版本提交，补发标签含本次换标 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.25.0/REA-Markdown-0.25.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.25.0/REA-Markdown-0.25.0-macos-arm64.zip.sha256) |
| 0.26.0 | 文件与附件操作 | 已有版本提交，补发标签含本次换标 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.26.0/REA-Markdown-0.26.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.26.0/REA-Markdown-0.26.0-macos-arm64.zip.sha256) |
| 0.27.0 | 主题与导出 | 留存源码快照，重建 Web 资源和原生程序核验后整理 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.27.0/REA-Markdown-0.27.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.27.0/REA-Markdown-0.27.0-macos-arm64.zip.sha256) |
| 0.27.1 | KaTeX 安全补丁 | 留存源码快照，重建 Web 资源和原生程序核验后整理 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.27.1/REA-Markdown-0.27.1-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.27.1/REA-Markdown-0.27.1-macos-arm64.zip.sha256) |
| 0.28.0 | 桌面整合 | 留存源码快照，重建 Web 资源和原生程序核验后整理 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.28.0/REA-Markdown-0.28.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.28.0/REA-Markdown-0.28.0-macos-arm64.zip.sha256) |
| 0.29.0 | 工作空间查找与替换 | 留存源码快照，重建 Web 资源和原生程序核验后整理 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.29.0/REA-Markdown-0.29.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.29.0/REA-Markdown-0.29.0-macos-arm64.zip.sha256) |
| 0.29.1 | 应用图标与 GitHub 交付 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.29.1/REA-Markdown-0.29.1-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.29.1/REA-Markdown-0.29.1-macos-arm64.zip.sha256) |
| 0.30.0 | 文档内正则查找与替换 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.30.0/REA-Markdown-0.30.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.30.0/REA-Markdown-0.30.0-macos-arm64.zip.sha256) |
| 0.31.0 | 行内语法与格式 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.31.0/REA-Markdown-0.31.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.31.0/REA-Markdown-0.31.0-macos-arm64.zip.sha256) |
| 0.32.0 | 链接与脚注 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.32.0/REA-Markdown-0.32.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.32.0/REA-Markdown-0.32.0-macos-arm64.zip.sha256) |
| 0.33.0 | 表格与代码块 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.33.0/REA-Markdown-0.33.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.33.0/REA-Markdown-0.33.0-macos-arm64.zip.sha256) |
| 0.34.0 | 批量回滚与中断恢复 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.34.0/REA-Markdown-0.34.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.34.0/REA-Markdown-0.34.0-macos-arm64.zip.sha256) |
| 0.35.0 | 移动后的引用修复 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.35.0/REA-Markdown-0.35.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.35.0/REA-Markdown-0.35.0-macos-arm64.zip.sha256) |
| 0.36.0 | 文件与保存命令 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.36.0/REA-Markdown-0.36.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.36.0/REA-Markdown-0.36.0-macos-arm64.zip.sha256) |
| 0.37.0 | 常用导入导出 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.37.0/REA-Markdown-0.37.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.37.0/REA-Markdown-0.37.0-macos-arm64.zip.sha256) |
| 0.38.0 | 编辑手感 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.38.0/REA-Markdown-0.38.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.38.0/REA-Markdown-0.38.0-macos-arm64.zip.sha256) |
| 0.39.0 | 主题与写作体验 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.39.0/REA-Markdown-0.39.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.39.0/REA-Markdown-0.39.0-macos-arm64.zip.sha256) |
| 0.40.0 | 原生标签页与会话恢复 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.40.0/REA-Markdown-0.40.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.40.0/REA-Markdown-0.40.0-macos-arm64.zip.sha256) |
| 0.41.0 | 文件导航 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.41.0/REA-Markdown-0.41.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.41.0/REA-Markdown-0.41.0-macos-arm64.zip.sha256) |
| 0.42.0 | 单文件改名与引用修复 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.42.0/REA-Markdown-0.42.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.42.0/REA-Markdown-0.42.0-macos-arm64.zip.sha256) |
| 0.43.0 | 跨文档链接、引用与脚注编辑 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.43.0/REA-Markdown-0.43.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.43.0/REA-Markdown-0.43.0-macos-arm64.zip.sha256) |
| 0.44.0 | 行内标记编辑与 Markdown 简写 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.44.0/REA-Markdown-0.44.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.44.0/REA-Markdown-0.44.0-macos-arm64.zip.sha256) |
| 0.45.0 | 复杂选区与输入 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.45.0/REA-Markdown-0.45.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.45.0/REA-Markdown-0.45.0-macos-arm64.zip.sha256) |
| 0.46.0 | 表格矩形编辑与代码围栏 | `afbd74f` | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.46.0/REA-Markdown-0.46.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.46.0/REA-Markdown-0.46.0-macos-arm64.zip.sha256) |
| 0.47.0 | 结构化文稿 | 本次审查与验收的源码 | [ZIP](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.47.0/REA-Markdown-0.47.0-macos-arm64.zip) · [SHA-256](https://github.com/TheShyWR/REA-Typora-Project/releases/download/v0.47.0/REA-Markdown-0.47.0-macos-arm64.zip.sha256) |

## 源码对应关系

0.6–0.7、0.9–0.10、0.12、0.15–0.22 的历史二进制集中在 [历史构建归档](https://github.com/TheShyWR/REA-Typora-Project/releases/tag/archive-historical-builds-20261129)。GitHub 为该归档标签显示的 source code 指向版本索引所在的工程快照，不代表其中每个子版本都有独立源码。补发标签和整理提交按实际补发日期建立。

## ZIP 校验值

| 版本 | 原验收 ZIP SHA-256 | GitHub 公开 ZIP SHA-256 |
|---|---|---|
| 0.5.0 | `5fe6489f911e8d1ca7234fa11219a456b8ccc93786c6e9997e10376548212700` | `5fe6489f911e8d1ca7234fa11219a456b8ccc93786c6e9997e10376548212700` |
| 0.6.0 | `dcb0669674f704ceb857f81c6d6d83cd92364a1f5a16c7a778bc546053d94d60` | `89f1d8d887e8aff7329dfc90791562856fcb7ce3f8b7fd4ff507c1407bab4c20` |
| 0.7.0 | `23e1f4f696837a99389259c928efcaf7e8870575b57eb0ce595e6a0f94fe2642` | `a65993a6babe0d9e57aadc358e7baacf5d89b55d188d33baecf179a29a4d79f8` |
| 0.8.0 | `f4e8f1a6570aeec561f176c14192a577688ac86c923f719f1e94e16b6ef31ae8` | `afa5a526bd927e36e3cab854ebc788e856bb0426cdde28a4145fe5ea985021a4` |
| 0.9.0 | `f19c770513415708bb1861d53771d13d04aac8bbef4356f39db36531afee7ea5` | `1889b40f738877c6ea04db42e5dd78c3d955b4e283b668c841164fa679a57ddc` |
| 0.10.0 | `9fdd76a02a1a91dd8f83d66963c014264d45074a925b6deffbcbbfca8bca03d9` | `f7492c19c23afc2b7499029ba411f1960bd3eef36ee22b229b49b5de490f9048` |
| 0.11.0 | `e691f0b8d7a2cfedccbcb6a2e8de249ba0b5a8dc49cf520bcf0f93f2c07c7381` | `e691f0b8d7a2cfedccbcb6a2e8de249ba0b5a8dc49cf520bcf0f93f2c07c7381` |
| 0.12.0 | `8478b101561207960deb1e3b12b38462ef2fc024d83ba8134be1dc3db262236f` | `fab5c9795b1fe89f25e0e63cb6cbf6c198e340a839d2890fc0bb9b1f04acf27b` |
| 0.13.0 | `3694e6191404eed7ea2d3081fa8d1d51600ac0bc76a0965f6cf3e8d1cc12d36a` | `3694e6191404eed7ea2d3081fa8d1d51600ac0bc76a0965f6cf3e8d1cc12d36a` |
| 0.14.0 | `ec6ea75bf6dba56b0044baa7d2247c60daa1dbf2dfea3e2505c4b959e2586550` | `ec6ea75bf6dba56b0044baa7d2247c60daa1dbf2dfea3e2505c4b959e2586550` |
| 0.15.0 | `da7d0b1b58ad4bf03b25274a58447bc97eee382050170103af24ddc7287cc5cf` | `4102e4e6664932887e74765c29121035092cd324930dc887c9bf0e6ff2ddc55c` |
| 0.16.0 | `9ea509f7c056520013acd4573a56f36a69abd410a53c1f140a9e3d77cb4f4a1e` | `8d4e40b510305cd78ff401135e0c82db0f9de95baf2b9f526d39775bdd9f9034` |
| 0.17.0 | `014d111eef2f6a1c2517cdafe7a6c226196176dc1041de6a24c94348ef386904` | `a125c5843f04195ceee31dd42abf3dae08bd4e28b7d9558d5c22b6a5ce225405` |
| 0.18.0 | `de38aaddb93400690bb202842cbe0991c31e074ed3103a5dff2e213e93e9ca23` | `b85c936353ce0a3d9e8229f4118c2d61ebe63649afd3c5d081460a1e55287de8` |
| 0.19.0 | `b88e6b548aa64a2dfbc509088037e67b3556dc64023f16bd42cf121c030816b0` | `cbe167315250facb7d565f14992c886cdc74b7ca405bdf0e4e85dec0fcfbcd68` |
| 0.20.0 | `e4a60d6dfcedd950adb4d14021361979d1c96f7331b914fe92d1d22e12b50f93` | `5fdcbc9f9e04c5799252ebd802ee5d8946a45d5533376ccc6e083f430cafd85f` |
| 0.21.0 | `2692de7694f998aba459663bae4c8345204fb1914936132e21126e0c48efb8e8` | `098e79740e90b05cd3f4c89fc7555762c4af1ea58793626355a70b4967f8b9bb` |
| 0.22.0 | `2d9d23d81bc1d5df7e48ef2ba24d3a4f12e465a5e5601cb594f4dcb7ed4e6b5d` | `e3aaf1a97f2e28c115226aad2c47133ba10ecde032e54b6405a68ca83a021e19` |
| 0.23.0 | `d34b96e88ffabadeace219076baa8596f879b135daf0553299b8a0f9b4acbf12` | `c42592ea30703081cea460b2787ffed9866fb5efba6d6cfa1a7cf4dcdf777580` |
| 0.24.0 | `3cf78d3e5c3bbbb94f08ecbfe6d2af8f79b20a21ea64a4b8333396dfc82656e9` | `8f07da408cf071018a7255c24ff4fd60129b08d2f6426eb994e8e867bc856f49` |
| 0.25.0 | `faf13cf70095faa450d580c4f2de13c428362a3e09a3da168043a4ccaefdf7fd` | `69ea04707427c37c0796d4f31d02e64af30d12b063b6f8d3c95973abf14ebc9d` |
| 0.26.0 | `46ea461257e6d3da94ff7ddec96d52cf2ac510e2873feae3bc651ff105bc48b2` | `dc201f15a03a2a62b1869c3e2fdae0765ee282a52d42edc8b5013c136fc54090` |
| 0.27.0 | `716224e4a81f3630f26eb03b147610588fdcc5b09eb6acbf98cd53f15b307144` | `a9f79656a8e5f18270b356ee86db525d150d05cab7e7b0b260f49a140623378d` |
| 0.27.1 | `56f2c3430c53341d25e6288dbe12efa1c2423b81e458a3795f95926473755da7` | `1fba162d214a75415fe2ec1ae7d75845deccdf3111d7640495f9b925b042c5c5` |
| 0.28.0 | `e85a70cf41f393346db3d99d0d3c1682e8b7edd5b8c5094437c20e1e68e2e425` | `73bb09024c264b24756e7ca7691fd7662982bc6b7e8b9554c547676b75c8880c` |
| 0.29.0 | `c19b01be3c0f04f5ed699173ba8971982cd7822f4ff2eeeb4c2a0f41b6d266fa` | `647399373c035d0ab52c1e319579de11bed3e365960ade281ab999ac59a98fbd` |
| 0.29.1 | 本次新版本 | `d667e8a1cf40d1ce66ffdd1ceb9c3cc0139158569cf4659480328b084bb70b4e` |
| 0.30.0 | `7ba3d4bc3b6c459b8bf6811551a3c6f728f68e6635527c280ad591f109b437e7` | `7ba3d4bc3b6c459b8bf6811551a3c6f728f68e6635527c280ad591f109b437e7` |
| 0.31.0 | `a4ff8575da6971e571bbbcc3d400853394bad4195f7f7bd8abaa3d8d569f66d6` | `a4ff8575da6971e571bbbcc3d400853394bad4195f7f7bd8abaa3d8d569f66d6` |
| 0.32.0 | `4a49fe0ff8b4ff0289ba02bc301438b450a8fb0dc15640e92f3d89118b61eece` | `4a49fe0ff8b4ff0289ba02bc301438b450a8fb0dc15640e92f3d89118b61eece` |
| 0.33.0 | `68ec73bc5a381587549271460315b0c3327f864e141cc0e8d74f2992834be9e1` | `68ec73bc5a381587549271460315b0c3327f864e141cc0e8d74f2992834be9e1` |
| 0.34.0 | `49f6b2ee2e5e17de740cfcf0e101fab695181371bbe461291a304a59d2384e79` | `49f6b2ee2e5e17de740cfcf0e101fab695181371bbe461291a304a59d2384e79` |
| 0.35.0 | `ee97dd7531860c6d9c01136efffcc81aaa7aded812e74770b9532897ae7dd46a` | `ee97dd7531860c6d9c01136efffcc81aaa7aded812e74770b9532897ae7dd46a` |
| 0.36.0 | `49339addfaf4c380dbf0dd561b94926cd4b10bb6a40b5c54b3a508bfb385ea25` | `49339addfaf4c380dbf0dd561b94926cd4b10bb6a40b5c54b3a508bfb385ea25` |
| 0.37.0 | `fc8ed3fc1422116ac59cfd75d29399a296caeb03a194113d8db904fb6e5d8de9` | `fc8ed3fc1422116ac59cfd75d29399a296caeb03a194113d8db904fb6e5d8de9` |
| 0.38.0 | `ed94ceecf0271c73a74205f58b7ff81aaee6f2d62f55472e853fac6cbb5dc154` | `ed94ceecf0271c73a74205f58b7ff81aaee6f2d62f55472e853fac6cbb5dc154` |
| 0.39.0 | `5366d04fdcd02687cf7d68632c43b9d7c23f809ca881939f4eea79694b837b32` | `5366d04fdcd02687cf7d68632c43b9d7c23f809ca881939f4eea79694b837b32` |
| 0.40.0 | `22d7a8ead4d2d9ec3f26c5b0bbf64b22d7913d7f005794a4fd5456e1c57ed03c` | `22d7a8ead4d2d9ec3f26c5b0bbf64b22d7913d7f005794a4fd5456e1c57ed03c` |
| 0.41.0 | `71ddfa4376423137e7d7981f0853ac3d81f93cb71e9802e430cfcac670c19c95` | `71ddfa4376423137e7d7981f0853ac3d81f93cb71e9802e430cfcac670c19c95` |
| 0.42.0 | `a9acdf04c7ca38c7e1a8f7f85f23575725ea298cdfc7c4636ed19c3f5d699c57` | `a9acdf04c7ca38c7e1a8f7f85f23575725ea298cdfc7c4636ed19c3f5d699c57` |
| 0.43.0 | `b39208f881f2a5cdb7f3efb2908907b73fcaea30217b06a91683792b96741f6e` | `b39208f881f2a5cdb7f3efb2908907b73fcaea30217b06a91683792b96741f6e` |
| 0.44.0 | `af08663cec79003bc573d50d40e22f24839b41b00d4cf8bd5323a73b794b369e` | `af08663cec79003bc573d50d40e22f24839b41b00d4cf8bd5323a73b794b369e` |
| 0.45.0 | `996b512583ff78e9a0c5f00eb948630de6f503de0ee619a17a7cf2aee260c9e1` | `996b512583ff78e9a0c5f00eb948630de6f503de0ee619a17a7cf2aee260c9e1` |
| 0.46.0 | `1c577e6e7249fa88d6e03919f517faaf8ca0cfec9a679438cb610045296a8dd8` | `1c577e6e7249fa88d6e03919f517faaf8ca0cfec9a679438cb610045296a8dd8` |
| 0.47.0 | `da51161df6107e7b1fce4e771d9d695e5303d6098812ff7ce66639b674e593e2` | `da51161df6107e7b1fce4e771d9d695e5303d6098812ff7ce66639b674e593e2` |
