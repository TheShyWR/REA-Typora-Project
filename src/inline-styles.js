import { $mark, $remark } from '@milkdown/kit/utils';

export const styleTags = { underline: 'u', highlight: 'mark', superscript: 'sup', subscript: 'sub' };
const styles = Object.entries(styleTags);
const phrasing = new Set(['paragraph', 'heading', 'tableCell', 'strong', 'emphasis', 'delete', 'link', 'linkReference']);

// Only literal, attribute-free pairs within the same phrasing container become
// editor marks. Keep malformed or block-level HTML for the protection check.
export function parseInlineStyles(node, pairs = []) {
  if (!node.children) return node;
  for (const child of node.children) parseInlineStyles(child, pairs);
  if (!phrasing.has(node.type)) return node;
  const output = [], stack = [], matched = [];
  for (const child of node.children) {
    const tag = child.type === 'html' && /^<(\/?)(u|mark|sup|sub)>$/.exec(child.value);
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
export const inlineStyleRemark = $remark('reaInlineStyles', () => () => tree => parseInlineStyles(tree));
export const inlineStyleMarks = styles.map(([name, tag]) => $mark(name, () => ({
  parseDOM: [{ tag }], toDOM: () => [tag, 0],
  parseMarkdown: { match: node => node.type === name, runner(state, node, type) {
    state.openMark(type); state.next(node.children); state.closeMark(type);
  } },
  toMarkdown: { match: mark => mark.type.name === name, runner(state, mark) { state.withMark(mark, name); } }
})));
export const inlineStyleHandlers = Object.fromEntries(styles.map(([name, tag]) =>
  [name, (node, parent, state, info) => '<' + tag + '>' + state.containerPhrasing(node, info) + '</' + tag + '>']));
