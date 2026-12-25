import { decodeString } from 'micromark-util-decode-string';
import { parseSizedImage } from './image-size.js';

// The destination token excludes the label and title, even in an image nested
// in a link. Keep parser coordinates off the AST consumed by the editor.
const destinations = new WeakMap();
export const destinationSpan = node => destinations.get(node);
export function moveReferenceOffsets() {
  const data = this.data();
  function remember(token) {
    destinations.set(this.stack.at(-1), [token.start.offset, token.end.offset]);
  }
  (data.fromMarkdownExtensions ??= []).push({ enter: { resourceDestination: remember, definitionDestination: remember } });
}

function absolute(path) {
  const parts = [];
  for (const part of path.split('/')) {
    if (part === '..') parts.pop();
    else if (part && part !== '.') parts.push(part);
  }
  // macOS presents temporary and system folders using both spellings.
  if (parts[0] === 'private' && ['tmp','var','etc'].includes(parts[1])) parts.shift();
  return '/' + parts.join('/');
}
const parent = path => path.slice(0, path.lastIndexOf('/')) || '/';
const join = (dir, path) => dir === '/' ? '/' + path : dir + '/' + path;

function movedTarget(target, from, to, directory) {
  if (target === from || (directory && target.startsWith(from + '/'))) return to + target.slice(from.length);
  const normalized = target.normalize('NFC'), origin = from.normalize('NFC');
  if (normalized === origin || (directory && normalized.startsWith(origin + '/'))) {
    throw Error('目标与移动路径使用不同的 Unicode 拼写，请先核对');
  }
  return target;
}

