import { $mark, $remark } from '@milkdown/kit/utils';
import { decodeString } from 'micromark-util-decode-string';

export const styleTags = {
  underline: 'u', highlight: 'mark', superscript: 'sup', subscript: 'sub',
  keyboard: 'kbd', htmlBold: 'b', htmlItalic: 'i', htmlStrike: 's',
  htmlStrong: 'strong', htmlEmphasis: 'em', htmlDelete: 'del'
};
export const shorthandTokens = { highlight: '==', superscript: '^', subscript: '~' };
const tokenTypes = { '==': 'highlight', '^': 'superscript', '~': 'subscript' };
const styles = Object.entries(styleTags);
const stylePair = new RegExp('^<(/?)(' + Object.values(styleTags).join('|') + ')>$');
const phrasing = new Set(['paragraph', 'heading', 'tableCell', 'strong', 'emphasis', 'delete', 'link', 'linkReference']);

// Only literal, attribute-free pairs within the same phrasing container become
// editor marks. Keep malformed or block-level HTML for the protection check.
export function parseInlineStyles(node, pairs = []) {
  if (!node.children) return node;
  for (const child of node.children) parseInlineStyles(child, pairs);
  if (!phrasing.has(node.type)) return node;
  const output = [], stack = [], matched = [];
  for (const child of node.children) {
    if (['tableCell', 'paragraph', 'heading'].includes(node.type) && child.type === 'html' && /^<br(?: ?\/)?>$/.test(child.value)) {
      child.type = 'cellBreak';
      pairs.push(child.position);
    }
    const tag = child.type === 'html' && stylePair.exec(child.value);
    const children = stack.at(-1)?.children ?? output;
    if (!tag) children.push(child);
    else if (!tag[1]) stack.push({ tag: tag[2], open: child, children: [] });
    else {
      const frame = stack.pop();
      if (frame?.tag !== tag[2] || !frame.children.length) return node;
      const parent = stack.at(-1)?.children ?? output;
      const type = styles.find(([, name]) => name === frame.tag)[0];
      parent.push({ type, children: frame.children, position: { start: frame.open.position.start, end: child.position.end } });
      matched.push(frame.open.position, child.position);
    }
  }
  if (!stack.length && matched.length) {
    node.children = output;
    for (const range of matched) pairs.push(range);
  }
  return node;
}
export function maskInlineStyleTags(text, tree) {
  const pairs = [];
  parseInlineStyles(tree, pairs);
  const parts = [];
  let pos = 0;
  for (const { start, end } of pairs.sort((a, b) => a.start.offset - b.start.offset)) {
    parts.push(text.slice(pos, start.offset)); pos = end.offset;
  }
  return parts.join('') + text.slice(pos);
}
// Match only literal runs in positioned text. A pair can enclose other
// phrasing nodes, but cannot start in a label and end outside the link.
export function parseShorthands(node, source, enabled, keepEscapes = false) {
  if (!node.children) return node;
  for (const child of node.children) parseShorthands(child, source, enabled, keepEscapes);
  if (!phrasing.has(node.type) && !Object.hasOwn(styleTags, node.type)) return node;
  if (node.type === 'link' && source[node.position?.start.offset] !== '[') return node;
  const output = [], open = new Map();
  for (const child of node.children) {
    if (child.type !== 'text' || !child.position || !/[~^=]/.test(child.value)) {
      output.push(child);
      continue;
    }
    const { start, end } = child.position, raw = source.slice(start.offset, end.offset);
    if (decodeString(raw) !== child.value) { output.push(child); continue; }
    const position = (a, b) => ({ start: { offset: start.offset + a }, end: { offset: start.offset + b } });
    let cursor = 0;
    function textTo(index) {
      if (index > cursor) output.push({ type: 'text', value: decodeString(raw.slice(cursor, index)), position: position(cursor, index) });
      cursor = index;
    }
    for (const match of raw.matchAll(/\\[\s\S]|=+|~+|\^+/g)) {
      const token = match[0], type = tokenTypes[token];
      const i = match.index, j = i + token.length;
      if (keepEscapes && /^\\[~^=]$/.test(token)) {
        textTo(i);
        output.push({ type: 'escapedDelimiter', value: token[1], position: position(i, j) });
        cursor = j;
        continue;
      }
      if (!type || !enabled[type]) continue;
      const first = open.get(type), at = start.offset + i;
      const body = first && source.slice(first.offset + token.length, at);
      if (body && !/^\s|\s$|[\r\n]/.test(body) && (type === 'highlight' || !/\s/.test(body))) {
        textTo(i);
        const children = output.splice(first.index + 1);
        output[first.index] = { type, shorthand: true, children,
          position: { start: { offset: first.offset }, end: { offset: start.offset + j } } };
        for (const [name, item] of open) if (item.index >= first.index) open.delete(name);
        cursor = j;
      } else if (source[at + token.length] && !/\s/.test(source[at + token.length])) {
        textTo(i);
        open.set(type, { index: output.length, offset: at });
        textTo(j);
      }
    }
    textTo(raw.length);
  }
  node.children = output;
  if (node.type === 'strong' || node.type === 'emphasis') {
    for (const child of output) {
      if (child.type === 'link' || Object.hasOwn(styleTags, child.type)) child.outside = node.type;
    }
  }
  return node;
}
// ProseMirror flattens coincident marks. Remember which of the two opened
// first so **[x](url)** and [**x**](url) both retain their original nesting.
function openOutside(state, mark, node) {
  const outer = node.marks.find(other => other.type.name === mark.attrs.outside);
  if (outer) outer.type.spec.toMarkdown.runner(state, outer, node);
}
export function inlineLinkSpec(spec) {
  return {
    ...spec, priority: 40, inclusive: false,
    attrs: { ...spec.attrs, outside: { default: null } },
    parseMarkdown: { ...spec.parseMarkdown, runner(state, node, type) {
      state.openMark(type, { href: node.url, title: node.title, outside: node.outside });
      state.next(node.children); state.closeMark(type);
    } },
    toMarkdown: { ...spec.toMarkdown, runner(state, mark, node) {
      openOutside(state, mark, node);
      spec.toMarkdown.runner(state, mark, node);
    } }
  };
}
export const inlineStyleRemark = settings => $remark('reaInlineStyles', () => () => (tree, file) =>
  parseShorthands(parseInlineStyles(tree), String(file), settings(), true));
