import { Fragment, Slice } from '@milkdown/kit/prose/model';
import { TextSelection } from '@milkdown/kit/prose/state';

// selection.content() includes all ancestors, even when only text in one
// list item was selected. Retain the structure shared by multiple blocks.
export function clippedBlocks(selection) {
  const { $from, $to } = selection;
  if ($from.sameParent($to) && $from.parent.type.name === 'paragraph') {
    return Fragment.from($from.parent.cut($from.parentOffset, $to.parentOffset));
  }
  const depth = $from.sharedDepth($to.pos), parent = $from.node(depth);
  if (['ordered_list', 'bullet_list', 'blockquote'].includes(parent.type.name)) {
    const part = $from.doc.slice($from.pos, $to.pos).content;
    const attrs = parent.type.name === 'ordered_list'
      ? { ...parent.attrs, order: parent.attrs.order + $from.index(depth) } : parent.attrs;
    return Fragment.from(parent.type.create(attrs, part));
  }
  const { content, openStart } = selection.content();
  function adjust(node, depth) {
    if (depth >= openStart || node.isTextblock) return node;
    const child = adjust(node.firstChild, depth + 1);
    const index = $from.index(depth);
    if (node.type.name === 'ordered_list' && index) {
      return node.type.create({ ...node.attrs, order: node.attrs.order + index }, node.content.replaceChild(0, child));
    }
    return child === node.firstChild ? node : node.copy(node.content.replaceChild(0, child));
  }
  return openStart ? content.replaceChild(0, adjust(content.firstChild, 1)) : content;
}

export function plainSelection(node) {
  const name = node.type.name;
  if (node.isText) return node.text;
  if (name === 'hardbreak' || name === 'cell_break') return '\n';
  if (name === 'image') return node.attrs.alt || node.attrs.src;
  if (name === 'math_inline') return node.attrs.value;
  if (name === 'footnote_reference') return '[^' + node.attrs.label + ']';
  if (name === 'reference_definition') return '[' + node.attrs.label + ']: ' + node.attrs.url;
  if (name === 'hr') return '---';
  const lines = [];
  node.forEach((child, offset, index) => {
    let text = plainSelection(child);
    if (child.type.name === 'list_item') {
      const bullet = name === 'ordered_list' ? (node.attrs.order + index) + '. ' : '- ';
      const task = child.attrs.checked == null ? '' : child.attrs.checked ? '[x] ' : '[ ] ';
      text = bullet + task + text.replaceAll('\n', '\n' + ' '.repeat(bullet.length));
    }
    lines.push(text);
  });
  if (node.isTextblock) return lines.join('');
  if (name === 'blockquote') return lines.join('\n\n').split('\n').map(line => line ? '> ' + line : '>').join('\n');
  if (name === 'table_row' || name === 'table_header_row') return lines.join('\t');
  return lines.join(name === 'doc' ? '\n\n' : '\n');
}

// Plain paste must still be literal after reopening with shorthands enabled.
export function literalContent(schema, value, syntax) {
  const nodes = [], escaped = schema.marks.escapedDelimiter.create();
  let start = 0;
  for (const match of value.matchAll(/~|\^|==/g)) {
    const token = match[0];
    if (!syntax[{ '~': 'subscript', '^': 'superscript', '==': 'highlight' }[token]]) continue;
    if (match.index > start) nodes.push(schema.text(value.slice(start, match.index)));
    nodes.push(schema.text(token, [escaped]));
    start = match.index + token.length;
  }
  if (start < value.length) nodes.push(schema.text(value.slice(start)));
  return Fragment.from(nodes);
}

// Keep soft lines in one item. When replacing across sibling items, create
// one item per line and retain the two untouched, possibly marked edges.
export function structuredPaste(state, text, literal) {
  const { $from, $to } = state.selection, { list_item, paragraph } = state.schema.nodes;
  if ($from.parent.type !== paragraph || $to.parent.type !== paragraph) return;
  if (!$from.sharedDepth($to.pos) && text.includes('\n')) return pasteAcrossBlocks(state, text.split('\n'), literal);
  if ($from.depth < 3 || $from.depth !== $to.depth || $from.node(-1).type !== list_item ||
      $from.start(-2) !== $to.start(-2)) return;
  if ($from.sameParent($to)) {
    if (!text.startsWith('\n') && !text.endsWith('\n') && !text.includes('\n\n')) {
      return state.tr.replaceSelection(new Slice(literal(text), 0, 0));
    }
    return;
  }
  const list = $from.node(-2), first = $from.index(-2), last = $to.index(-2);
  for (let i = first; i <= last; i++) if (list.child(i).childCount !== 1) return;
  const lines = text.split('\n');
  const items = lines.map((line, i) => {
    const original = list.child(Math.min(first + i, last));
    const attrs = { ...original.attrs };
    if (first + i > last && attrs.checked != null) attrs.checked = false;
    let content = literal(line);
    if (!i) content = $from.parent.content.cut(0, $from.parentOffset).append(content);
    if (i === lines.length - 1) content = content.append($to.parent.content.cut($to.parentOffset));
    return list_item.create(attrs, paragraph.create(null, content));
  });
  const start = $from.before(-1), tr = state.tr.replaceWith(start, $to.after(-1), items);
  const end = start + Fragment.from(items).size - 2 - ($to.parent.content.size - $to.parentOffset);
  return tr.setSelection(TextSelection.create(tr.doc, end));
}

// Leave the beginning and end in their own containers when the selection
// crosses a top-level list or quote. Only intermediate lines are paragraphs.
function pasteAcrossBlocks(state, lines, literal) {
  const { $from, $to } = state.selection, { schema, doc } = state;
  const supported = pos => pos.depth === 1 || (pos.depth === 2 && pos.node(1).type === schema.nodes.blockquote) ||
    (pos.depth === 3 && pos.node(2).type === schema.nodes.list_item);
  if (!supported($from) || !supported($to)) return;
  const start = $from.before(1), end = $to.after(1);
  const left = doc.content.cut(start, $from.pos);
  let right = doc.content.cut($to.pos, end);
  if ($to.node(1).type === schema.nodes.ordered_list) {
    const { type, attrs, content } = right.firstChild;
    right = Fragment.from(type.create({ ...attrs, order: attrs.order + $to.index(1) }, content));
  }
  const middle = Fragment.from(lines.slice(1, -1).map(line =>
    schema.nodes.paragraph.create(null, literal(line))));
  const tr = state.tr.replaceWith(start, end, left.append(middle).append(right));
  const tail = start + left.size + middle.size + $to.depth;
  if (lines.at(-1)) tr.insert(tail, literal(lines.at(-1)));
  if (lines[0]) tr.insert($from.pos, literal(lines[0]));
  return tr.setSelection(TextSelection.create(tr.doc, tail + lines[0].length + lines.at(-1).length));
}