function localParts(href) {
  const pathname = href.split(/[?#]/, 1)[0];
  if (!pathname || /^(?:\/|[a-z][a-z\d+.-]*:)/i.test(pathname)) return null;
  const segments = pathname.split('/').map(part => {
    let name;
    try { name = decodeURIComponent(part); } catch { throw Error('相对地址包含无效的百分号编码'); }
    if (/[\/\\\u0000-\u001f\u007f]/.test(name) || ((name === '..' || name === '.') && name !== part)) {
      throw Error('相对地址含有不明确的路径分隔符或编码的点目录');
    }
    return name;
  });
  return { pathname, segments, decoded: segments.join('/') };
}

// Retain the spelling of surviving path segments and the entire original
// suffix, including entity spellings for ?/# and percent-escape letter case.
function sourceParts(raw, href) {
  const segments = [''];
  let suffix = '', decoded = '';
  for (const token of raw.matchAll(/\\[!-/:-@\[-`{-~]|&(?:#(?:\d{1,7}|x[\da-f]{1,6})|[\da-z]{1,31});|[^\\&/?#]+|[\s\S]/gi)) {
    const value = decodeString(token[0]);
    decoded += value;
    if (suffix || value === '?' || value === '#') suffix += token[0];
    else if (value === '/') segments.push('');
    else segments[segments.length - 1] += token[0];
  }
  if (decoded !== href) throw Error('无法逐字核对地址的 Markdown 转义');
  return { segments, suffix };
}

const encodeName = name => encodeURIComponent(name).replace(/[!'()*]/g, ch => '%' + ch.charCodeAt(0).toString(16).toUpperCase());

function rewrittenPath(newDir, target, parts, spelling) {
  const base = newDir.split('/').filter(Boolean), end = target.split('/').filter(Boolean);
  let shared = 0;
  while (shared < base.length && base[shared] === end[shared]) shared++;
  const names = end.slice(shared);
  const original = new Map(parts.segments.map((name, i) => [name, spelling.segments[i]]));
  const encoded = names.map(name => original.get(name) ?? encodeName(name));
  // Reuse original spellings from the filename backwards. New directory names
  // originate on disk, so encode their literal percent signs exactly once.
  let old = parts.segments.length - 1;
  while (old >= 0 && ['', '.'].includes(parts.segments[old])) old--;
  for (let i = names.length - 1; i >= 0 && names[i] === parts.segments[old]; i--, old--) encoded[i] = spelling.segments[old];
  const result = [...Array(base.length - shared).fill('..'), ...encoded];
  if (!result.length) result.push('.');
  else if (result[0] !== '..' && (parts.pathname.startsWith('./') || /^[a-z][a-z\d+.-]*:/i.test(decodeString(result[0])))) result.unshift('.');
  if (parts.pathname.endsWith('/')) result.push('');
  return result.join('/') + spelling.suffix;
}

function collect(text, tree) {
  const links = [], warnings = new Set(), imageIds = new Set(), linkIds = new Set(), defined = new Set();
  let rooted = false;
  function visit(node) {
    if (node.type === 'linkReference') linkIds.add(node.identifier);
    if (node.type === 'imageReference') imageIds.add(node.identifier);
    if (['link', 'image', 'definition'].includes(node.type)) {
      let span = destinations.get(node);
      if (span && text[span[0]] === '<') span = [span[0] + 1, span[1] - 1];
      const first = node.type === 'definition' && !defined.has(node.identifier);
      if (first) defined.add(node.identifier);
      links.push({ node, href: node.url, span, first });
    } else if (node.type === 'html') {
      const sized = parseSizedImage(node.value);
      if (sized) {
        const start = node.position.start.offset;
        const raw = /^<img src="([^"]*)"/.exec(text.slice(start, node.position.end.offset));
        const offset = start + '<img src="'.length;
        links.push({ node, href: sized.src, span: raw && [offset, offset + raw[1].length], sized: true });
      } else if (/\b(?:src|href|srcset)\s*=/i.test(node.value)) warnings.add('原始 HTML 中的地址需要手动核对');
    } else if (node.type === 'yaml' || node.type === 'toml') {
      warnings.add('Front Matter 中的路径需要手动核对');
      if (/typora-root-url/i.test(node.value)) rooted = true;
    }
    node.children?.forEach(visit);
  }
  visit(tree);
  return { links, warnings, rooted, imageIds, linkIds };
}

// oldDocPath/newDocPath are the containing file's paths. movedFrom/movedTo
// describe the item being moved, which may be a different file or a directory.
export function planMoveReferences(text, parse, { oldDocPath, newDocPath, movedFrom, movedTo, directory = false, copiedSources = [], attachment = false }) {
  if (![oldDocPath,newDocPath,movedFrom,movedTo].every(p => typeof p === 'string' && p.startsWith('/'))) throw Error('移动引用需要绝对文件路径');
  const bom = text.startsWith('\uFEFF') ? '\uFEFF' : '';
  const source = text.slice(bom.length);
  const tree = parse(source);
  const { links, warnings, rooted, imageIds, linkIds } = collect(source, tree);
  const uncertainHeader = /^(?:---|\+\+\+)[ \t]*(?:\r|\n)/.test(source) && !['yaml', 'toml'].includes(tree.children[0]?.type);
  const oldDir = absolute(parent(oldDocPath)), newDir = absolute(parent(newDocPath));
  const from = absolute(movedFrom), to = absolute(movedTo);
  const copied = new Set(copiedSources);
  const paths = [], edits = [], expected = [];
  let pathSize = 0;
  for (const entry of links) {
    const { node, href, span, first, sized } = entry;
    if (attachment && node.type === 'definition' && (!first || !(imageIds.has(node.identifier) || linkIds.has(node.identifier)))) {
      expected.push(href);
      continue;
    }
    let rewritten = href;
    try {
      const parts = localParts(href);
      if (!parts) {
        if (/^\/(?!\/)|^file:/i.test(href)) {
          let path;
          try {
            const url = new URL(href, 'file:///');
            if (!url.hostname || url.hostname === 'localhost') path = absolute(decodeURIComponent(url.pathname));
          } catch {}
          if (path && movedTarget(path, from, to, directory) !== path) warnings.add('绝对地址指向移动项，需手动核对：' + href);
        }
      } else {
        const oldTraversal = join(oldDir, parts.decoded);
        const oldTarget = absolute(oldTraversal);
        let newTarget = movedTarget(oldTarget, from, to, directory);
        const defaultTarget = absolute(join(newDir, parts.decoded));
        const isImage = sized || node.type === 'image' || (first && imageIds.has(node.identifier));
        if (isImage && copied.has(href) && absolute(oldDocPath) === from && !directory) {
          if (first && linkIds.has(node.identifier) && newTarget !== defaultTarget) throw Error('图片与普通链接共用定义，复制后将指向不同文件');
          newTarget = defaultTarget;
        }
        if (newTarget !== defaultTarget) {
          if (uncertainHeader) throw Error('无法安全识别 Front Matter，未改写引用');
          if (rooted) throw Error('此文档配置了 typora-root-url，无法推断相对路径');
          if (!span) throw Error('解析器未提供目标地址的源码位置');
          const raw = source.slice(...span);
          const spelling = sourceParts(raw, href);
          let value;
          if (!directory && oldDir === newDir && parent(from) === parent(to)) {
            // Only the basename changes. Keep the original directory tokens, even escaped separators.
            if (parts.segments.at(-1) !== from.slice(from.lastIndexOf('/') + 1)) throw Error('无法确认链接末段是原文件名');
            const prefix = raw.slice(0, raw.length - spelling.suffix.length - spelling.segments.at(-1).length);
            value = prefix + encodeName(to.slice(to.lastIndexOf('/') + 1)) + spelling.suffix;
          } else value = rewrittenPath(newDir, newTarget, parts, spelling);
          rewritten = decodeString(value);
          edits.push({ start: span[0], end: span[1], value });
        }
        const result = localParts(rewritten);
        if (!result || absolute(join(newDir, result.decoded)) !== newTarget) throw Error('目标路径未通过往返校验');
        const newTraversal = join(newDir, result.decoded);
        pathSize += oldTarget.length + newTarget.length + href.length + rewritten.length + oldTraversal.length + newTraversal.length;
        if (paths.length >= 10000 || pathSize > 4 * 1024 * 1024) throw Error('单文档引用核查超过 10000 条或 4 Mi UTF-16 单元');
        const path = { oldTarget, newTarget, source: href, rewritten, oldTraversal, newTraversal };
        if (attachment) {
          path.kind = isImage ? 'image' : 'link';
          if (rewritten !== href) {
            path.start = String(span[0] + bom.length);
            path.end = String(span[1] + bom.length);
            path.value = edits.at(-1).value;
          }
        }
        paths.push(path);
      }
    } catch (error) { throw Error('第 ' + node.position.start.line + ' 行 ' + href + '：' + error.message); }
    expected.push(rewritten);
  }
  if (attachment && from === to) {
    if (uncertainHeader) throw Error('无法安全识别 Front Matter，未列出附件');
    if (rooted) throw Error('此文档配置了 typora-root-url，无法安全核对相对附件');
  }
  if (!edits.length) return { text, count: 0, warnings: [...warnings], paths };
  edits.sort((a,b) => a.start - b.start);
  // A wrapping link precedes its nested image in the AST but its destination comes last.
  if (attachment) paths.sort((a,b) => (a.start ?? Infinity) - (b.start ?? Infinity));
  const chunks = []; let cursor = 0;
  for (const edit of edits) {
    if (edit.start < cursor) throw Error('目标源码范围重叠');
    chunks.push(source.slice(cursor, edit.start), edit.value); cursor = edit.end;
  }
  const updated = chunks.join('') + source.slice(cursor);
  const checked = collect(updated, parse(updated)).links;
  if (checked.length !== links.length || checked.some(({node, href}, i) => node.type !== links[i].node.type || href !== expected[i])) {
    throw Error('修复后的引用未通过 Markdown 解析校验');
  }
  return { text: bom + updated, count: edits.length, warnings: [...warnings], paths };
}
