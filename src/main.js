import { createExport, pdfPages } from './export-document.js';
import { palettes, paletteNames, paletteCSS } from './theme.js';
import { showPalettes, setupThemeEditor } from './theme-editor.js';
import { sizedImageRemark, sizedImageSpec } from './image-size.js';
import { extensionPlugin, tocTextHandler, insertExtension, documentHeadings } from './extensions.js';
import { showLinkEditor, linkAt, splitAddress, headingTargets } from './document-links.js';
import { extensionPreviews, waitForDiagrams } from './diagram-preview.js';
import { capturePosition } from './window-position.js';
import { createSelectionMap } from './mode-selection.js';
import { clippedBlocks, literalContent, plainSelection, structuredPaste } from './selection-clipboard.js';
import { currentCodeBlock, editCode, insertSizedTable, inOneTable } from './block-tools.js';
import { cellBreak, cellBreakRemark, fillCells, gridMarkdownDoc, gridText, parseGrid, pasteCellText, selectCells, startCellDrag, tableKey } from './table-grid.js';
import { formatSourceTable } from './table-source.js';
import { fenceHandler, fenceRemark, fenceSpec, indentCodeLines, sourceCode } from './fenced-code.js';
import { selectedRect } from '@milkdown/kit/prose/tables';
import { runFormatting } from './formatting.js';
import { finishInline, richKey, sourceKey } from './editing-keys.js';
import { configureEmptyTasks, emptyTasks } from './empty-tasks.js';
import { trailingConfig } from '@milkdown/kit/plugin/trailing';
import { Slice, Fragment } from '@milkdown/kit/prose/model';
import { inlineLinkSpec, inlineStyleHandlers, inlineStyleMarks, inlineStyleRemark, maskInlineStyleTags, parseInlineStyles, parseShorthands } from './inline-styles.js';
import { remarkGFMPlugin, strikethroughInputRule } from '@milkdown/kit/preset/gfm';
import { inlineMarkers, leaveInlineEdge, markerKey, showInlineField } from './inline-markers.js';
import { createWritingSettings, defaultWritingSettings } from './writing-settings.js';
import { typewriterPlugin, sourceTypewriter } from './typewriter.js';
import { codeBlockConfig } from '@milkdown/kit/component/code-block';
import { Crepe } from '@milkdown/crepe';
import { parserCtx, serializerCtx, editorViewCtx, editorViewOptionsCtx, remarkCtx, remarkStringifyOptionsCtx } from '@milkdown/kit/core';
import { sourceEndings } from './source-endings.js';
import { sourceLineRange } from './source-scroll.js';
import { sourceHeadings, revealSourceHeading } from './outline.js';
import { createFileTree } from './file-tree.js';
import { createQuickOpen } from './quick-open.js';
import { createWorkspaceSearch } from './workspace-search.js';
import { imageURL, imageMarkdown } from './images.js';
import { moveReferenceOffsets, planMoveReferences } from './move-references.js';
import { imageTransferPlan } from './image-transfer.js';
import { importImageFiles } from './image-import.js';
import { referenceDefinition, referenceImages, referenceLink } from './references.js';
import { showReferencePanel } from './reference-panel.js';
import { codeBlockSchema, imageSchema, linkSchema, remarkInlineLinkPlugin } from '@milkdown/kit/preset/commonmark';
import { focusDecorations } from './focus.js';
import { markdownProtection } from './safety.js';
import { frontMatterNode, frontMatterRemark, frontMatterGuard, validFrontMatter, frontMatterError } from './front-matter.js';
import RegexWorker from './document-regex-worker.js?worker&inline';
import { regexEdits } from './document-regex.js';
import { textMatches, documentRuns, documentMatches, replaceTextMatches, replaceDocumentMatches, searchKey, searchPlugin } from './search.js';
import { closeHistory } from '@milkdown/kit/prose/history';
import { Plugin, TextSelection } from '@milkdown/kit/prose/state';
import { uploadConfig } from '@milkdown/kit/plugin/upload';
import { $prose, $view, replaceAll } from '@milkdown/kit/utils';
import '@milkdown/crepe/theme/common/style.css';
import '@milkdown/crepe/theme/frame.css';
import './style.css';
(async () => {
const $ = id => document.getElementById(id);
const api = window.desktop;
const showQuickOpen = createQuickOpen($('quick-open'), api);
const fileTree = createFileTree($('files'), { list: path => api.listFolder(path), saveExpanded: (root, paths) => api.saveWorkspaceExpansion(root, paths), open: path => action('open', path), report: text => { $('status').textContent = text; } });
const workspaceSearch = createWorkspaceSearch({ panel: $('workspace-search'), query: $('workspace-query'), matchCase: $('workspace-case'), wholeWord: $('workspace-whole'), regex: $('workspace-regex'), replacement: $('workspace-replacement'), run: $('workspace-run'), close: $('workspace-close'), summary: $('workspace-summary'), results: $('workspace-results') }, { search: (query, matchCase, wholeWord, regex) => api.searchWorkspace(query, matchCase, wholeWord, regex), open: row => action('openSearch', row) });
const protection = document.createElement('div');
protection.id = 'protection'; protection.setAttribute('role', 'status');
protection.style.cssText = 'padding:12px 20px;background:#fff0ce;color:#654300;font-size:13px;line-height:1.6';
protection.hidden = true; $('editor').before(protection);
let originalRichState, editorRaw, imageToken, importing = false, composing = false, sourceSearchIndex = 0;
let regexResult, regexWorker, regexTimer, regexAfterReplace;
let restoreEndings = sourceEndings('');
let syntax = defaultWritingSettings, inlineDraft, mapped;
let documentRevision = 0, positionFrame = 0, outlineTimer = 0;
let currentPath, workspacePath, pendingFilesChange = false, checkingFiles = false;
let name = '未命名.md', raw = '# 开始写作\n\n让想法在这里生长。输入 **Markdown**，即时看到排版。\n\n## 一个安静的写作空间\n\n- 使用顶部按钮打开和保存文件\n- 输入 `/` 插入标题、表格或代码块\n- 在源码与排版视图之间自由切换\n\n> 好的文字，始于一个简单的念头。\n\n## 今天的计划\n\n- [ ] 记录灵感\n- [ ] 写下第一段\n- [ ] 整理成篇\n', saved = raw, sourceMode = false, loading = true, busy = false;
const crepe = new Crepe({ root: '#editor', defaultValue: raw, features: { [Crepe.Feature.Latex]: true, [Crepe.Feature.ImageBlock]: false } });
crepe.editor.config(ctx => ctx.update(remarkStringifyOptionsCtx, options => ({ ...options, bullet: '-', listItemIndent: 'one', handlers: { ...options.handlers, ...inlineStyleHandlers, code: fenceHandler, text: tocTextHandler } })));
crepe.editor.config(ctx => {
  configureEmptyTasks(ctx);
  ctx.update(codeBlockConfig.key, options => ({ ...options, renderPreview: () => null }));
  ctx.update(remarkGFMPlugin.options.key, options => ({ ...options, singleTilde: false }));
  // A terminal list already accepts a caret. An extra paragraph intercepts Command-Down.
  ctx.update(trailingConfig.key, options => ({
    ...options, shouldAppend: (last, state) => !['bullet_list','ordered_list'].includes(last?.type.name) && options.shouldAppend(last, state)
  }));
  ctx.update(editorViewOptionsCtx, options => ({
    ...options, handlePaste: handleTablePaste,
    handleDOMEvents: { ...options.handleDOMEvents, copy(view, event) {
      if (!view.state.selection.$anchorCell || !event.clipboardData || composing) return false;
      event.preventDefault();
      event.clipboardData.setData('text/plain', gridText(view.state));
      const { dom } = view.serializeForClipboard(view.state.selection.content());
      event.clipboardData.setData('text/html', dom.innerHTML);
      return true;
    } },
    handleKeyDown: (view, event) => !busy && !composing && !loading && !importing &&
      (handleTableKey(view, event) || markerKey(view, event, selectionMap, editInlineSpan) || richKey(view, event, syntax)),
    handleTextInput: (view, from, to, text) => !busy && !composing && !loading && !importing &&
      finishInline(view, from, to, text, syntax, doc => {
        const value = richSource(doc);
        return !protectionReason(value) && ctx.get(parserCtx)(value)?.eq(doc);
      })
  }));
});
crepe.editor.config(ctx => ctx.update(uploadConfig.key, options => ({ ...options, uploader: async (files, schema) => {
  if (busy || importing || composing) { $('status').textContent = '请完成当前操作后再插入图片'; return []; }
  importing = true;
  $('status').textContent = '正在保存图片附件…';
  try {
    const images = await importImageFiles(files, { api, token: imageToken, currentToken: () => imageToken });
    return images.map(image => schema.nodes.image.create(image));
  } catch (error) {
    $('status').textContent = error.message;
    return [];
  } finally { importing = false; if (pendingFilesChange) void checkFiles(); }
} })));
crepe.editor.use($prose(() => new Plugin({
  props: { decorations: state => document.body.classList.contains('focus') ? focusDecorations(state) : null },
  view: () => ({ update(view, previous) {
    if (!loading && !sourceMode && !view.state.doc.eq(previous.doc)) {
      raw = richSource(view.state.doc);
      editorRaw = raw; refresh();
    }
  } })
})));
crepe.editor.use($view(imageSchema.node, () => node => {
  const dom = document.createElement('img');
  const update = next => {
    if (next.type !== node.type) return false;
    dom.dataset.reaSrc = next.attrs.src;
    dom.alt = next.attrs.alt; dom.title = next.attrs.title;
    dom.style.width = next.attrs.width ? `${next.attrs.width}px` : '';
    dom.src = imageURL(next.attrs.src, imageToken);
    return true;
  };
  dom.onerror = () => { $('status').textContent = `图片无法显示：${dom.dataset.reaSrc}`; };
  update(node);
  return { dom, update };
}));
crepe.editor.config(ctx => ctx.update(imageSchema.key, previous => context => sizedImageSpec(previous(context))));
crepe.editor.config(ctx => ctx.update(linkSchema.key, previous => context => inlineLinkSpec(previous(context))));
crepe.editor.use(codeBlockSchema.extendSchema(previous => ctx => fenceSpec(previous(ctx))));
crepe.editor.use(fenceRemark).use(cellBreak).use(cellBreakRemark);
crepe.editor.use(frontMatterRemark).use(frontMatterNode).use(sizedImageRemark).use(inlineStyleRemark(() => syntax)).use(inlineStyleMarks).use(emptyTasks);
crepe.editor.use($prose(() => frontMatterGuard(message => { $('status').textContent = message; })));
crepe.editor.use($prose(() => searchPlugin(renderSearch)));
crepe.editor.use($prose(() => typewriterPlugin(document.querySelector('main'), () => !loading && !sourceMode && !composing && document.body.classList.contains('typewriter') && !document.body.classList.contains('exporting'))));
crepe.editor.use($prose(() => inlineMarkers((range, side, key) => {
  if (!busy && !loading && !composing && !sourceMode && !inlineDraft) return editInlineSpan(range, side, key);
  return false;
}, doc => loading ? null : selectionMap(doc))));
crepe.editor.use($prose(() => extensionPlugin(followLink))).use($prose(extensionPreviews));
await crepe.editor.remove(remarkInlineLinkPlugin);
await crepe.editor.remove(strikethroughInputRule);
crepe.editor.use(referenceDefinition).use(referenceLink).use(referenceImages);
await crepe.create();
const moveParser = crepe.editor.action(ctx => ctx.get(remarkCtx)().use(moveReferenceOffsets));
const parseMoveSource = text => moveParser.parse(text);
function attachmentInventory(text, path) {
  return planMoveReferences(text, parseMoveSource, {
    oldDocPath: path, newDocPath: path, movedFrom: path, movedTo: path, attachment: true
  });
}

// Read the live buffer, including uncheckpointed edits. Only the final check
// holds input while the other windows are inspected and the rename commits.
let attachmentHold;
window.__nativeAttachmentSnapshot = (base, token, hold) => {
  if (token !== imageToken || busy || loading || composing || editorView().composing || importing ||
      document.body.inert || inlineDraft || document.querySelector('dialog[open]')) return null;
  const { paths } = attachmentInventory(raw, base);
  if (hold) {
    attachmentHold = { hold, focus: document.activeElement };
    document.body.inert = true;
  }
  return paths;
};
window.__nativeReleaseAttachment = hold => {
  if (!attachmentHold || attachmentHold.hold !== hold) return;
  const { focus } = attachmentHold;
  attachmentHold = undefined;
  document.body.inert = false;
  if (focus?.isConnected) focus.focus({ preventScroll: true });
};
const parseInlineSource = text => parseShorthands(parseInlineStyles(parseMoveSource(text)), text, syntax);

window.__nativePlanDocumentMove = ({ text, from, to, fromCanonical, toCanonical, sources, token }) => {
  if (!busy || composing || !document.body.inert || currentPath !== from || imageToken !== token || raw !== text || saved !== text) {
    throw Error('当前文档与移动快照不一致，请重新保存并移动');
  }
  return planMoveReferences(text, parseMoveSource, {
    oldDocPath: fromCanonical ?? from, newDocPath: toCanonical ?? to,
    movedFrom: fromCanonical ?? from, movedTo: toCanonical ?? to, copiedSources: sources
  });
};
window.__nativePlanMoveReferences = (documents, movedFrom, movedTo, directory, attachment = false) => {
  if (!busy || composing || !document.body.inert) throw Error('当前文件操作状态已变化，请重新规划');
  let size = 0;
  return documents.map(({ text, oldDocPath, newDocPath }) => {
    let plan;
    try { plan = planMoveReferences(text, parseMoveSource, { oldDocPath, newDocPath, movedFrom, movedTo, directory, attachment }); }
    catch (error) { throw Error(oldDocPath + ' · ' + error.message); }
    size += plan.text.length;
    for (const warning of plan.warnings) size += warning.length;
    for (const path of plan.paths) {
      for (const value of Object.values(path)) size += value.length;
    }
    if (size > 8 * 1024 * 1024) throw Error('引用规划结果过大，请缩小工作空间');
    return plan;
  });
};
originalRichState = {doc:editorView().state.doc,text:raw};
editorRaw = raw;
loading = false;
const systemTheme = matchMedia('(prefers-color-scheme: dark)');
const zoomSteps = [50,67,80,90,100,110,125,150,175,200];
for (const zoom of zoomSteps) $('pref-zoom').add(new Option(zoom + '%', zoom));
for (const family of await (api?.fontFamilies?.() || [])) {
  $('pref-fontFamily').add(new Option(family, family));
  $('pref-sourceFont').add(new Option(family, family));
}
const settings = createWritingSettings({
  read: () => api ? api.preferences() : Promise.resolve({ ...defaultWritingSettings }),
  write: (value, patch) => api ? api.savePreferences(patch) : Promise.resolve(value),
  apply: applyWritingSettings, report: text => { $('settings-status').textContent = text; $('status').textContent = text; }
});
const updateSourceCaret = sourceTypewriter($('source'), document.querySelector('main'),
  () => sourceMode && !loading && !composing && document.body.classList.contains('typewriter'));
const openThemeEditor = setupThemeEditor(settings, api);
function currentMode(value) {
  return value.theme === 'system' ? (systemTheme.matches ? 'dark' : 'light') : value.theme;
}
function applyWritingSettings(value) {
  const mode = currentMode(value);
  document.body.classList.toggle('dark', mode === 'dark');
  document.body.classList.toggle('typewriter', value.typewriter);
  document.body.classList.toggle('focus', value.focus);
  const fonts = { system: "-apple-system, BlinkMacSystemFont, 'PingFang SC', sans-serif", serif: "'Songti SC', Georgia, serif", mono: 'ui-monospace, Menlo, monospace' };
  const style = document.documentElement.style;
  style.setProperty('--writing-font', Object.hasOwn(fonts, value.fontFamily) ? fonts[value.fontFamily] : CSS.escape(value.fontFamily) + ', -apple-system, sans-serif');
  style.setProperty('--source-font', (value.sourceFont === 'mono' ? '' : CSS.escape(value.sourceFont) + ', ') + fonts.mono);
  const colors = showPalettes(value, mode);
  for (const key of ['paper','ink','accent']) style.setProperty('--rea-' + key, colors[key]);
  style.setProperty('--writing-size', value.fontSize * value.zoom / 100 + 'px');
  style.setProperty('--export-size', value.fontSize + 'px');
  style.setProperty('--writing-line-height', value.lineHeight);
  style.setProperty('--writing-width', value.contentWidth + 'px');
  for (const field of $('preferences').querySelectorAll('select,input')) {
    const key = field.id.slice(5);
    if (typeof defaultWritingSettings[key] === 'boolean') field.checked = value[key]; else field.value = value[key];
  }
  $('typewriter-toggle').setAttribute('aria-pressed', String(value.typewriter));
  document.querySelector('[data-action="focus"]').setAttribute('aria-pressed', String(value.focus && !sourceMode));
  updateSourceCaret();
  const view = editorView(); view.dispatch(view.state.tr.setMeta('addToHistory', false));
}
systemTheme.addEventListener('change', () => applyWritingSettings(settings.value));
await settings.load();
syntax = settings.value;
window.__nativeRefreshSettings = () => settings.load();
for (const field of $('preferences').querySelectorAll('select,input')) field.onchange = async () => {
  const key = field.id.slice(5), initial = defaultWritingSettings[key];
  const value = typeof initial === 'boolean' ? field.checked : typeof initial === 'number' ? Number(field.value) : field.value;
  if (await settings.change({ [key]: value })) $('settings-status').textContent = '设置已保存';
  else applyWritingSettings(settings.value);
};
$('preferences').addEventListener('close', () => { focusEditor(); });
function refresh(syncDraft = true, deferOutline = false) {
  renderSearch();
  const dirty = raw !== saved;
  const status = dirty ? '尚未保存' : '无未保存修改';
  if ($('status').textContent !== status) $('status').textContent = status;
  $('title').textContent = name + (dirty ? ' •' : '');
  document.title = `${name}${dirty ? ' •' : ''} — REA Markdown`;
  try {
    Promise.resolve(syncDraft && !composing ? api?.dirty(dirty, raw, imageToken) : undefined).catch(error => {
      $('status').textContent = `恢复副本更新失败：${error.message || error}`;
    });
  } catch (error) { $('status').textContent = `恢复副本更新失败：${error.message || error}`; }
  $('count').textContent = `${raw.replace(/\s/g, '').length} 字符 · ${raw.split('\n').length} 行`;
  if (deferOutline) {
    clearTimeout(outlineTimer);
    outlineTimer = setTimeout(renderOutline, 150);
  } else renderOutline();
}
function renderOutline() {
  clearTimeout(outlineTimer); outlineTimer = 0;
  if (loading) return;
  const source = $('source'), view = editorView();
  let headings = [];
  if (sourceMode) {
    headings = sourceHeadings(source.value, parseInlineSource);
  } else {
    headings = documentHeadings(view.state.doc);
  }
  $('outline').replaceChildren();
  for (const heading of headings) {
    const button = document.createElement('button');
    button.textContent = heading.title || '无标题';
    button.style.paddingLeft = `${12 + (heading.level - 1) * 12}px`;
    button.onclick = () => {
      if (composing || busy || loading || outlineTimer) return;
      if (sourceMode) {
        revealSourceHeading(source, heading.from, heading.to);
      } else {
        view.dispatch(view.state.tr.setSelection(TextSelection.create(view.state.doc, heading.pos + 1)).scrollIntoView().setMeta('addToHistory', false));
        view.focus();
      }
    };
    $('outline').append(button);
  }
}
function richSource(doc) {
  if (originalRichState && doc.eq(originalRichState.doc)) return originalRichState.text;
  const text = crepe.editor.action(ctx => ctx.get(serializerCtx)(doc));
  return originalRichState?.text && !originalRichState.text.endsWith('\n') ? text.replace(/\n$/, '') : text;
}
function protectionReason(value) {
  return markdownProtection(value, text => crepe.editor.action(ctx => {
    const parsed = ctx.get(parserCtx)(text);
    return parsed ? ctx.get(serializerCtx)(parsed) : null;
  }), { footnotes: true, sizedImages: true,
    inlineStyles: text => crepe.editor.action(ctx => maskInlineStyleTags(text, ctx.get(remarkCtx).parse(text))) });
}
function checkProtection() {
  const reason = protectionReason(raw);
  protection.hidden = !reason;
  protection.textContent = reason === '当前排版引擎会改写的语法或格式'
    ? '源码保护：排版转换会改写源格式。为保留原文，当前使用源码模式，仍可编辑和保存。这不一定代表语法不受支持。'
    : (reason ? `源码保护：检测到${reason}，尚未确认排版编辑能完整保留。请在源码模式继续编辑和保存。` : '');
  return reason;
}
function showMode() {
  $('source').hidden = !sourceMode; $('editor').hidden = sourceMode;
  $('mode').setAttribute('aria-pressed',String(sourceMode));
  document.querySelector('[data-action="focus"]').setAttribute('aria-pressed', String(settings.value.focus && !sourceMode));
  $('mode').textContent = sourceMode ? '排版' : '源码';
  document.body.classList.toggle('typewriter', settings.value.typewriter);
  $('typewriter-toggle').setAttribute('aria-pressed', String(settings.value.typewriter));
  syncSearch();
  renderOutline();
}
async function load(doc) {
  if (!doc) return;
  mapped = null;
  syntax = settings.value;
  documentRevision++; currentPath = doc.path; $('external-change').hidden = true;
  fileTree.setActive(doc.path);
  loading = true; imageToken = doc.path || doc.duplicate ? doc.imageToken : undefined; raw = doc.text; saved = doc.duplicate ? null : doc.savedText ?? doc.text; name = doc.name;
  restoreEndings = sourceEndings(raw);
  const protectedSource = checkProtection();
  // Every newly opened document starts with a separate undo history.
  crepe.editor.action(replaceAll('', true));
  crepe.editor.action(replaceAll(protectedSource ? '' : raw, true));
  originalRichState = protectedSource ? null : {doc:editorView().state.doc,text:raw};
  editorRaw = protectedSource ? null : raw;
  $('source').value = raw;
  const position = doc.viewPosition ? JSON.parse(doc.viewPosition) : null;
  if (position) sourceMode = position.source;
  if (protectedSource) sourceMode = true;
  showMode(); loading = false; refresh();
  if (position && position.source === sourceMode) {
    const source = $('source'), view = editorView();
    if (sourceMode) {
      source.setSelectionRange(Math.min(position.anchor,position.head),Math.max(position.anchor,position.head),position.head < position.anchor ? 'backward' : 'forward');
      source.focus({preventScroll:true}); source.scrollTop = position.scroll;
    } else {
      const max = view.state.doc.content.size;
      view.dispatch(view.state.tr.setSelection(TextSelection.between(
        view.state.doc.resolve(Math.min(position.anchor,max)),view.state.doc.resolve(Math.min(position.head,max))
      )).setMeta('addToHistory',false));
      view.focus(); document.querySelector('main').scrollTop = position.scroll;
    }
  }
  let message = protectedSource ? '已载入 · 源码保护' : '已载入';
  if (doc.duplicate === 'import') message = '已导入新文稿，请核对后保存' + (protectedSource ? ' · 源码保护' : '');
  else if (doc.duplicate) message = '未保存的副本，请选择新文件名保存';
  else if (raw !== saved) message = '已恢复未保存内容，请检查后保存';
  $('status').textContent = message + (doc.recentWarning ? '；' + doc.recentWarning : '');
}
function selectionMap(doc = editorView().state.doc) {
  if (mapped?.doc !== doc || mapped.raw !== raw) {
    // Decorations can run before the view update has refreshed raw.
    const text = sourceMode ? raw : richSource(doc);
    mapped = { doc, raw: text, map: createSelectionMap(text, parseInlineSource(text), doc) };
  }
  return mapped.map;
}
function locateHeading(fragment) {
  const view = editorView(), source = $('source');
  const items = headingTargets(sourceMode ? sourceHeadings(source.value,parseInlineSource) : documentHeadings(view.state.doc));
  const key = fragment.normalize().toLowerCase();
  let target = items.find(h => h.id === key) ?? items.find(h => h.title.normalize().toLowerCase() === key);
  if (!sourceMode && !target) {
    const element = [...view.dom.querySelectorAll('h1,h2,h3,h4,h5,h6')].find(el => el.id === fragment);
    if (element) target = {pos:view.posAtDOM(element,0)-1,title:element.textContent};
  }
  if (!target) { $('status').textContent = '未找到目标标题：' + fragment; return; }
  if (sourceMode) revealSourceHeading(source,target.from,target.to);
  else {
    view.dispatch(view.state.tr.setSelection(TextSelection.create(view.state.doc,target.pos+1)).scrollIntoView().setMeta('addToHistory',false));
    view.focus();
  }
  $('status').textContent = '已定位到标题：' + target.title;
}
async function followLink(href) {
  if (loading || composing || importing || document.body.inert || editorView().composing) return;
  try {
    const {path,fragment} = splitAddress(href);
    if (path && !currentPath) throw Error('请先保存文稿再打开相对链接');
    if (path && !await api.openLink(path,fragment,imageToken)) return;
    if (fragment) locateHeading(fragment);
  } catch (error) { $('status').textContent = error.message; }
}
function applyLinkEdit(dialog, next, start, end, value) {
  const source = $('source'), view = editorView();
  if (sourceMode) {
    if (new Set(raw.match(/\r\n|[\r\n]/g)).size > 1 &&
        value.split('\n').length !== source.value.slice(start,end).split('\n').length) {
      throw Error('混合换行文件请保持片段行数，或在源码中直接编辑');
    }
    // Return undo registration to the document before inserting the source edit.
    if (dialog.id === 'link-dialog') api.quickCancel();
    else api.referenceEditing?.(false);
    dialog.close();
    source.focus(); source.setSelectionRange(start,end);
    if (!document.execCommand('insertText',false,value)) {
      $('status').textContent = '源码替换未执行，请重新选择';
      return;
    }
    raw = sourceText(); refresh();
  } else {
    if (protectionReason(next)) throw Error('此写法需要源码保护，请定位到源码编辑');
    const parsed = crepe.editor.action(ctx => ctx.get(parserCtx)(next));
    if (!parsed || richSource(parsed) !== next) throw Error('排版保存会改变原文，请定位到源码编辑');
    const tr = view.state.tr.replaceWith(0,view.state.doc.content.size,parsed.content);
    if (dialog.id === 'link-dialog') {
      const pos = createSelectionMap(next,parseInlineSource(next),tr.doc)?.toRich(start + value.length,-1);
      if (pos != null) tr.setSelection(TextSelection.near(tr.doc.resolve(pos))).scrollIntoView();
    }
    view.dispatch(closeHistory(tr));
    view.dispatch(closeHistory(view.state.tr).setMeta('addToHistory',false));
    dialog.close();
    view.focus();
  }
}
function linkCommand(kind) {
  const source = $('source'), view = editorView(), revision = documentRevision, before = raw;
  const text = sourceMode ? source.value : raw;
  const range = sourceMode ? {anchor:source.selectionStart,head:source.selectionEnd} : selectionMap()?.toSourceSelection(view.state.selection, true);
  if (!range) throw Error('无法确认当前位置，请切换到源码模式');
  const start = Math.min(range.anchor,range.head), end = Math.max(range.anchor,range.head);
  if (kind !== 'editLink') {
    const entry = linkAt(text,parseMoveSource(text),start,end);
    if (!entry?.url) throw Error('请将光标放在要操作的链接内');
    if (kind === 'openLink') return followLink(entry.url);
    return api.copyMarkdown(entry.url).then(() => { $('status').textContent = '已复制链接地址'; });
  }
  const dialog = $('link-dialog');
  showLinkEditor({dialog, api, text, start, end, parse:parseInlineSource,
    current: () => !composing && !view.composing && before === raw && revision === documentRevision,
    apply: change => applyLinkEdit(dialog,change.next,change.start,change.end,change.value)
  });
}
function editInlineSpan(range, side, key) {
  const view = editorView(), selection = view.state.selection;
  const span = selectionMap()?.inlineSpan(range?.from ?? selection.from, range?.to ?? selection.to, range?.token);
  if (!span) { $('status').textContent = '请将光标置于可定位的行内样式中'; return false; }
  const before = view.state.doc, previous = raw, fragment = raw.slice(span.start, span.end);
  const inPlace = range && !range.token.startsWith('<') && !fragment.includes('\n');
  const field = inPlace ? document.createElement('input') : $('inline-fragment');
  const dialog = $('inline-dialog'), error = inPlace ? $('status') : $('inline-error');
  function close() {
    if (!inPlace) { dialog.close(); return; }
    inlineDraft = null;
    api?.referenceEditing?.(false);
    showInlineField(view);
    refresh(false);
  }
  function reject(message) {
    error.textContent = message;
    field.focus();
    return false;
  }
  function apply() {
    if (composing || view.composing) return false;
    if (raw !== previous || view.state.doc !== before) return reject('正文已变化，请取消后重新选择');
    const value = field.value;
    if (value === fragment) { close(); return true; }
    const next = raw.slice(0, span.start) + value + raw.slice(span.end);
    const reason = protectionReason(next);
    if (reason) return reject('无法保留此写法，请在源码模式编辑：' + reason);
    const parsed = crepe.editor.action(ctx => ctx.get(parserCtx)(next));
    if (!parsed || richSource(parsed) !== next) return reject('排版保存会改变这段源码，请调整写法或使用源码模式');
    const block = before.resolve(span.from), start = block.start();
    const updated = parsed.nodeAt(start - 1);
    if (!updated?.sameMarkup(block.parent)) return reject('请只修改当前段落内的标记或文字');
    const tr = view.state.tr.replaceWith(start, block.end(), updated.content);
    if (!tr.doc.eq(parsed)) return reject('跨块修改请使用源码模式');
    const offset = span.start + field.selectionEnd;
    const pos = createSelectionMap(next, parseInlineSource(next), parsed)?.toRich(offset, -1);
    tr.setSelection(TextSelection.create(tr.doc, pos ?? Math.min(span.from, start + updated.content.size)));
    close();
    view.dispatch(closeHistory(tr).scrollIntoView());
    view.dispatch(closeHistory(view.state.tr).setMeta('addToHistory', false));
    return true;
  }
  field.value = fragment;
  if (inPlace) {
    inlineDraft = { field, apply };
    field.className = 'rea-inline-source';
    field.setAttribute('aria-label', '原位编辑行内 Markdown');
    field.spellcheck = false;
    field.oninput = () => { field.size = Math.max(4, field.value.length + 1); };
    field.onkeydown = event => {
      if (composing || event.isComposing || event.keyCode === 229) return;
      if (event.key === 'Escape') { event.preventDefault(); close(); }
      if (event.key === 'Enter' || event.key === 'Tab') { event.preventDefault(); apply(); }
      if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey || field.selectionStart !== field.selectionEnd) return;
      const left = event.key === 'ArrowLeft' && !field.selectionStart;
      const right = event.key === 'ArrowRight' && field.selectionEnd === field.value.length;
      if (left || right) {
        event.preventDefault();
        const edge = field.value === fragment ? (left ? span.from : span.to) : null;
        if (apply()) leaveInlineEdge(view, edge ?? view.state.selection.head);
      }
    };
    api?.referenceEditing?.(true);
    showInlineField(view, span, field);
    error.textContent = '原位编辑 · 回车应用，Esc 取消';
  } else {
    error.textContent = '';
    dialog.showModal(); field.focus();
    $('inline-apply').onclick = apply;
  }
  if (inPlace && key) {
    const boundary = side < 0 ? range.token.length : fragment.length - range.close.length;
    const cursor = boundary + side;
    if (key === 'Backspace' || key === 'Delete') {
      field.setRangeText('', Math.min(cursor, boundary), Math.max(cursor, boundary), 'start');
    } else field.setSelectionRange(cursor, cursor);
  } else if (side < 0) field.setSelectionRange(0, range.token.length);
  else if (side > 0) field.setSelectionRange(fragment.length - (range.close ?? range.token).length, fragment.length);
  else field.select();
  if (inPlace) field.oninput();
  return true;
}
document.addEventListener('pointerdown', event => {
  if (inlineDraft && event.target !== inlineDraft.field && !inlineDraft.apply()) {
    event.preventDefault(); event.stopPropagation();
  }
}, true);
$('inline-cancel').onclick = () => $('inline-dialog').close();
$('inline-dialog').addEventListener('close', () => { $('inline-apply').onclick = null; focusEditor(); });
async function toggleSource() {
  const source = $('source'), view = editorView();
  let selection, bookmark;
  if (sourceMode) {
    if (raw !== editorRaw && checkProtection()) {
      $('status').textContent = '已保留源码模式，详见上方保护提示';
      source.focus(); return false;
    }
    const backward = source.selectionDirection === 'backward';
    const anchor = backward ? source.selectionEnd : source.selectionStart;
    const head = backward ? source.selectionStart : source.selectionEnd;
    if (raw !== editorRaw) {
      loading = true;
      try {
        const parsed = crepe.editor.action(ctx => ctx.get(parserCtx)(raw));
        view.dispatch(closeHistory(view.state.tr.replaceWith(0, view.state.doc.content.size, parsed.content)));
        view.dispatch(closeHistory(view.state.tr).setMeta('addToHistory', false));
        originalRichState = {doc:view.state.doc,text:raw}; editorRaw = raw;
      } finally { loading = false; }
    }
    const map = selectionMap();
    const grid = map?.grid;
    selection = grid && grid.anchor === anchor && grid.head === head ? grid.selection : map?.toRichSelection(anchor, head);
    bookmark = { anchor, head };
  } else {
    const map = selectionMap();
    selection = map?.richSelection === view.state.selection ? map.bookmark : map?.toSourceSelection(view.state.selection);
    if (map) map.grid = view.state.selection.$anchorCell ? { ...selection, selection: view.state.selection } : null;
    if (source.value !== raw) source.value = raw;
  }
  sourceMode = !sourceMode;
  showMode();
  if (sourceMode) {
    source.focus();
    if (selection) {
      revealSourceHeading(source, selection.head, selection.head);
      source.setSelectionRange(Math.min(selection.anchor, selection.head), Math.max(selection.anchor, selection.head), selection.anchor > selection.head ? 'backward' : 'forward');
    }
  } else {
    if (selection) {
      view.dispatch(view.state.tr.setSelection(selection.$anchorCell ? selection : TextSelection.create(view.state.doc, selection.anchor, selection.head)).scrollIntoView().setMeta('addToHistory', false));
      // Several offsets in a delimiter or link destination share one rich caret.
      // Reuse the exact source endpoints only while that selection is untouched.
      Object.assign(selectionMap(), { richSelection: view.state.selection, bookmark });
    }
    view.focus();
  }
  if (!selection) $('status').textContent = '已切换模式；此文档的精确光标映射暂不可用';
  return true;
}
function sourceText(inputType) {
  const { value, selectionEnd } = $('source');
  const text = restoreEndings(raw, value, inputType, selectionEnd);
  return text !== saved && saved?.includes('\r') && value === saved.replace(/\r\n?/g, '\n') ? saved : text;
}
$('source').addEventListener('input', event => {
  // Candidate text and the temporary deletion of a selection are not edits
  // to the separator history. Record the final replacement once on commit.
  if (composition?.value !== undefined) return;
  raw = sourceText(event.inputType); refresh(true, true);
});
$('source').addEventListener('keydown', event => {
  if (!busy && !composing && !loading && !importing) sourceKey($('source'), event, syntax);
});
for (const kind of ['paste', 'drop']) $('source').addEventListener(kind, event => {
  const files = (event.clipboardData || event.dataTransfer)?.files;
  if (files?.length) {
    event.preventDefault();
    $('status').textContent = '请切换到排版模式粘贴或拖入图片，源码模式可使用顶部“图片”按钮';
  }
});
function applyTable(view, tr) {
  if (!tr) return false;
  if (tr.docChanged) {
    // Reject any cell edit whose text, structure or alignment would be
    // different after saving. Check just this table, including empty cells.
    const table = selectedRect(tr).table;
    const block = tr.doc.type.create(null, table);
    const text = crepe.editor.action(ctx => ctx.get(serializerCtx)(block));
    const parsed = crepe.editor.action(ctx => ctx.get(parserCtx)(text));
    if (!parsed?.firstChild?.eq(table) || parsed.childCount !== 1 || protectionReason(text)) {
      throw Error('表格无法原样写回，请检查首尾空白、标记或列数');
    }
    view.dispatch(closeHistory(tr).scrollIntoView());
    view.dispatch(closeHistory(view.state.tr).setMeta('addToHistory', false));
  } else view.dispatch(tr.setMeta('addToHistory', false).scrollIntoView());
  return true;
}

function handleTableKey(view, event) {
  if (!inOneTable(view.state)) return false;
  try { return applyTable(view, tableKey(view.state, event)); }
  catch (error) { $('status').textContent = error.message; return true; }
}

function pasteTable(view, text, rectangle) {
  if (!rectangle && !view.state.selection.$from.sameParent(view.state.selection.$to)) throw Error('请先选择矩形单元格区域');
  const tr = rectangle ? fillCells(view.state, parseGrid(text), syntax) : pasteCellText(view.state, text, syntax);
  applyTable(view, tr);
  view.focus();
}

function handleTablePaste(view, event) {
  const data = event.clipboardData;
  if (!data || data.files.length || !inOneTable(view.state)) return false;
  const text = data.getData('text/plain');
  const rectangle = !!view.state.selection.$anchorCell || /<table[\s>]/i.test(data.getData('text/html'));
  if (!text || (!rectangle && (!/[\t\r\n]/.test(text) || data.getData('text/html')))) return false;
  if (busy || composing || view.composing || loading || importing) return true;
  try { pasteTable(view, text, rectangle); }
  catch (error) { $('status').textContent = error.message; }
  return true;
}

async function sourceBlockAction(kind) {
  const field = $('source'), direction = field.selectionDirection;
  const bom = field.value.startsWith('\uFEFF') ? 1 : 0;
  const text = field.value.slice(bom);
  const start = Math.max(0, field.selectionStart - bom), end = Math.max(0, field.selectionEnd - bom);
  let edit;
  if (kind === 'formatTableSource') {
    edit = formatSourceTable(text, start, end, parseMoveSource);
  } else {
    const block = sourceCode(text, parseMoveSource(text), start, end);
    if (kind === 'formatCodeCopy' || kind === 'formatCodeFenceCopy') {
      await api.copyMarkdown(kind === 'formatCodeCopy' ? block.body : block.raw);
      $('status').textContent = '已复制代码'; return;
    }
    edit = indentCodeLines(block, start, end, kind.endsWith('All'), kind.includes('Outdent'));
    const next = text.slice(0, edit.from) + edit.value + text.slice(edit.to);
    const checked = sourceCode(next, parseMoveSource(next), block.from, block.from);
    if (checked.body !== edit.value || checked.to !== block.to + edit.value.length - block.body.length) {
      throw Error('缩进会改变围栏范围，请先调整围栏长度');
    }
  }
  field.focus();
  if (text.slice(edit.from, edit.to) !== edit.value) {
    field.setSelectionRange(bom + edit.from, bom + edit.to);
    if (!document.execCommand('insertText', false, edit.value)) throw Error('未能修改源码');
  }
  field.setSelectionRange(bom + edit.start, bom + edit.end, direction);
}

function blockDialog(kind) {
  const view = editorView(), state = view.state, revision = documentRevision;
  const table = kind === 'formatTableInsert';
  const dialog = $(table ? 'new-table' : 'edit-code-block');
  if (!table) {
    const block = currentCodeBlock(state);
    if (!block) throw Error('请先将光标放在代码块中');
    $('block-language').value = block.node.attrs.language;
    $('block-fence').value = block.node.attrs.fence[0];
    $('block-meta').value = block.node.attrs.meta;
    $('block-body').value = block.node.textContent;
  }
  const form = dialog.querySelector('form'), error = dialog.querySelector('[role=status]');
  error.textContent = '';
  form.onsubmit = event => {
    event.preventDefault();
    if (composing || view.composing) return;
    try {
      if (documentRevision !== revision || view.state.doc !== state.doc) throw Error('文档已变化，请重新打开');
      const tr = table ? crepe.editor.action(ctx => insertSizedTable(ctx, state, $('table-rows').valueAsNumber, $('table-columns').valueAsNumber))
        : editCode(state, $('block-language').value.trim(), $('block-body').value, $('block-fence').value, $('block-meta').value.trim());
      if (tr && !table) {
        const block = tr.selection.$from.parent;
        const doc = state.schema.topNodeType.create(null, block);
        const parsed = crepe.editor.action(ctx => ctx.get(parserCtx)(ctx.get(serializerCtx)(doc)));
        if (!parsed?.firstChild?.eq(block) || parsed.childCount !== 1) throw Error('该代码块无法原样保存，请使用源码模式');
      }
      dialog.close();
      if (tr) {
        view.dispatch(closeHistory(tr));
        view.dispatch(closeHistory(view.state.tr).setMeta('addToHistory', false));
      }
      view.focus();
    } catch (e) { error.textContent = e.message; }
  };
  dialog.querySelector('[data-cancel]').onclick = () => dialog.close();
  dialog.addEventListener('close', () => { form.onsubmit = null; }, {once:true});
  dialog.showModal();
}
async function action(kind, file) {
  if ($('quick-open')?.open || $('link-dialog')?.open || globalThis.document?.body?.inert) return;
  if ($('theme-editor')?.hidden === false || $('new-table')?.open || $('edit-code-block')?.open || $('reference-dialog')?.open || $('inline-dialog')?.open) return;
  if ($('preferences').open && !['preferences', 'closePreferences', 'resetPreferences'].includes(kind)) return;
  if (importing) { $('status').textContent = '图片正在导入，请稍后再操作'; return; }
  if (busy) return;
  if (composing && (kind.startsWith('palette-') || kind.startsWith('zoom') || ['theme','themeSystem','focus','importTheme','exportTheme'].includes(kind) || kind.startsWith('extension') || kind.startsWith('format') || ['manageAttachments','moveDocument','trashDocument','moveFolder','renameFolder','trashFolder','attachmentFolder','documentHistory','replaceWorkspace','imageSize','copyPlain','copyMarkdown', 'pastePlain','source', 'goToLine', 'new', 'open', 'save', 'saveAs', 'duplicate', 'importDocument', 'html', 'htmlPlain', 'odt', 'rtf', 'epub', 'png', 'docx', 'pdf', 'print', 'image', 'find', 'findNext', 'findPrevious', 'replace', 'replaceOne', 'replaceAll', 'rename', 'reload', 'workspaceSearch', 'openSearch', 'preferences', 'typewriter', 'frontMatter', 'createDocument', 'createFolder', 'openRecent'].includes(kind))) {
    $('status').textContent = '请先完成当前输入法候选字，再执行操作'; return;
  }
  if (['quickOpen','locateSearch','locateHeading','editLink','openLink','copyLink'].includes(kind) && (loading || composing)) return;
  if (kind === 'quickOpen') { void showQuickOpen(); return; }
  busy = true;
  try {
    if (kind === 'focusEditor' || kind === 'focusNavigation') {
      if (composing) return;
      if (kind === 'focusEditor') focusEditor();
      else (document.querySelector('#files [aria-current="page"]') || document.querySelector('[data-action="folder"]')).focus();
    }
    else if (['editLink','openLink','copyLink'].includes(kind)) await linkCommand(kind);
    else if (kind === 'locateHeading') {
      if (file.token !== imageToken || !file.unchanged || raw !== saved) {
        $('status').textContent = '目标文稿有改动，已保留编辑位置';
      } else locateHeading(file.fragment);
    }
    else if (kind === 'source') await toggleSource();
    else if (['manageAttachments','moveDocument','trashDocument','moveFolder','renameFolder','trashFolder','documentHistory'].includes(kind)) {
      if (raw !== saved) { $('status').textContent = '请先保存当前修改，再执行文件操作'; return; }
      let plan;
      if (kind === 'moveDocument') plan = imageTransferPlan(raw, text => crepe.editor.action(ctx => ctx.get(remarkCtx).parse(text)));
      if (kind === 'manageAttachments') {
        if (!currentPath) throw Error('请先保存文档并打开所在工作空间');
        const { paths, warnings } = attachmentInventory(raw, currentPath);
        plan = { paths, warnings, token: imageToken, text: raw };
      }
      const doc = await api[kind](plan);
      if (doc) { if (typeof doc.text === 'string') await load(doc); await fileTree.refresh(true); if (doc.operationStatus) $('status').textContent = doc.operationStatus; }
    }
    else if (kind === 'imageSize') {
      if (sourceMode) { $('status').textContent = '请在排版模式选中一张图片'; return; }
      const view = editorView(), { node, from } = view.state.selection;
      if (node?.type.name !== 'image') { $('status').textContent = '请先点击选中一张图片'; return; }
      const width = await api.imageSize(node.attrs.width || 0);
      if (width == null) return;
      view.dispatch(closeHistory(view.state.tr.setNodeMarkup(from, undefined, { ...node.attrs, width: width || null })));
      view.dispatch(closeHistory(view.state.tr).setMeta('addToHistory', false)); view.focus();
    }
    else if (kind === 'attachmentFolder') { if (await api.attachmentFolder()) $('status').textContent = '附件目录设置已保存；已有图片保持原路径'; }
    else if (kind === 'replaceWorkspace') {
      if (raw !== saved) { $('status').textContent = '请先保存当前修改'; return; }
      const result = await api.replaceWorkspace($('workspace-query').value, $('workspace-replacement').value, $('workspace-case').checked, $('workspace-whole').checked, $('workspace-regex').checked);
      if (result) { if (result.document) await load(result.document); workspaceSearch.changed(); $('status').textContent = result.status; }
    }
    else if (kind === 'frontMatter') {
      if (sourceMode && !(await toggleSource())) return;
      const view = editorView();
      if (view.state.doc.firstChild?.type.name === 'front_matter') {
        view.dispatch(view.state.tr.setSelection(TextSelection.create(view.state.doc, 1)).scrollIntoView().setMeta('addToHistory', false));
      } else {
        const node = view.state.schema.nodes.front_matter.create(null, view.state.schema.text('title: 无标题'));
        const tr = view.state.tr.insert(0, node);
        view.dispatch(closeHistory(tr).setSelection(TextSelection.create(tr.doc, 1 + node.content.size)).scrollIntoView());
        view.dispatch(closeHistory(view.state.tr).setMeta('addToHistory', false));
      }
      view.focus(); $('status').textContent = '可编辑 YAML 元数据；⌘Enter 返回正文。元数据配置不会自动执行。';
    }
    else if (kind === 'preferences') {
      $('settings-status').textContent = '';
      showPalettes(settings.value, currentMode(settings.value));
      $('preferences').showModal();
    }
    else if (kind === 'closePreferences') $('preferences').close();
    else if (kind === 'resetPreferences') {
      if (await settings.change(defaultWritingSettings)) $('settings-status').textContent = '已恢复默认写作设置';
    }
    else if (kind.startsWith('palette-')) {
      const key = kind.slice(8), theme = paletteNames.light.includes(key) ? 'light' : 'dark';
      if (await settings.change({ theme, [theme + 'Palette']: key })) $('status').textContent = '已切换到' + palettes[key].name;
    }
    else if (kind === 'themeSystem' || kind === 'theme') {
      const theme = kind === 'themeSystem' ? 'system' : currentMode(settings.value) === 'dark' ? 'light' : 'dark';
      if (await settings.change({ theme })) $('status').textContent = theme === 'system' ? '外观跟随系统' : '已切换明暗主题';
    }
    else if (kind === 'importTheme') {
      const mode = currentMode(settings.value), css = await api.importTheme();
      if (css != null) openThemeEditor(mode, css);
    }
    else if (kind === 'exportTheme') {
      const css = paletteCSS(showPalettes(settings.value, currentMode(settings.value)));
      $('status').textContent = await api.exportTheme(css) ? '已导出当前配色' : '已取消导出';
    }
    else if (kind.startsWith('zoom')) {
      const index = zoomSteps.indexOf(settings.value.zoom) + (kind === 'zoomIn' ? 1 : -1);
      const zoom = kind === 'zoomReset' ? 100 : zoomSteps[Math.max(0, Math.min(zoomSteps.length - 1, index))];
      if (await settings.change({ zoom })) $('status').textContent = '写作缩放 ' + zoom + '%';
    }
    else if (kind === 'typewriter' || kind === 'focus') {
      if (kind === 'focus' && sourceMode) { $('status').textContent = '段落专注用于排版模式，请先切换到排版'; return; }
      if (await settings.change({ [kind]: !settings.value[kind] })) {
        focusEditor();
        $('status').textContent = (kind === 'focus' ? '段落专注' : '打字机模式') + (settings.value[kind] ? '已开启' : '已关闭');
      }
    }
    else if (kind === 'workspaceSearch') workspaceSearch.show();
    else if (kind === 'closeWorkspaceSearch') { workspaceSearch.close(); focusEditor(); }
    else if (kind === 'find' || kind === 'replace') {
      $('findbar').hidden = false; syncSearch();
      const field = $(kind === 'replace' ? 'replacement' : 'query'); field.focus(); field.select();
    }
    else if (kind === 'closeFind') { $('findbar').hidden = true; syncSearch(); focusEditor(); }
    else if (kind === 'findNext' || kind === 'findPrevious') navigateSearch(kind === 'findNext' ? 1 : -1);
    else if (kind === 'replaceOne' || kind === 'replaceAll') replaceSearch(kind === 'replaceAll');
    else if (kind === 'extensionReferences') {
      const source = $('source'), view = editorView(), revision = documentRevision, before = raw;
      const text = sourceMode ? source.value : raw;
      const offset = sourceMode ? source.selectionStart : selectionMap()?.toSource(view.state.selection.from) ?? 0;
      const selectedNode = view.state.selection.node;
      const selectedDefinition = !sourceMode && selectedNode?.type.name === 'reference_definition' ? selectedNode.attrs.identifier : null;
      const opened = showReferencePanel({ dialog: $('reference-dialog'), text, offset, selectedDefinition, follow:followLink,
        parse: value => crepe.editor.action(ctx => ctx.get(remarkCtx).parse(value)),
        current: () => !composing && !view.composing && before === raw && revision === documentRevision,
        reveal(entry) {
          $('reference-dialog').close();
          if (!sourceMode) { if (source.value !== raw) source.value = raw; sourceMode = true; showMode(); }
          revealSourceHeading(source, entry.start, entry.end);
        },
        apply(next, entry, value) {
          applyLinkEdit($('reference-dialog'),next,entry.start,entry.end,value);
        }
      });
      if (opened) api.referenceEditing?.(true);
      else $('status').textContent = '当前文档没有可定位的链接或脚注';
    }
    else if (kind.startsWith('extension')) {
      if (sourceMode) { $('status').textContent = '请切换到排版模式插入扩展语法'; return; }
      if (!insertExtension(editorView(), kind)) $('status').textContent = '当前选区不适用此操作';
    }
    else if ((kind === 'formatTableSource' || /^formatCode(?:FenceCopy|Copy|(?:In|Out)dent(?:All)?)$/.test(kind)) && sourceMode) {
      await sourceBlockAction(kind);
    }
    else if (kind.startsWith('format')) {
      if (sourceMode) { $('status').textContent = '请切换到排版模式使用格式命令'; return; }
      if (kind === 'formatEditMarkers') { editInlineSpan(); return; }
      if (kind === 'formatTableInsert' || kind === 'formatCodeEdit') { blockDialog(kind); return; }
      const view = editorView();
      if (kind.startsWith('formatTable') && !inOneTable(view.state)) {
        $('status').textContent = '请在同一张表格内选择单元格'; return;
      }
      if (kind === 'formatTableSource') {
        if (await toggleSource()) await sourceBlockAction(kind);
        return;
      }
      if (kind.startsWith('formatTableSelect')) {
        applyTable(view, selectCells(view.state, kind.slice('formatTableSelect'.length)));
        view.focus(); return;
      }
      if (kind === 'formatTableClear') {
        applyTable(view, fillCells(view.state, [['']], syntax)); view.focus(); return;
      }
      if (kind === 'formatTableTSV') {
        await api.copyMarkdown(gridText(view.state)); $('status').textContent = '已复制选中单元格'; return;
      }
      if (kind === 'formatCodeCopy' || kind === 'formatCodeFenceCopy' || kind === 'formatTableCopy') {
        let text;
        if (kind !== 'formatTableCopy') {
          const block = currentCodeBlock(view.state);
          if (!block) throw Error('请先将光标放在代码块中');
          text = kind === 'formatCodeCopy' ? block.node.textContent :
            crepe.editor.action(ctx => ctx.get(serializerCtx)(view.state.doc.type.create(null, block.node))).replace(/\n$/, '');
        } else {
          text = crepe.editor.action(ctx => ctx.get(serializerCtx)(view.state.schema.topNodeType.create(null, selectedRect(view.state).table)));
        }
        await api.copyMarkdown(text);
        $('status').textContent = kind === 'formatTableCopy' ? '已复制表格 Markdown' : '已复制代码'; return;
      }
      if (kind === 'formatTablePaste') {
        const { doc, selection } = view.state;
        const text = await api.plainText();
        if (!text) throw Error('剪贴板中没有文本');
        if (composing || view.composing || view.state.doc !== doc || !selection.eq(view.state.selection)) throw Error('内容或选区已改变，请重新粘贴');
        pasteTable(view, text, true); return;
      }
      if (!crepe.editor.action(ctx => runFormatting(view, kind, ctx, syntax))) $('status').textContent = '当前选区不适用此格式操作';
    }
    else if (kind === 'copyMarkdown' || kind === 'copyPlain') {
      const view = editorView(), source = $('source');
      const plain = kind === 'copyPlain';
      if (sourceMode) {
        if (source.selectionStart === source.selectionEnd) { $('status').textContent = '请先选择要复制的文字'; return; }
        await api.copyMarkdown(source.value.slice(source.selectionStart, source.selectionEnd));
      }
      else if (view.state.selection.$anchorCell) {
        const value = plain ? gridText(view.state) : crepe.editor.action(ctx => ctx.get(serializerCtx)(gridMarkdownDoc(view.state)));
        await api.copyMarkdown(value);
      } else {
        const { selection, schema } = view.state;
        if (selection.empty) { $('status').textContent = '请先选择要复制的文字'; return; }
        const content = selection.$from.depth > 1 ? clippedBlocks(selection) : selection.content().content;
        const doc = schema.topNodeType.createAndFill(null, content);
        if (!doc) throw new Error('当前选区无法转换为 Markdown');
        const value = plain ? plainSelection(doc) : crepe.editor.action(ctx => ctx.get(serializerCtx)(doc));
        if (!value) throw new Error('当前选区没有可复制的文字');
        await api.copyMarkdown(value);
      }
      $('status').textContent = plain ? '已复制纯文本' : '已复制 Markdown';
    }
    else if (kind === 'pastePlain') {
      const source = $('source'), view = editorView(), before = raw;
      const selection = sourceMode ? [source.selectionStart, source.selectionEnd, source.selectionDirection] : view.state.selection;
      const text = await api.plainText();
      if (!text) { $('status').textContent = '剪贴板中没有文本'; return; }
      if (composing || view.composing || raw !== before || (sourceMode
        ? selection[0] !== source.selectionStart || selection[1] !== source.selectionEnd || selection[2] !== source.selectionDirection
        : !selection.eq(view.state.selection))) {
        $('status').textContent = '内容或选区已改变，请重新粘贴'; return;
      }
      if (sourceMode) {
        $('source').focus();
        if (!document.execCommand('insertText', false, text.replace(/\r\n?/g, '\n'))) throw new Error('纯文本粘贴未执行，请在源码编辑区重试');
      } else {
        if (selection.$anchorCell || (selection.$from.depth >= 4 && inOneTable(view.state))) {
          pasteTable(view, text, !!selection.$anchorCell); return;
        }
        const normalized = text.replace(/\r\n?/g, '\n');
        const { state } = view;
        const literal = value => /[~^]|==/.test(value) ? literalContent(state.schema, value, syntax)
          : value ? Fragment.from(state.schema.text(value)) : Fragment.empty;
        let tr = (state.selection.$from.depth > 1 || state.selection.$to.depth > 1) ? structuredPaste(state, normalized, literal) : null;
        if (tr) {
          if (protectionReason(richSource(tr.doc))) throw Error('此处的粘贴无法原样保存，请在源码中粘贴');
        } else if (state.selection.$from.parent.type.spec.code) tr = state.tr.insertText(normalized);
        else {
          const nodes = normalized.split('\n').map(line => state.schema.nodes.paragraph.create(null, literal(line)));
          tr = state.tr.replaceSelection(new Slice(Fragment.from(nodes), 1, 1));
        }
        view.dispatch(closeHistory(tr).scrollIntoView());
        view.dispatch(closeHistory(view.state.tr).setMeta('addToHistory', false));
        view.focus();
      }
    }
    else if (!api) $('status').textContent = '请通过桌面应用使用文件功能';
    else if (kind === 'goToLine') {
      const text = raw.replace(/\r\n?/g, '\n');
      const line = await api.goToLine(text.split('\n').length);
      if (line == null) return;
      const range = sourceLineRange(text, line);
      if (!sourceMode) { $('source').value = raw; sourceMode = true; showMode(); }
      revealSourceHeading($('source'), range.from, range.to);
      $('status').textContent = `已定位到源码第 ${line} 行`;
    }
    else if (kind === 'createDocument' || kind === 'createFolder') {
      const created = await api[kind]();
      if (!created) return;
      if (kind === 'createDocument') await load(created);
      await fileTree.refresh(true);
      if (kind === 'createDocument') await fileTree.reveal();
      $('status').textContent = (kind === 'createDocument' ? '文档已创建并打开' : '文件夹已创建：' + created.name) + (created.recentWarning ? '；' + created.recentWarning : '');
    }
    else if (kind === 'new') await load(await api.new());
    else if (kind === 'open') await load(await api.open(file));
    else if (kind === 'openRecent') await load(await api.openRecent(file));
    else if (kind === 'openSearch' || kind === 'locateSearch') {
      let warning, existing = kind === 'locateSearch' ? file : null;
      if (kind === 'openSearch') {
        const doc = await api.openSearch(file.path, file);
        if (!doc) return;
        existing = doc.existing;
        if (!existing) {
          await load(doc);
          if (doc.searchFingerprint !== file.fingerprint) { $('status').textContent = '文件内容已变化，已打开当前版本，请重新搜索后定位'; return; }
          warning = doc.recentWarning;
        }
      }
      if (existing && (!existing.unchanged || existing.token !== imageToken || existing.path !== currentPath || raw !== saved)) {
        $('status').textContent = '文稿有改动，已保留编辑位置，请核对后重新搜索';
        return;
      }
      if (!sourceMode) { sourceMode = true; $('source').value = raw; showMode(); }
      $('source').focus(); $('source').setSelectionRange(file.from, file.to);
      const lineHeight = parseFloat(getComputedStyle($('source')).lineHeight);
      $('source').scrollTop = Math.max(0, (file.line - 3) * lineHeight);
      $('status').textContent = `已定位到源码第 ${file.line} 行` + (warning ? '；' + warning : '');
    }
    else if (kind === 'reload') await load(await api.reload(currentPath));
    else if (kind === 'rename') {
      if (!currentPath || raw !== saved) { $('status').textContent = '请先保存文档和修改，再重命名'; return; }
      const result = await api.rename(currentPath, imageToken, raw);
      if (result) {
        if (result.text !== raw) await load(result);
        else {
          documentRevision++; currentPath = result.path; name = result.name; imageToken = result.imageToken;
          fileTree.setActive(currentPath);
          document.querySelectorAll('#editor img[data-rea-src]').forEach(img => { img.src = imageURL(img.dataset.reaSrc, imageToken); });
          refresh();
        }
        pendingFilesChange = true;
        await fileTree.refresh(true);
        $('status').textContent = result.operationStatus + (result.recentWarning ? '；' + result.recentWarning : '');
      }
    }
    else if (kind === 'importDocument') {
      $('status').textContent = '正在导入…';
      $('status').textContent = await api.importDocument() ? '已在新窗口导入' : '已取消导入';
    }
    else if (kind === 'duplicate') await api.duplicate(raw);
    else if (kind === 'save' || kind === 'saveAs') await saveDocument(kind === 'saveAs');
    else if (kind === 'image') {
      const image = await api.pickImage();
      if (!image) return;
      if (sourceMode) {
        $('source').setRangeText(`\n\n${imageMarkdown(image)}\n\n`, $('source').selectionStart, $('source').selectionEnd, 'end');
        raw = sourceText(); refresh(); $('source').focus();
      } else crepe.editor.action(ctx => {
        const view = ctx.get(editorViewCtx);
        view.dispatch(view.state.tr.replaceSelectionWith(view.state.schema.nodes.image.create(image)).scrollIntoView());
        view.focus();
      });
    } else if (kind === 'folder') {
      const folder = await api.folder();
      if (folder) { showWorkspace(folder); $('status').textContent = '工作空间已打开，展开文件夹查看文档'; }
    } else if (kind === 'closeWorkspace') {
      await api.closeWorkspace();
      workspacePath = undefined; fileTree.clear(); workspaceSearch.setRoot(undefined); workspaceSearch.close();
      $('folder-tools').hidden = true; $('close-workspace').hidden = true;
      $('folder-name').textContent = ''; $('folder-name').title = '';
      $('status').textContent = '工作空间已关闭';
    } else if (kind === 'refreshFolder') await fileTree.refresh();
    else if (kind === 'revealFile') await fileTree.reveal();
    else if (['html','htmlPlain','odt','rtf','epub','png','docx','pdf','print'].includes(kind)) {
      const wasSource = sourceMode;
      if (sourceMode && !(await toggleSource())) { $('status').textContent = '源码保护文档暂不支持排版导出或打印'; return; }
      let article, sheet, message;
      const active = document.activeElement;
      try {
        await waitForDiagrams(editorView());
        const output = await createExport(editorView(), name, src => ['pdf','print'].includes(kind) ? imageURL(src, imageToken) : api.exportImage(src, imageToken), kind);
        article = output.article;
        if (['pdf','png','print'].includes(kind)) {
          sheet = document.createElement('style'); sheet.textContent = output.css;
          document.head.append(sheet); document.body.append(article); document.body.classList.add('exporting');
          await Promise.all([...article.querySelectorAll('img')].map(img => img.decode()));
          await document.fonts.ready;
        }
        const result = !['pdf','png','print'].includes(kind) ? await api.exportFile(kind === 'htmlPlain' ? 'html' : kind, output.html)
          : kind === 'png' ? await api.png(article.getBoundingClientRect().toJSON())
          : kind === 'pdf' ? await api.pdf({ ...pdfPages(article, await api.pdfPaper()), title: output.title }) : await api.print();
        message = result ? (kind === 'print' ? '打印操作已完成' : (kind === 'htmlPlain' ? '无样式 HTML' : kind.toUpperCase()) + ' 已导出') : (kind === 'print' ? '已取消打印' : '已取消导出');
      } finally {
        article?.remove(); sheet?.remove(); document.body.classList.remove('exporting');
        if (wasSource) await toggleSource(); else active?.focus({ preventScroll: true });
      }
      $('status').textContent = message;
    }
  } catch (error) { $('status').textContent = error.message; }
  finally { busy = false; if (pendingFilesChange) void checkFiles(); }
}
async function saveDocument(saveAs) {
  const snapshot = raw;
  const plan = saveAs || (!currentPath && imageToken) ? imageTransferPlan(snapshot, text => crepe.editor.action(ctx => ctx.get(remarkCtx).parse(text))) : { sources: [], issue: '' };
  const result = await api.save(snapshot, saveAs, plan);
  if (!result) return false;
  documentRevision++; currentPath = result.path; $('external-change').hidden = true;
  name = result.name; saved = snapshot; imageToken = result.imageToken; fileTree.setActive(result.path);
  document.querySelectorAll('#editor img[data-rea-src]').forEach(img => { img.src = imageURL(img.dataset.reaSrc, imageToken); });
  // Native save already cleared the draft; only resync if newer edits arrived.
  refresh(raw !== saved); $('status').textContent = (result.saveStatus || '已保存') + (result.recentWarning ? '；' + result.recentWarning : '');
  return true;
}
function showWorkspace(folder) {
  workspacePath = folder.path; fileTree.set(folder); workspaceSearch.setRoot(folder.path);
  $('folder-name').textContent = folder.name; $('folder-name').title = folder.path;
  $('folder-tools').hidden = false; $('close-workspace').hidden = false;
}
function editorView() { return crepe.editor.action(ctx => ctx.get(editorViewCtx)); }
function focusEditor() { if (sourceMode) $('source').focus(); else editorView().focus(); }
function cancelRegex() {
  clearTimeout(regexTimer);
  regexWorker?.terminate();
  regexResult = regexWorker = regexAfterReplace = undefined;
}
function currentRegex() {
  const snapshot = sourceMode ? $('source').value : editorView().state.doc;
  if (regexResult?.snapshot === snapshot) return regexResult;
  const after = regexAfterReplace;
  cancelRegex();
  const result = regexResult = { snapshot, matches: [], index: 0, message: '正在查找…' };
  const finish = ({ matches = [], error }) => {
    if (regexResult !== result) return;
    clearTimeout(regexTimer); regexWorker?.terminate(); regexWorker = undefined;
    result.matches = matches;
    result.message = error;
    result.index = after ? Math.max(0, matches.findIndex(match => match.from >= after.end)) : 0;
    if (!sourceMode) {
      const view = editorView();
      view.dispatch(view.state.tr.setMeta(searchKey, { matches, index: result.index }).setMeta('addToHistory', false));
    }
    renderSearch();
    if (after || $('query') === document.activeElement) selectSearchMatch(false);
  };
  try {
    regexWorker = new RegexWorker();
    regexWorker.onmessage = event => finish(event.data);
    regexWorker.onerror = () => finish({ error: '无法运行正则查找' });
    regexTimer = setTimeout(() => finish({ error: '匹配超时，请简化表达式' }), 1500);
    regexWorker.postMessage({ runs: sourceMode ? [{ start: 0, text: snapshot }] : documentRuns(snapshot),
      query: $('query').value, caseSensitive: $('match-case').checked, wholeWord: $('whole-word').checked });
  } catch {
    result.message = '无法运行正则查找'; clearTimeout(regexTimer); regexWorker?.terminate(); regexWorker = undefined;
  }
  return result;
}
function searchState() {
  if (!$('findbar').hidden && $('find-regex').checked && $('query').value) return currentRegex();
  if (!sourceMode) return searchKey.getState(editorView().state);
  const matches = $('findbar').hidden ? [] : textMatches($('source').value, $('query').value, $('match-case').checked, $('whole-word').checked);
  sourceSearchIndex = Math.max(0, Math.min(sourceSearchIndex, matches.length - 1));
  return { matches, index: sourceSearchIndex };
}
function renderSearch() {
  if (loading) return;
  const { matches, index, message } = searchState();
  $('find-count').textContent = message || (matches.length ? `${index + 1} / ${matches.length}` : '0 / 0');
  $('find-scope').textContent = (sourceMode ? '范围：Markdown 源码' : '范围：排版文本（含元数据，不跨段落）') +
    ($('find-regex').checked ? ' · 替换支持 $0、$1–$99、$$' : '');
  for (const id of ['find-previous', 'find-next', 'replace-one', 'replace-all']) $(id).disabled = !matches.length;
}
function syncSearch() {
  cancelRegex();
  sourceSearchIndex = 0;
  const view = editorView();
  const query = sourceMode || $('findbar').hidden || $('find-regex').checked ? '' : $('query').value;
  view.dispatch(view.state.tr.setMeta(searchKey, { query, caseSensitive: $('match-case').checked, wholeWord: $('whole-word').checked, index: 0 }).setMeta('addToHistory', false));
  renderSearch();
}
function selectSearchMatch(focus) {
  const { matches, index } = searchState(), match = matches[index];
  if (!match) return;
  if (sourceMode) {
    if (focus) $('source').focus();
    $('source').setSelectionRange(match.from, match.to);
  } else {
    const view = editorView();
    view.dispatch(view.state.tr.setSelection(TextSelection.create(view.state.doc, match.from, match.to)).scrollIntoView().setMeta('addToHistory', false));
    if (focus) view.focus();
  }
}
function navigateSearch(direction) {
  if ($('findbar').hidden) { $('findbar').hidden = false; syncSearch(); }
  const { matches, index } = searchState();
  if (!matches.length) return;
  const next = (index + direction + matches.length) % matches.length;
  if ($('find-regex').checked) regexResult.index = next;
  if (sourceMode) sourceSearchIndex = next;
  else { const view = editorView(); view.dispatch(view.state.tr.setMeta(searchKey, { index: next }).setMeta('addToHistory', false)); }
  renderSearch(); selectSearchMatch(!$('findbar').contains(document.activeElement));
}
function replaceSearch(all) {
  if ($('findbar').hidden) return;
  const { matches, index } = searchState();
  if (!matches.length) return;
  let selected = all ? matches : [matches[index]];
  const regex = $('find-regex').checked, replacement = $('replacement').value;
  if (regex) {
    selected = regexEdits(selected, replacement).filter(match => match.groups[0] !== match.value);
    if (!selected.length) { navigateSearch(1); $('status').textContent = '匹配内容未改变'; return; }
    if (sourceMode && raw.includes('\r') && new Set(raw.match(/\r\n|[\r\n]/g)).size > 1 &&
        selected.some(match => match.groups[0].includes('\n') || match.value.includes('\n'))) {
      $('status').textContent = '混合换行文档仅支持行内替换，已保留原文字节'; return;
    }
  }
  const firstMatch = selected[0];
  const end = firstMatch.from + (firstMatch.value ?? replacement).length + (firstMatch.from === firstMatch.to ? 1 : 0);
  if (sourceMode) {
    const first = firstMatch.from, last = selected.at(-1).to;
    const text = replaceTextMatches($('source').value.slice(first, last), selected.map(match => ({ ...match, from: match.from - first, to: match.to - first })), replacement);
    const source = $('source'); source.focus(); source.setSelectionRange(first, last);
    // WebKit's editing command records one native undo operation, including replace-all.
    if (regex) regexAfterReplace = { end: all ? 0 : end };
    if (!document.execCommand('insertText', false, text)) { regexAfterReplace = undefined; $('status').textContent = '替换未执行，请在源码编辑区重试'; return; }
    raw = sourceText(); refresh();
    if (!regex) {
      const remaining = searchState().matches;
      sourceSearchIndex = all ? 0 : Math.max(0, remaining.findIndex(match => match.from >= end));
    }
  } else {
    const view = editorView(), tr = replaceDocumentMatches(view.state, selected, replacement);
    if (!validFrontMatter(tr.doc)) { $('status').textContent = frontMatterError; return; }
    if (regex) regexAfterReplace = { end: all ? 0 : end };
    const remaining = regex ? [] : documentMatches(tr.doc, $('query').value, $('match-case').checked, $('whole-word').checked);
    const next = all ? 0 : Math.max(0, remaining.findIndex(match => match.from >= end));
    view.dispatch(closeHistory(tr).setMeta(searchKey, { index: next }));
    view.dispatch(closeHistory(view.state.tr).setMeta('addToHistory', false));
    view.focus();
  }
  renderSearch(); selectSearchMatch(true);
  $('status').textContent = `已替换 ${selected.length} 处，可撤销`;
}
document.querySelectorAll('[data-action]').forEach(button => button.onclick = () => action(button.dataset.action));
$('query').oninput = () => { if (!composing) { syncSearch(); selectSearchMatch(false); } };
$('query').addEventListener('compositionend', () => { syncSearch(); selectSearchMatch(false); });
$('find-regex').onchange = $('whole-word').onchange = $('match-case').onchange = () => { syncSearch(); selectSearchMatch(false); };
$('findbar').onkeydown = event => {
  if (event.isComposing || composing) return;
  if (event.key === 'Escape') { event.preventDefault(); action('closeFind'); }
  else if (event.key === 'Enter' && event.target === $('query')) { event.preventDefault(); action(event.shiftKey ? 'findPrevious' : 'findNext'); }
  else if (event.key === 'Enter' && event.target === $('replacement')) { event.preventDefault(); action('replaceOne'); }
};
let resumeFocus, frozenText;
window.__nativeCloseState = () => {
  if (inlineDraft || $('link-dialog').open) return null;
  if ($('quick-open').open) $('quick-open').close();
  if (busy || loading || composing || importing || document.body.inert || $('preferences').open || $('inline-dialog').open || $('reference-dialog').open || $('new-table').open || $('edit-code-block').open) return null;
  const position = capturePosition(sourceMode,$('source'),editorView(),document.querySelector('main'));
  const dirty = raw !== saved;
  const result = {path:currentPath || '',dirty,position};
  if (dirty) result.text = raw;
  frozenText = raw; resumeFocus = document.activeElement;
  document.body.inert = true;
  return result;
};
window.__nativeSaveFrozen = async () => {
  if (!document.body.inert || raw !== frozenText || composing || busy || importing || loading) return {error:'文档状态已改变，请重新保存。'};
  try {
    if (!await saveDocument(false)) return {cancelled:true};
    return {status:$('status').textContent};
  } catch (error) { return {error:error.message}; }
};
window.__nativeResumeEditing = () => {
  if (frozenText === undefined) return;
  frozenText = undefined; document.body.inert = false;
  if (raw !== saved) refresh();
  resumeFocus?.focus({preventScroll:true}); resumeFocus = undefined;
};
function recordPosition() {
  if (document.body.inert || !api?.viewPosition || positionFrame || !currentPath || loading) return;
  positionFrame = requestAnimationFrame(() => {
    positionFrame = 0;
    if (!document.body.inert && currentPath && !loading && !composing && !document.body.classList.contains('exporting')) {
      const value = capturePosition(sourceMode, $('source'), editorView(), document.querySelector('main'));
      api.viewPosition(currentPath,imageToken,value).catch(error => { $('status').textContent = '记录编辑位置失败：' + error.message; });
    }
  });
}
for (const event of ['selectionchange','select','scroll','keyup','pointerup','focusout']) document.addEventListener(event,recordPosition,true);
const editorDOM = editorView().dom;
// CodeMirror binds Cmd+/ to line comments. Keep the app's mode shortcut
// consistent when the code editor receives the key before the menu does.
editorDOM.addEventListener('keydown', event => {
  if (!event.metaKey || event.ctrlKey || event.altKey || event.shiftKey ||
      event.key !== '/' || !event.target.closest('.cm-content')) return;
  event.preventDefault(); event.stopPropagation();
  if (!event.repeat && !event.isComposing && event.keyCode !== 229) void action('source');
}, true);
editorDOM.addEventListener('mousedown', event => {
  if (!busy && !composing && !loading && !importing && !sourceMode) startCellDrag(editorView(), event);
}, true);
let composition;
document.addEventListener('compositionstart', event => {
  composing = true;
  composition = null;
  const field = $('source');
  if (event.target === inlineDraft?.field || (event.target !== field && !editorDOM.contains(event.target))) return;
  composition = { raw, revision: documentRevision };
  if (event.target === field) {
    Object.assign(composition, { value: field.value, start: field.selectionStart, end: field.selectionEnd, direction: field.selectionDirection });
  } else if (event.target === editorDOM) {
    const view = editorView();
    composition.state = view.state;
    view.dispatch(closeHistory(view.state.tr));
  }
}, true);
document.addEventListener('compositionend', event => {
  const before = composition;
  if (!before) { composing = false; return; }
  // Wait for the final WebKit input and ProseMirror DOM flush. Cancellation can
  // leave just the deletion of the old selection, even across multiple blocks.
  setTimeout(() => {
    if (composition !== before) return;
    const view = editorView();
    const cancelled = !event.data && documentRevision === before.revision;
    if (cancelled && before.state) {
      const { state } = before;
      if (view.state.doc.eq(state.doc) || view.state.doc.eq(state.tr.deleteSelection().doc)) {
        view.updateState(state);
        raw = editorRaw = before.raw;
      }
    } else if (cancelled && before.value !== undefined) {
      const field = $('source'), { start, end, value, direction } = before;
      if (field.value === value.slice(0, start) + value.slice(end)) {
        if (start !== end) field.setRangeText(value.slice(start, end), start, start);
        field.setSelectionRange(start, end, direction);
        raw = before.raw;
      }
    }
    if (before.value !== undefined && documentRevision === before.revision) raw = sourceText();
    composition = null; composing = false;
    refresh();
    if (pendingFilesChange) void checkFiles();
  }, 0);
}, true);
editorDOM.setAttribute('role','textbox'); editorDOM.setAttribute('aria-label','排版正文');
editorDOM.setAttribute('aria-multiline','true');
// Native menu commands have no preceding pointerdown in the web view.
api?.onAction((kind, file) => {
  if (!inlineDraft || inlineDraft.apply()) return action(kind, file);
});
$('reference-dialog').addEventListener('close', () => api?.referenceEditing?.(false));
api?.onDocument(async doc => {
  await load(doc);
  if (doc.initialHeading && doc.imageToken === imageToken) locateHeading(doc.initialHeading);
});
async function checkFiles() {
  if (!api || busy || importing || composing || checkingFiles) return;
  pendingFilesChange = false; checkingFiles = true;
  const path = currentPath, revision = documentRevision;
  try {
    const result = await api.fileState();
    if (revision !== documentRevision || busy || importing || composing) { pendingFilesChange = true; return; }
    if (path === currentPath && result.path === (currentPath || '')) {
      $('external-change').hidden = result.state === 'unchanged';
      $('external-message').textContent = ({ modified: '磁盘文件已在外部修改，编辑区内容已保留。', missing: '磁盘文件已删除或移动，编辑区内容已保留，请另存为。', unreadable: '无法读取磁盘文件，编辑区内容已保留。' })[result.state] || '';
    }
    if (workspacePath) await fileTree.refresh(true);
  } catch (error) { $('status').textContent = '检查文件变化失败：' + error.message; }
  finally { checkingFiles = false; if (pendingFilesChange) void checkFiles(); }
}
api?.onFilesChanged(() => { workspaceSearch.changed(); pendingFilesChange = true; void checkFiles(); });
document.addEventListener('compositionend', () => { if (pendingFilesChange) void checkFiles(); });
refresh();
if (api) {
  busy = true;
  try {
    const folder = await api.restoreWorkspace();
    if (folder) { showWorkspace(folder); $('status').textContent = '已恢复上次工作空间'; }
  } catch (error) {
    $('status').textContent = '上次工作空间无法打开，可重新选择文件夹：' + error.message;
  } finally { busy = false; }
}
const startup = await api?.ready();
if (startup?.warning) $('status').textContent = startup.warning;

})().catch(error => { document.getElementById("status").textContent = "编辑器加载失败：" + error.message; });
