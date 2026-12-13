import { $mark, $node, $remark } from '@milkdown/kit/utils';

// Keep the previous paste/import behaviour for reference-style images. A file
// whose image spelling would change still goes through the round-trip guard.
export const referenceImages = $remark('reaReferenceImages', () => () => tree => {
  const images = [], definitions = new Map();
  function visit(node) {
    if (node.type === 'imageReference') images.push(node);
    if (node.type === 'definition' && !definitions.has(node.identifier)) definitions.set(node.identifier, node);
    node.children?.forEach(visit);
  }
  visit(tree);
  for (const image of images) {
    const definition = definitions.get(image.identifier);
    if (definition) Object.assign(image, { type: 'image', url: definition.url, title: definition.title });
  }
});
export const referenceLink = $mark('reference_link', () => ({
  inclusive: false,
  attrs: { label: {}, identifier: {}, referenceType: { default: 'full' } },
  parseDOM: [{ tag: 'span[data-ref-label]', getAttrs: dom => ({
    label: dom.dataset.refLabel, identifier: dom.dataset.refId, referenceType: dom.dataset.refType
  }) }],
  toDOM: mark => ['span', { 'data-ref-label': mark.attrs.label, 'data-ref-id': mark.attrs.identifier,
    'data-ref-type': mark.attrs.referenceType, title: '引用定义：' + mark.attrs.label }, 0],
  parseMarkdown: { match: n => n.type === 'linkReference', runner(state, node, type) {
    const { label, identifier, referenceType } = node;
    state.openMark(type, { label, identifier, referenceType }).next(node.children).closeMark(type);
  } },
  toMarkdown: { match: mark => mark.type.name === 'reference_link', runner(state, mark) {
    state.withMark(mark, 'linkReference', undefined, mark.attrs);
  } }
}));

export const referenceDefinition = $node('reference_definition', () => ({
  group: 'block', atom: true, attrs: { label: {}, identifier: {}, url: {}, title: { default: null } },
  parseDOM: [{ tag: 'div[data-ref-definition][data-ref-url]', getAttrs: dom => ({
    label: dom.dataset.refDefinition, identifier: dom.dataset.refId, url: dom.dataset.refUrl, title: dom.dataset.refTitle ?? null
  }) }],
  toDOM(node) {
    const { label, url, title } = node.attrs;
    return ['div', { 'data-ref-definition': label, 'data-ref-id': node.attrs.identifier, 'data-ref-url': url, 'data-ref-title': title }, '[' + label + ']: ' + url + (title ? ' "' + title + '"' : '')];
  },
  parseMarkdown: { match: n => n.type === 'definition', runner(state, node, type) {
    const { label, identifier, url, title } = node;
    state.addNode(type, { label, identifier, url, title: title ?? null });
  } },
  toMarkdown: { match: n => n.type.name === 'reference_definition', runner(state, node) {
    state.addNode('definition', undefined, undefined, node.attrs);
  } }
}));

const names = { link: '行内链接', linkReference: '引用链接', definition: '链接定义',
  footnoteReference: '脚注引用', footnoteDefinition: '脚注定义', imageReference: '图片引用' };

export function referenceEntries(text, tree) {
  const entries = [];
  function visit(node) {
    if (names[node.type] && node.position) {
      const { start, end } = node.position;
      entries.push({ type: node.type, name: names[node.type], id: node.identifier, label: node.label,
        url: node.url, form: node.referenceType, start: start.offset,
        end: end.offset, line: start.line, fragment: text.slice(start.offset, end.offset) });
    }
    node.children?.forEach(visit);
  }
  visit(tree);
  return entries;
}

export function relatedEntries(entries, entry) {
  const footnote = entry.type.startsWith('footnote');
  const family = entries.filter(other => entry.id != null && entry.id === other.id && other.type.startsWith('footnote') === footnote);
  const definition = family.find(other => other.type === (footnote ? 'footnoteDefinition' : 'definition'));
  const refs = family.filter(other => other.type.endsWith('Reference'));
  return { definition, family, next: refs[(refs.indexOf(entry) + 1) % refs.length] };
}