export const inlineStyleMarks = styles.map(([name, tag]) => $mark(name, () => ({
  priority: 45, attrs: { shorthand: { default: false }, outside: { default: null } },
  parseDOM: name.startsWith('html') ? [] : [{ tag }], toDOM: () => [tag, 0],
  parseMarkdown: { match: node => node.type === name, runner(state, node, type) {
    state.openMark(type, { shorthand: !!node.shorthand, outside: node.outside }); state.next(node.children); state.closeMark(type);
  } },
  toMarkdown: { match: mark => mark.type.name === name, runner(state, mark, node) {
    openOutside(state, mark, node);
    state.withMark(mark, name, undefined, mark.attrs);
  } }
})));
// A decoded escape looks identical to an ordinary glyph in the editor.
// Keep its spelling through nearby edits, without extending it while typing.
inlineStyleMarks.push($mark('escapedDelimiter', () => ({
  inclusive: false, toDOM: () => ['span', 0],
  parseMarkdown: { match: node => node.type === 'escapedDelimiter', runner(state, node, type) {
    state.openMark(type); state.addText(node.value); state.closeMark(type);
  } },
  toMarkdown: { match: mark => mark.type.name === 'escapedDelimiter', runner(state, mark) {
    state.withMark(mark, 'escapedDelimiter');
  } }
})));
export const inlineStyleHandlers = Object.fromEntries(styles.map(([name, tag]) =>
  [name, (node, parent, state, info) => {
    const token = node.shorthand && shorthandTokens[name];
    const body = state.containerPhrasing(node, info);
    return token && (name === 'highlight' || !/\s/.test(body))
      ? token + body + token : '<' + tag + '>' + body + '</' + tag + '>';
  }]));
inlineStyleHandlers.escapedDelimiter = (node, parent, state, info) => {
  if (!node.children.every(child => child.type === 'text' && /^[~^=]+$/.test(child.value))) return state.containerPhrasing(node, info);
  return node.children.map(child => child.value.replace(/./g, '\\$&')).join('');
};
