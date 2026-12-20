import { parseInlineStyles, shorthandTokens, styleTags } from './inline-styles.js';
import { parseSizedImage } from './image-size.js';
import { parseEmptyTasks } from './empty-tasks.js';
import { decodeString } from 'micromark-util-decode-string';

// Pair source-positioned AST blocks with actual editor blocks. Unsupported
// structures return null rather than locating repeated text by a global search.
export function createSelectionMap(markdown, ast, doc) {
  const blocks = [], rich = [], pairs = [], spans = [], prefixes = [];
  function collect(node) {
    if (node.type === 'html' && parseSizedImage(node.value)) { blocks.push({ type: 'paragraph', children: [node], position: node.position }); return; }
    if (['paragraph', 'heading', 'tableCell', 'code', 'yaml', 'math'].includes(node.type)) blocks.push(node);
    else node.children?.forEach(collect);
  }
  collect(parseEmptyTasks(parseInlineStyles(ast), markdown));
  doc.descendants((node, pos) => {
    if (!node.isTextblock) return;
    let text = '';
    node.forEach(child => { text += child.isText ? child.text : ['hardbreak', 'cell_break'].includes(child.type.name) ? '\n' : '\ufffc'; });
    rich.push({ pos, text });
    return false;
  });
  if (!markdown && !blocks.length && rich.length === 1 && !rich[0].text) {
    blocks.push({ type: 'paragraph', children: [], position: { start: { offset: 0 } } });
  }
  // Milkdown adds a cursor paragraph after a terminal table/code block.
  if (rich.length === blocks.length + 1 && doc.lastChild?.type.name === 'paragraph' && !doc.lastChild.content.size && !rich.at(-1).text) {
    blocks.push({ type: 'paragraph', children: [], position: { start: { offset: markdown.length } } });
  }
  if (blocks.length !== rich.length) return null;
  function append(output, value, from, to) {
    for (let i = 0; i < value.length; i++) output.push({ value: value[i], from: from + Math.min(i, to - from - 1), to });
  }
  function inline(node, output, base) {
    const start = base + output.length;
    if (!inlineContent(node, output, base)) return false;
    if (node.type === 'link' && markdown[node.position.start.offset] === '[' && node.children.length) {
      const end = node.position.end.offset, close = markdown.slice(node.children.at(-1).position.end.offset, end);
      if (close.startsWith('](')) spans.push({ from: start, to: base + output.length, start: node.position.start.offset, end, delimiter: '[', close });
    } else if (['strong', 'emphasis', 'delete', 'inlineCode'].includes(node.type) || Object.hasOwn(styleTags, node.type)) {
      const offset = node.position.start.offset;
      const delimiter = node.shorthand ? shorthandTokens[node.type]
        : styleTags[node.type] ? '<' + styleTags[node.type] + '>'
        : node.type === 'inlineCode' ? /^`+/.exec(markdown.slice(offset))[0]
        : markdown.slice(offset, offset + (node.type === 'emphasis' ? 1 : 2));
      const close = delimiter.startsWith('<') ? '</' + styleTags[node.type] + '>' : delimiter;
      spans.push({ from: start, to: base + output.length, start: offset, end: node.position.end.offset, delimiter, close });
    }
    return true;
  }
  function inlineContent(node, output, base) {
    const from = node.position?.start.offset, to = node.position?.end.offset;
    if (!Number.isInteger(from) || !Number.isInteger(to)) return false;
    const raw = markdown.slice(from, to);
    if (node.type === 'html' && parseSizedImage(node.value)) { append(output, '\ufffc', from, to); return true; }
    if (node.type === 'text') {
      const expression = /\\[!-/:-@[-`{-~]|&(?:#(?:\d{1,7}|x[\da-f]{1,6})|[\da-z]{1,31});|[\s\S]/gi;
      const lines = node.value.split('\n'), sourceLines = raw.split('\n');
      if (lines.length !== sourceLines.length) return false;
      let offset = from;
      for (const [i, line] of sourceLines.entries()) {
        if (i) append(output, '\n', offset - 1, offset);
        // Markdown includes quote/list prefixes in the source range of a soft break.
        // Only skip a prefix when the entire decoded remainder matches this AST line.
        const skip = i ? decodeString(line).length - lines[i].length : 0;
        if (skip < 0 || /[^> \t]/.test(line.slice(0, skip))) return false;
        const content = line.slice(skip);
        if (i && decodeString(content) !== lines[i]) return false;
        for (const match of content.matchAll(expression)) {
          const start = offset + skip + match.index;
          append(output, decodeString(match[0]), start, start + match[0].length);
        }
        offset += line.length + 1;
      }
      return true;
    }
    if (node.type === 'inlineCode') {
      const fence = raw.match(/^`+/)?.[0];
      if (!fence) return false;
      let value = raw.slice(fence.length, -fence.length).replace(/\n/g, ' '), start = from + fence.length;
      if (/^ .* $/.test(value) && /[^ ]/.test(value)) { value = value.slice(1, -1); start++; }
      if (value !== node.value && value.replace(/\\\|/g, '|') === node.value) {
        for (const part of value.matchAll(/\\\||[\s\S]/g)) {
          append(output, part[0].at(-1), start + part.index, start + part.index + part[0].length);
        }
        return true;
      }
      if (value !== node.value) return false;
      for (let i = 0; i < value.length; i++) append(output, value[i], start + i, start + i + 1);
      return true;
    }
    if (['break', 'cellBreak', 'image', 'imageReference', 'footnoteReference', 'inlineMath'].includes(node.type)) {
      append(output, ['break', 'cellBreak'].includes(node.type) ? '\n' : '\ufffc', from, to); return true;
    }
    if (!Object.hasOwn(styleTags, node.type) && !['strong', 'emphasis', 'delete', 'link', 'linkReference'].includes(node.type)) return false;
    return node.children.every(child => inline(child, output, base));
  }
  for (let index = 0; index < blocks.length; index++) {
    const block = blocks[index], target = rich[index], output = [];
    let emptyOffset = block.position.start.offset;
    if (block.children) {
      if (!block.children.every(child => inline(child, output, target.pos + 1))) return null;
    } else {
      const raw = markdown.slice(block.position.start.offset, block.position.end.offset);
      const lines = raw.split('\n');
      let lineIndex = /^(?: {0,3})(?:`{3,}|~{3,}|---|\$\$)/.test(lines[0]) ? 1 : 0;
      let cursor = block.position.start.offset + lines.slice(0, lineIndex).reduce((n, line) => n + line.length + 1, 0);
      emptyOffset = cursor;
      for (const [i, value] of (block.value || '').split('\n').entries()) {
        if (lineIndex >= lines.length) return null;
        const sourceLine = lines[lineIndex++], offset = sourceLine.indexOf(value);
        if (offset < 0) return null;
        if (i) append(output, '\n', cursor - 1, cursor);
        for (let j = 0; j < value.length; j++) append(output, value[j], cursor + offset + j, cursor + offset + j + 1);
        cursor += sourceLine.length + 1;
      }
    }
    if (output.map(char => char.value).join('') !== target.text) return null;
    // The list/quote prefix and leading inline delimiters have no rendered
    // width. Their source positions belong to this line, never the previous one.
    if (block.type === 'paragraph' || block.type === 'heading') {
      const first = output[0]?.from ?? emptyOffset;
      const line = markdown.lastIndexOf('\n', Math.max(0, emptyOffset - 1)) + 1;
      if (line < first) prefixes.push({ line, first, pos: target.pos + 1, end: target.pos + 1 + output.length });
    }
    if (!output.length) pairs.push({ source: emptyOffset, rich: target.pos + 1 });
    output.forEach((char, i) => {
      pairs.push({ source: char.from, rich: target.pos + 1 + i });
      pairs.push({ source: char.to, rich: target.pos + 2 + i });
    });
  }
  if (!pairs.length) return null;
  function translate(position, key, destination, bias = 1) {
    const exact = pairs.filter(pair => pair[key] === position);
    if (exact.length) return (bias < 0 ? exact[0] : exact.at(-1))[destination];
    let best = pairs[0];
    for (const pair of pairs) {
      const distance = Math.abs(pair[key] - position), previous = Math.abs(best[key] - position);
      if (distance < previous || (distance === previous && (bias < 0 ? pair[key] < best[key] : pair[key] > best[key]))) best = pair;
    }
    return best[destination];
  }
  function selection(anchor, head, convert) {
    if (anchor === head) { const pos = convert(anchor); return { anchor: pos, head: pos }; }
    return { anchor: convert(anchor, anchor < head ? 1 : -1), head: convert(head, head > anchor ? -1 : 1) };
  }
  return {
    activeSpans({ anchor, head }) {
      const parents = spans.filter(span => (span.from <= anchor && anchor <= span.to) || (span.from <= head && head <= span.to));
      return spans.filter(span => parents.some(parent => parent.start <= span.start && parent.end >= span.end));
    },
    inlineSpan(from, to, token) {
      // Children are visited first, so a caret in nested styles edits the innermost one.
      return spans.find(span => token
        ? span.from === from && span.to === to && span.delimiter === token
        : span.from <= from && span.to >= to);
    },
    toSource: (position, bias = 1) => translate(position, 'rich', 'source', bias),
    toRich(offset, bias = 1) {
      const prefix = prefixes.find(item => item.line <= offset && offset < item.first);
      return prefix?.pos ?? translate(offset, 'source', 'rich', bias);
    },
    toSourceSelection({ anchor, head }, wrap = false) {
      if (anchor === head) return selection(anchor, head, this.toSource);
      const from = Math.min(anchor, head), to = Math.max(anchor, head);
      let start = this.toSource(from), end = this.toSource(to, -1);
      // Keep complete nested pairs balanced at either edge of a larger selection.
      for (const span of spans) {
        if (span.from === from && (span.to < to || (wrap && span.to === to))) start = Math.min(start, span.start);
        if (span.to === to && (span.from > from || (wrap && span.from === from))) end = Math.max(end, span.end);
      }
      const prefix = prefixes.find(item => item.pos === from && to > item.end);
      if (prefix) start = prefix.line;
      return anchor < head ? { anchor: start, head: end } : { anchor: end, head: start };
    },
    toRichSelection(anchor, head) { return selection(anchor, head, this.toRich); }
  };
}
