<p align="center">
  <a href="native/Resources/AppIcon.png"><img src="docs/AppIcon-256.png" width="96" height="96" alt="REA Markdown 青蓝折带 R 图标"></a>
</p>

<h1 align="center">REA Markdown</h1>

<p align="center">为 macOS 设计的 Markdown 编辑器，支持即时排版与源码编辑</p>

<p align="center">
  <a href="https://github.com/TheShyWR/REA-Typora-Project/releases/latest"><strong>下载 macOS 版</strong></a> ·
  <a href="CHANGELOG.md">更新日志</a> ·
  <a href="docs/ROADMAP.md">开发计划</a> ·
  <a href="https://github.com/TheShyWR/REA-Typora-Project/issues">反馈问题</a>
</p>

打开本地 `.md` 文件，边写边看排版。需要调整 Markdown 标记时，按 <kbd>⌘</kbd> + <kbd>/</kbd> 切换到源码。打开整个文件夹，还可以在侧栏浏览文档、跨文件搜索和替换。

## 下载安装

当前提供 **Apple Silicon（arm64）** 安装包，构建目标为 **macOS 13 或更高版本**。Intel Mac 尚未验证。

1. 从 [GitHub Releases](https://github.com/TheShyWR/REA-Typora-Project/releases/latest) 下载以 `macos-arm64.zip` 结尾的安装包。各版本的 SHA-256 校验值见[版本索引](docs/VERSIONS.md)。
2. 解压后，将 `REA Markdown.app` 拖入“应用程序”文件夹。运行应用无需安装 Node.js。

> 安装包采用本机临时签名（ad hoc），尚无 Developer ID 签名和 Apple 公证。首次打开时，macOS 可能会拦截。

## 写作与导出

- **长文写作**　用大纲跳转到标题，另起一段输入 `[TOC]` 生成目录。专注模式突出当前段落，打字机模式让光标保持在编辑区中部。
- **技术文档**　编辑表格、代码块、脚注和 YAML 元数据，在正文中预览 LaTeX 公式和 Mermaid 图表。查看[扩展语法支持范围](docs/EXTENSIONS.md)。
- **图片与附件**　粘贴或拖入本地图片，按相对路径引用。移动文档时可一并复制符合条件的图片。0.48 候选版还可从“文件操作 → 管理本地附件…”预览共享引用、移动或改名、重新关联丢失的附件。查看[文件操作与限制](docs/FILE_OPERATIONS.md)。
- **导出与打印**　可直接导出 HTML、PDF 和 PNG，或使用系统打印。如需导入其他格式，或导出为 Word、ODT、RTF 和 EPUB，请另装 Pandoc。

### 为什么有些文件会以源码模式打开？

排版转换有时会改变原文的标记或换行。遇到这种情况，REA Markdown 会启用“源码保护”，你仍可编辑和保存源码。若未修改内容，保存时会保留原始字节，包括 UTF-8 BOM 和换行符。

如果其他应用改动了同一文件，编辑器会提示冲突。通过“文件 → 文档历史…”可以查看已保存的版本。异常退出后，重新打开文档时可以恢复可用的本地草稿。

## 从源码构建

需要 macOS、Xcode 或包含 macOS SDK 的命令行工具，以及 Node.js 22.12 或更高版本。

```sh
git clone https://github.com/TheShyWR/REA-Typora-Project.git
cd REA-Typora-Project
npm ci
npm start
```

`npm start` 会构建并打开应用。也可以单独执行以下命令。

- `npm run build:mac` 生成 `release/REA Markdown.app`。
- `npm run package:mac` 生成 ZIP 和 SHA-256 校验文件。

## 参与开发

[原生应用](native/) 使用 Swift、AppKit 和 WKWebView，[编辑器](src/) 基于 Milkdown 和 ProseMirror，前端由 Vite 构建。开始修改前可查阅[项目约定](AGENTS.md)和[验证说明](docs/VALIDATION.md)。回归测试目前保存在仓库外，暂未提供 `npm test`。

遇到问题时，欢迎在 [Issues](https://github.com/TheShyWR/REA-Typora-Project/issues) 中附上应用版本、macOS 版本、复现步骤和去除隐私信息的最小 Markdown 示例。

## 许可与来源

REA Markdown 独立开发，编辑体验参考 Typora。项目与 Typora 官方无关联，不包含其专有代码或授权系统。

项目自有代码和文档采用 [MIT 许可证](LICENSE)。第三方依赖及其许可见[第三方声明](THIRD_PARTY_NOTICES.md)。
