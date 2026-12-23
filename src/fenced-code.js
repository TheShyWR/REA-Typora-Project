import { $remark } from '@milkdown/kit/utils';
import { defaultHandlers } from 'mdast-util-to-markdown';

export function safeFence(fence, body) {
  let length = fence.length;
  for (const run of body.matchAll(fence[0] === '`' ? /`+/g : /~+/g)) length = Math.max(length, run[0].length + 1);
  return fence[0].repeat(length);
}

export const fenceRemark = $remark('reaCodeFence', () => () => (tree, file) => {
  const text = String(file);
  function visit(node) {
    if (node.type === 'code' && node.position) {
      const { start, end } = node.position;
      const open = /^(`{3,}|~{3,})([ \t]*)/.exec(text.slice(start.offset, end.offset));
      if (open) { node.fence = open[1]; node.gap = open[2]; }
    }
    node.children?.forEach(visit);
  }
  visit(tree);
});

// Crepe represents $$ blocks as LaTeX code without a Markdown fence.
export function isMathBlock({ language, fenced, meta }) {
  return language.toLowerCase() === 'latex' && !fenced && !meta;
}

export function fenceSpec(spec) {
  return { ...spec, attrs: { ...spec.attrs, fence: { default: '```' }, gap: { default: '' }, meta: { default: '' }, fenced: { default: false } },
    parseMarkdown: { ...spec.parseMarkdown, runner(state, node, type) {
      const { fence, gap, lang, meta } = node;
      state.openNode(type, { fence, gap, language: lang ?? '', meta: meta ?? '', fenced: !!fence });
      if (node.value) state.addText(node.value);
      state.closeNode();
    } },
    toMarkdown: { ...spec.toMarkdown, runner(state, node) {
      const { fence, gap, language, meta } = node.attrs;
      if (isMathBlock(node.attrs)) { state.addNode('math', undefined, node.textContent); return; }
      state.addNode('code', undefined, node.textContent, { fence, gap, lang: language, meta });
    } }
  };
}

export function fenceHandler(node, parent, state, info) {
  if (!node.fence) return defaultHandlers.code(node, parent, state, info);
  const body = node.value || '', fence = safeFence(node.fence, body);
  const header = node.gap + (node.lang || '') + (node.meta ? ' ' + node.meta : '');
  return fence + header + '\n' + (body ? body + '\n' : '') + fence;
}

// Only edit a single, explicitly closed top-level fence in source mode.
// Work in textarea coordinates; the normal input path restores disk line ends.
export function sourceCode(text, tree, start, end) {
  const node = tree.children.find(n => n.type === 'code' && n.position.start.offset <= start && n.position.end.offset >= end);
  if (!node) throw Error('请把选区放在同一个顶层围栏代码块内');
  const from = node.position.start.offset, to = node.position.end.offset;
  const raw = text.slice(from, to), first = raw.indexOf('\n'), last = raw.lastIndexOf('\n');
  const open = /^(`{3,}|~{3,})/.exec(raw), close = /^(`+|~+)[ \t]*$/.exec(raw.slice(last + 1));
  if (!open || !close || first < 0 || !close[1].startsWith(open[1]) || node.position.start.column !== 1 ||
      raw.slice(first + 1, last) !== node.value) throw Error('请使用完整且未缩进的代码围栏');
  return { from, to, raw, body: node.value, bodyStart: from + first + 1, bodyEnd: from + Math.max(first + 1, last) };
}

export function indentCodeLines(block, start, end, whole, remove) {
  const { body, bodyStart, bodyEnd } = block;
  if (!whole && (start < bodyStart || start > bodyEnd || end > bodyEnd + 1)) throw Error('请选择围栏内的代码行');
  let a = start, b = end, at = bodyStart;
  const value = body.split('\n').map(line => {
    const pos = at;
    at += line.length + 1;
    if (!whole && (pos + line.length < start || (start === end ? pos > end : pos >= end))) return line;
    const cut = remove ? /^(?:\t| {1,4})/.exec(line)?.[0].length ?? 0 : 0;
    const prefix = !remove && (line || (!whole && start === end)) ? '    ' : '';
    const shift = offset => offset < pos ? 0 : prefix.length - Math.min(offset - pos, cut);
    a += shift(start); b += shift(end);
    return prefix + line.slice(cut);
  }).join('\n');
  return { from: bodyStart, to: bodyEnd, value, start: a, end: b };
}