// Change label tokens only. Shorthand needs an explicit label to preserve its visible text.
export function renameReferenceGroup(text, entries, entry, label, parse) {
  const { family, definition } = relatedEntries(entries, entry);
  if (!definition || family.filter(e => e.type === definition.type).length !== 1) {
    throw Error('请先处理缺失或重复的定义');
  }
  const foot = entry.type.startsWith('footnote');
  if (!/^[\p{L}\p{N}\p{M}_. -]{1,128}$/u.test(label) || label.trim() !== label || (foot && label.includes(' '))) {
    throw Error('请输入有效标签，脚注标签不能包含空格');
  }
  const id = parse(foot ? '[^' + label + ']: note' : '[' + label + ']: url').children[0]?.identifier;
  if (!id || entries.some(e => e.id === id && e.type.startsWith('footnote') === foot && e.id !== entry.id)) {
    throw Error('标签已存在或无法解析');
  }
  if (label === definition.label) return text;
  return rewriteLabels(text,entries,new Map(family.map(e => [e,{label,id}])),parse);
}

export function renumberFootnotes(text, entries, parse) {
  const numbers = new Map(), definitions = new Set();
  for (const e of entries) {
    if (e.type === 'footnoteReference' && !numbers.has(e.id)) numbers.set(e.id,String(numbers.size+1));
    if (e.type === 'footnoteDefinition') {
      if (definitions.has(e.id)) throw Error('存在重复的脚注定义，请先核对');
      definitions.add(e.id);
    }
  }
  if (!numbers.size || numbers.size !== definitions.size) throw Error('请先核对未引用的脚注定义');
  const changes = new Map();
  for (const e of entries) {
    if (!e.type.startsWith('footnote')) continue;
    const label = numbers.get(e.id);
    if (!label || !definitions.has(e.id)) throw Error('脚注引用与定义不匹配');
    changes.set(e,{label,id:label});
  }
  return rewriteLabels(text,entries,changes,parse);
}

function rewriteLabels(text, entries, changes, parse) {
  const edits = Array.from(changes, ([e,{label}]) => {
    const foot = e.type.startsWith('footnote');
    if (e.form === 'shortcut') return { start:e.end, end:e.end, value:'[' + label + ']' };
    const bracket = foot || e.type === 'definition' ? 0 : e.fragment.lastIndexOf('[');
    const start = e.start + bracket + (foot ? 2 : 1);
    const end = text.indexOf(']', start);
    if (bracket < 0 || end < start || end >= e.end || /[\\\r\n]/.test(text.slice(start, end))) {
      throw Error('无法可靠定位原标签，请在源码中核对');
    }
    return { start, end, value:label };
  }).sort((a,b) => a.start - b.start);
  let cursor = 0;
  const chunks = [];
  for (const edit of edits) {
    if (edit.start < cursor) throw Error('标签范围重叠');
    chunks.push(text.slice(cursor, edit.start), edit.value);
    cursor = edit.end;
  }
  const next = chunks.join('') + text.slice(cursor);
  const checked = referenceEntries(next, parse(next));
  if (checked.length !== entries.length || entries.some((e,i) => checked[i].type !== e.type ||
      checked[i].url !== e.url || checked[i].id !== (changes.get(e)?.id ?? e.id))) {
    throw Error('改名会改变其他引用或普通文字，请更换标签');
  }
  return next;
}

// Validate in the whole document. Unresolved Markdown references are plain
// text in the parser, and a block definition can absorb neighbouring lines.
export function editedReference(text, entry, value, parse) {
  const next = text.slice(0, entry.start) + value + text.slice(entry.end);
  const match = referenceEntries(next, parse(next)).find(other => other.start === entry.start &&
    other.end === entry.start + value.length && other.type === entry.type);
  if (!match) throw Error('请保留当前项的 Markdown 结构；引用须有对应定义');
  if ((entry.type === 'definition' || entry.type === 'footnoteDefinition') && match.id !== entry.id) {
    throw Error('定义标签需与现有引用对应，请用“整组改名”同时更新引用');
  }
  return next;
}

export function exportReferenceLinks(article, doc) {
  const definitions = new Map();
  doc.descendants(node => {
    if (node.type.name === 'reference_definition' && !definitions.has(node.attrs.identifier)) {
      definitions.set(node.attrs.identifier, node.attrs);
    }
  });
  for (const span of article.querySelectorAll('span[data-ref-id]')) {
    const def = definitions.get(span.dataset.refId);
    if (!def) continue;
    const anchor = document.createElement('a');
    anchor.setAttribute('href', def.url);
    if (def.title) anchor.title = def.title;
    anchor.append(...span.childNodes); span.replaceWith(anchor);
  }
  article.querySelectorAll('[data-ref-definition]').forEach(node => node.remove());
}
